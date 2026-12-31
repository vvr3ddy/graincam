@preconcurrency import AVFoundation
import CoreLocation
import ImageIO

enum Mode: String, CaseIterable, Codable {
    case photo = "Photo"
    case square = "Square"
    case landscape = "Landscape"
    case monochrome = "Mono"
    case night = "Night"
    case portrait = "Portrait"
    case raw = "RAW"
}
struct CaptureRequest {
    let recipe: ColourGradeConfiguration
    let mode: Mode
    let location: CLLocationCoordinate2D?
    var original: Data?
    var negative: Data?
    var failure: String?
}

@MainActor final class Geotags: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var enabled = false
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }
    func enable(_ value: Bool) {
        enabled = value
        if !value {
            manager.stopUpdatingLocation()
            return
        }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: break
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.enable(self.enabled) }
    }
    var coordinate: CLLocationCoordinate2D? {
        guard enabled, let fix = manager.location, fix.horizontalAccuracy >= 0,
            abs(fix.timestamp.timeIntervalSinceNow) < 90
        else { return nil }
        return fix.coordinate
    }
}

extension Camera {
    /// Enable expensive output features only during initial setup and lens changes.
    func configureOutput() {
        guard let device else { return }
        if let size = device.activeFormat.supportedMaxPhotoDimensions.last { photo.maxPhotoDimensions = size }
        photo.maxPhotoQualityPrioritization = .quality
        if photo.isAppleProRAWSupported { photo.isAppleProRAWEnabled = true }
        if photo.isDepthDataDeliverySupported { photo.isDepthDataDeliveryEnabled = true }
        if photo.isPortraitEffectsMatteDeliverySupported && photo.isDepthDataDeliveryEnabled {
            photo.isPortraitEffectsMatteDeliveryEnabled = true
        }
    }
    static func megapixels(_ dimensions: CMVideoDimensions) -> Int {
        let mp = Int((Double(dimensions.width) * Double(dimensions.height) / 1_000_000).rounded())
        // 8064×6048 is 48.8 MP of pixels but marketed as the 48 MP size.
        return mp == 49 ? 48 : mp
    }
    /// The size the user's resolution setting resolves to on the current lens:
    /// the largest supported size at or below the chosen megapixels, or the
    /// device maximum when no usable choice is stored.
    func chosenDimensions() -> CMVideoDimensions {
        guard let device, !device.activeFormat.supportedMaxPhotoDimensions.isEmpty else {
            return photo.maxPhotoDimensions
        }
        let sizes = device.activeFormat.supportedMaxPhotoDimensions
        let wanted = UserDefaults.standard.integer(forKey: "resolutionMP")
        guard wanted > 0 else { return sizes.last ?? photo.maxPhotoDimensions }
        return sizes.last { Self.megapixels($0) <= wanted } ?? sizes.first!
    }
    var rawFormat: OSType? {
        let formats = photo.availableRawPhotoPixelFormatTypes
        return formats.first(where: AVCapturePhotoOutput.isAppleProRAWPixelFormat)
            ?? formats.first(where: AVCapturePhotoOutput.isBayerRAWPixelFormat)
    }
    func capture(_ request: CaptureRequest) {
        guard session.isRunning, !session.isInterrupted, pending == nil else {
            return fail("Camera unavailable.")
        }
        let heif =
            UserDefaults.standard.bool(forKey: "heif") && photo.availablePhotoCodecTypes.contains(.hevc)
        let format: [String: Any] = [AVVideoCodecKey: heif ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg]
        let settings: AVCapturePhotoSettings
        if request.mode == .raw {
            guard let rawFormat else { return fail("RAW unavailable for this lens.") }
            settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat, processedFormat: format)
            settings.photoQualityPrioritization = .speed
        } else {
            settings = AVCapturePhotoSettings(format: format)
            settings.photoQualityPrioritization = request.mode == .night ? .quality : .balanced
        }
        // RAW stays at full sensor size; other modes honour the resolution setting.
        settings.maxPhotoDimensions =
            request.mode == .raw ? photo.maxPhotoDimensions : chosenDimensions()
        if request.mode == .portrait {
            guard photo.isPortraitEffectsMatteDeliveryEnabled else {
                return fail("Portrait unavailable on this lens.")
            }
            settings.isDepthDataDeliveryEnabled = true
            settings.isPortraitEffectsMatteDeliveryEnabled = true
            settings.embedsDepthDataInPhoto = true
            settings.embedsPortraitEffectsMatteInPhoto = true
        }
        if current.flash && device?.isFlashAvailable == true && photo.supportedFlashModes.contains(.on) {
            settings.flashMode = .on
        }
        if photo.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = UserDefaults.standard.bool(forKey: "silent")
        }
        if let location = request.location {
            settings.metadata = [
                kCGImagePropertyGPSDictionary as String: Self.gps(location.latitude, location.longitude)
            ]
        }
        pending = request
        captureID = settings.uniqueID
        photo.capturePhoto(with: settings, delegate: self)
    }
    static func gps(_ latitude: Double, _ longitude: Double) -> [String: Any] {
        [
            "Latitude": abs(latitude), "LatitudeRef": latitude < 0 ? "S" : "N", "Longitude": abs(longitude),
            "LongitudeRef": longitude < 0 ? "W" : "E",
        ]
    }

    // RAW and companion callbacks may arrive in either order.
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
    ) {
        let id = photo.resolvedSettings.uniqueID
        let data = photo.fileDataRepresentation()
        let raw = photo.isRawPhoto
        queue.async { [self] in
            guard id == captureID else { return }
            if let error { pending?.failure = error.localizedDescription }
            if raw { pending?.negative = data } else { pending?.original = data }
        }
    }
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        let id = settings.uniqueID
        queue.async { [self] in
            guard id == captureID, let request = pending else { return }
            pending = nil
            guard request.original != nil else {
                return fail(error?.localizedDescription ?? request.failure ?? "No processed photo received.")
            }
            Task { @MainActor [weak owner] in await owner?.receive(request) }
        }
    }
}
