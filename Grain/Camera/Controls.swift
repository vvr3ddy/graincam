@preconcurrency import AVFoundation
import SwiftUI

struct Limits {
    var iso: ClosedRange<Double>?
    var time: ClosedRange<Double>?
    var bias: ClosedRange<Double>?
    var zoom = 1.0...1.0
    var point = false
    var manualFocus = false
    var lock = false
    var balance = false
    var flash = false
    var lenses: [String: String] = [:]
    var sound = false
    var depth = false
    var raw = false
    var heif = false
}
struct Controls {
    var iso = 100.0
    var time = 1.0 / 125
    var bias = 0.0
    var zoom = 1.0
    var manual = false
    var focus = 0.5
    var manualFocus = false
    var locked = false
    var balanced = false
    var kelvin = 5200.0
    var tint = 0.0
    var flash = false
}
extension Camera {
    static func lenses() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .builtInDualCamera,
                .builtInDualWideCamera, .builtInTripleCamera, .builtInTrueDepthCamera,
            ], mediaType: .video, position: .unspecified
        ).devices
    }
    func change(_ id: String) {
        guard pending == nil else { return }
        guard let d = Self.lenses().first(where: { $0.uniqueID == id }),
            let input = try? AVCaptureDeviceInput(device: d), let old = session.inputs.first
        else { return fail("Lens unavailable.") }
        session.beginConfiguration()
        session.removeInput(old)
        if session.canAddInput(input) {
            session.addInput(input)
            device = d
        } else {
            session.addInput(old)
            fail("Unable to switch lens.")
        }
        configurePixelFormat()
        orient()
        configureOutput()
        session.commitConfiguration()
        configure()
    }
    func configure() {
        guard let d = device else { return }
        var l = Limits()
        let f = d.activeFormat
        l.lenses = Dictionary(uniqueKeysWithValues: Self.lenses().map { ($0.uniqueID, $0.localizedName) })
        if d.isExposureModeSupported(.custom) && d.isExposureModeSupported(.continuousAutoExposure) {
            l.iso = Double(f.minISO)...Double(f.maxISO)
            l.time = f.minExposureDuration.seconds...f.maxExposureDuration.seconds
        }
        if d.minExposureTargetBias < d.maxExposureTargetBias {
            l.bias = Double(d.minExposureTargetBias)...Double(d.maxExposureTargetBias)
        }
        l.zoom = d.minAvailableVideoZoomFactor...min(10, d.maxAvailableVideoZoomFactor)
        l.point = d.isFocusPointOfInterestSupported || d.isExposurePointOfInterestSupported
        l.manualFocus =
            d.isLockingFocusWithCustomLensPositionSupported && d.isFocusModeSupported(.continuousAutoFocus)
        l.balance =
            d.isLockingWhiteBalanceWithCustomDeviceGainsSupported
            && d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance)
        l.lock =
            d.isFocusModeSupported(.locked) && d.isExposureModeSupported(.locked)
            && d.isFocusModeSupported(.continuousAutoFocus)
            && d.isExposureModeSupported(.continuousAutoExposure)
        l.flash = d.isFlashAvailable && photo.supportedFlashModes.contains(.on)
        l.raw = rawFormat != nil
        l.depth = photo.isPortraitEffectsMatteDeliveryEnabled
        l.heif = photo.availablePhotoCodecTypes.contains(.hevc)
        l.sound = photo.isShutterSoundSuppressionSupported
        var values = Controls()
        values.zoom = d.videoZoomFactor
        values.bias = Double(d.exposureTargetBias)
        values.focus = Double(d.lensPosition)
        values.iso = Double(d.iso)
        values.time = max(
            f.minExposureDuration.seconds, min(d.exposureDuration.seconds, f.maxExposureDuration.seconds))
        values.manual = d.exposureMode == .custom && l.iso != nil
        values.manualFocus = d.focusMode == .locked && l.manualFocus
        values.locked = d.focusMode == .locked && d.exposureMode == .locked && l.lock
        if values.locked { values.manualFocus = false }
        current = values
        let launchMode =
            initialMode ? Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") : nil
        initialMode = false
        Task { @MainActor [weak owner, l, values] in
            if let launchMode { owner?.mode = launchMode }
            owner?.limits = l
            if let owner, !owner.modes.contains(owner.mode) { owner.mode = .photo }
            owner?.controls = values
            owner?.lens = d.uniqueID
        }
    }
    func apply(_ v: Controls, point: CGPoint? = nil) {
        guard let d = device else { return }
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            let f = d.activeFormat
            if v.zoom != current.zoom {
                d.videoZoomFactor = max(
                    d.minAvailableVideoZoomFactor, min(d.maxAvailableVideoZoomFactor, v.zoom))
            }
            if let point, !v.locked {
                if d.isFocusPointOfInterestSupported && !v.manualFocus { d.focusPointOfInterest = point }
                if d.isExposurePointOfInterestSupported && !v.manual { d.exposurePointOfInterest = point }
            }
            if v.locked && !current.locked && d.isFocusModeSupported(.locked)
                && d.isExposureModeSupported(.locked)
            {
                d.focusMode = .locked
                d.exposureMode = .locked
            } else if !v.locked {
                if v.manualFocus && d.isLockingFocusWithCustomLensPositionSupported {
                    d.setFocusModeLocked(lensPosition: Float(v.focus))
                } else if d.isFocusModeSupported(.continuousAutoFocus)
                    && (point != nil || current.manualFocus || current.locked)
                {
                    d.focusMode = .continuousAutoFocus
                }
                if v.manual && d.isExposureModeSupported(.custom) {
                    let t = max(
                        f.minExposureDuration,
                        min(f.maxExposureDuration, CMTime(seconds: v.time, preferredTimescale: 1_000_000_000))
                    )
                    d.setExposureModeCustom(duration: t, iso: max(f.minISO, min(f.maxISO, Float(v.iso))))
                } else if d.isExposureModeSupported(.continuousAutoExposure)
                    && (point != nil || current.manual || current.locked)
                {
                    d.exposureMode = .continuousAutoExposure
                }
            }
            if v.bias != current.bias {
                d.setExposureTargetBias(
                    max(d.minExposureTargetBias, min(d.maxExposureTargetBias, Float(v.bias))))
            }
            if v.balanced && d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                let g = d.deviceWhiteBalanceGains(
                    for: .init(temperature: Float(v.kelvin), tint: Float(v.tint)))
                func clamp(_ n: Float) -> Float { max(1, min(d.maxWhiteBalanceGain, n)) }
                d.setWhiteBalanceModeLocked(
                    with: .init(
                        redGain: clamp(g.redGain), greenGain: clamp(g.greenGain), blueGain: clamp(g.blueGain))
                )
            } else if current.balanced && d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            current = v
        } catch { fail(error.localizedDescription) }
    }
}
struct ProPanel: View {
    @Bindable var studio: Studio
    var body: some View {
        let l = studio.limits
        let v = studio.controls
        ScrollView {
            VStack(spacing: 10) {
                Text(studio.meter).monospacedDigit()
                HStack {
                    Canvas { context, size in
                        let bins = studio.bins
                        let maximum = Double(max(1, bins.max() ?? 1))
                        let width = size.width / 64
                        for (index, count) in bins.enumerated() {
                            let height = size.height * sqrt(Double(count) / maximum)
                            let bar = CGRect(
                                x: CGFloat(index) * width, y: size.height - height, width: width,
                                height: height)
                            context.fill(Path(bar), with: .color(.white))
                        }
                    }.frame(height: 36).accessibilityLabel("Luminance histogram")
                    if Engine.guides != nil {
                        Toggle("Zebra", isOn: $studio.zebra)
                        Toggle("Peaking", isOn: $studio.peaking)
                    }
                }
                if l.lock && !v.manual && !v.manualFocus {
                    Toggle("AE / AF lock", isOn: $studio.controls.locked)
                }
                if !v.locked {
                    if let iso = l.iso, let time = l.time {
                        Toggle("Manual exposure", isOn: $studio.controls.manual)
                        if v.manual {
                            dial("ISO", $studio.controls.iso, iso)
                            dial(
                                "Seconds",
                                Binding(get: { log2(v.time) }, set: { studio.controls.time = exp2($0) }),
                                log2(time.lowerBound)...log2(time.upperBound),
                                display: String(format: "%.5f", v.time))
                        }
                    }
                    if let bias = l.bias, !v.manual { dial("EV", $studio.controls.bias, bias) }
                    if l.manualFocus {
                        Toggle("Manual focus", isOn: $studio.controls.manualFocus)
                        if v.manualFocus { dial("Focus", $studio.controls.focus, 0...1) }
                    }
                }
                if l.balance {
                    Toggle("Manual white balance", isOn: $studio.controls.balanced)
                    if v.balanced {
                        dial("K", $studio.controls.kelvin, 2500...9000)
                        dial("Tint", $studio.controls.tint, -100...100)
                    }
                }
                if l.zoom.upperBound > l.zoom.lowerBound { dial("Zoom", $studio.controls.zoom, l.zoom) }
            }.padding()
        }.frame(maxHeight: 214).font(.caption).background(Color.charcoal)
    }
}
func dial(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, display: String? = nil)
    -> some View
{
    HStack {
        Text(title).frame(width: 72, alignment: .leading)
        Slider(value: value, in: range).accessibilityLabel(title)
        Text(display ?? String(format: "%.2f", value.wrappedValue)).monospacedDigit().frame(minWidth: 58)
    }
}
