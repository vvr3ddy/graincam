@preconcurrency import AVFoundation
import SwiftUI

struct Limits {
    var iso: ClosedRange<Double>?
    var time: ClosedRange<Double>?
    var bias: ClosedRange<Double>?
    var zoom = 1.0...1.0
    var stops = [Double]()
    var multiplier = 1.0
    var opposite: String?
    var front = false
    var focusPoint = false
    var exposurePoint = false
    var canFocus = false
    var singleFocus = false
    var canHoldExposure = false
    var cropLimit = 1.0
    var usesCrop: Bool { zoom.lowerBound == zoom.upperBound && cropLimit > 1 }
    var adjustmentRange: ClosedRange<Double> { usesCrop ? 1...cropLimit : zoom }
    var manualFocus = false
    var lock = false
    var balance = false
    var flash = false
    var lenses: [String: String] = [:]
    var sound = false
    var depth = false
    var raw = false
    var heif = false
    // Distinct megapixel sizes supported by the current lens, ascending.
    var resolutions = [Int]()
}
enum AFMode {
    case single, continuous, manual
    var label: String {
        switch self {
        case .single: "AF-S"
        case .continuous: "AF-C"
        case .manual: "MF"
        }
    }
    var next: AFMode {
        switch self {
        case .continuous: .single
        case .single: .manual
        case .manual: .continuous
        }
    }
}
struct Controls {
    var iso = 100.0
    var time = 1.0 / 125
    var bias = 0.0
    var zoom = 1.0
    var manual = false
    var focus = 0.5
    var focusMode: AFMode = .continuous
    var manualFocus: Bool {
        get { focusMode == .manual }
        set { focusMode = newValue ? .manual : .continuous }
    }
    var locked = false
    var holdExposure = false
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
    static func lensLabel(_ device: AVCaptureDevice) -> String {
        let position =
            device.position == .back ? "Back" : device.position == .front ? "Front" : "External"
        let kind: String
        switch device.deviceType {
        case .builtInWideAngleCamera: kind = "Wide"
        case .builtInUltraWideCamera: kind = "Ultra Wide"
        case .builtInTelephotoCamera: kind = "Telephoto"
        case .builtInDualCamera: kind = "Dual"
        case .builtInDualWideCamera: kind = "Dual Wide"
        case .builtInTripleCamera: kind = "Triple"
        case .builtInTrueDepthCamera: kind = "TrueDepth"
        default: kind = device.localizedName
        }
        var label = position + " · " + kind
        if device.isVirtualDevice { label += " (Auto)" }
        let singles: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera,
        ]
        let horizontal = Double(device.activeFormat.videoFieldOfView)
        if singles.contains(device.deviceType), horizontal > 0, horizontal < 180 {
            label += String(format: " ≈%.0fmm", 18 / tan(horizontal * .pi / 360))
        }
        return label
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
        let devices = Self.lenses()
        l.front = d.position == .front
        l.opposite =
            devices.first { $0.position != d.position && $0.deviceType == .builtInWideAngleCamera }?.uniqueID
            ?? devices.first { $0.position != d.position }?.uniqueID
        l.lenses = Dictionary(
            uniqueKeysWithValues: devices.map { ($0.uniqueID, Self.lensLabel($0)) })
        l.multiplier = d.displayVideoZoomFactorMultiplier
        l.stops =
            d.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue)
            + f.secondaryNativeResolutionZoomFactors.map { Double($0) }
        if d.isExposureModeSupported(.custom) && d.isExposureModeSupported(.continuousAutoExposure) {
            l.iso = Double(f.minISO)...Double(f.maxISO)
            l.time = f.minExposureDuration.seconds...f.maxExposureDuration.seconds
        }
        if d.minExposureTargetBias < d.maxExposureTargetBias {
            l.bias = Double(d.minExposureTargetBias)...Double(d.maxExposureTargetBias)
        }
        l.zoom = d.minAvailableVideoZoomFactor...d.maxAvailableVideoZoomFactor
        // Preserve at least 1080 pixels on the short edge before any aspect crop.
        let dimensions = photo.maxPhotoDimensions
        l.cropLimit = min(4, max(1, Double(min(dimensions.width, dimensions.height)) / 1080))
        l.canFocus = d.isFocusModeSupported(.continuousAutoFocus)
        l.singleFocus = d.isFocusModeSupported(.autoFocus)
        l.focusPoint = d.isFocusPointOfInterestSupported && l.canFocus
        l.exposurePoint =
            d.isExposurePointOfInterestSupported && d.isExposureModeSupported(.continuousAutoExposure)
        l.canHoldExposure =
            d.isExposureModeSupported(.locked) && d.isExposureModeSupported(.continuousAutoExposure)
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
        l.resolutions = Array(Set(f.supportedMaxPhotoDimensions.map { Self.megapixels($0) }))
            .sorted()
        l.sound = photo.isShutterSoundSuppressionSupported
        var values = Controls()
        values.zoom = d.videoZoomFactor
        values.bias = Double(d.exposureTargetBias)
        values.focus = Double(d.lensPosition)
        values.iso = Double(d.iso)
        values.time = max(
            f.minExposureDuration.seconds, min(d.exposureDuration.seconds, f.maxExposureDuration.seconds))
        values.holdExposure = d.exposureMode == .locked && d.focusMode != .locked
        values.manual = d.exposureMode == .custom && l.iso != nil
        values.focusMode =
            d.focusMode == .locked && l.manualFocus
            ? .manual
            : d.focusMode == .autoFocus ? .single : .continuous
        values.locked = d.focusMode == .locked && d.exposureMode == .locked && l.lock
        if values.locked { values.focusMode = .continuous }
        current = values
        let launchMode =
            initialMode ? Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") : nil
        initialMode = false
        Task { @MainActor [weak owner, l, values] in
            if let launchMode { owner?.mode = launchMode }
            owner?.recipe.crop = 1
            owner?.limits = l
            if let owner, !owner.modes.contains(owner.mode) { owner.mode = .photo }
            owner?.controls = values
            owner?.lens = d.uniqueID
        }
    }
    func apply(_ v: Controls, point: CGPoint? = nil, focusOnly: Bool = false) {
        guard let d = device else { return }
        do {
            try d.lockForConfiguration()
            defer { d.unlockForConfiguration() }
            let f = d.activeFormat
            if v.zoom != current.zoom {
                let target = max(d.minAvailableVideoZoomFactor, min(d.maxAvailableVideoZoomFactor, v.zoom))
                if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
                d.ramp(toVideoZoomFactor: target, withRate: 8)
            }
            if let point, !v.locked {
                if d.isFocusPointOfInterestSupported && !v.manualFocus { d.focusPointOfInterest = point }
                if !focusOnly && !v.manual && !v.holdExposure && d.isExposurePointOfInterestSupported {
                    d.exposurePointOfInterest = point
                }
            }
            let monitorSubject = v.focusMode == .continuous && !v.locked
            if d.isSubjectAreaChangeMonitoringEnabled != monitorSubject {
                d.isSubjectAreaChangeMonitoringEnabled = monitorSubject
            }
            if v.locked && !current.locked && d.isFocusModeSupported(.locked) {
                d.focusMode = .locked
            } else if !v.locked {
                switch v.focusMode {
                case .manual:
                    if d.isLockingFocusWithCustomLensPositionSupported,
                        current.focusMode != .manual || current.focus != v.focus
                    {
                        d.setFocusModeLocked(lensPosition: Float(v.focus))
                    }
                case .single:
                    if d.isFocusModeSupported(.autoFocus),
                        current.focusMode != .single || current.locked || point != nil
                    {
                        d.focusMode = .autoFocus
                    }
                case .continuous:
                    if d.isFocusModeSupported(.continuousAutoFocus),
                        current.focusMode != .continuous || current.locked || point != nil
                    {
                        d.focusMode = .continuousAutoFocus
                    }
                }
            }
            let hold = v.locked || v.holdExposure
            let held = current.locked || current.holdExposure
            if hold && !held && d.isExposureModeSupported(.locked) {
                d.exposureMode = .locked
            } else if !hold {
                if v.manual && d.isExposureModeSupported(.custom) {
                    if !current.manual || v.iso != current.iso || v.time != current.time {
                        let t = max(
                            f.minExposureDuration,
                            min(
                                f.maxExposureDuration,
                                CMTime(seconds: v.time, preferredTimescale: 1_000_000_000)))
                        d.setExposureModeCustom(duration: t, iso: max(f.minISO, min(f.maxISO, Float(v.iso))))
                    }
                } else if d.isExposureModeSupported(.continuousAutoExposure)
                    && ((point != nil && !focusOnly) || current.manual || held)
                {
                    d.exposureMode = .continuousAutoExposure
                }
            }
            if v.bias != current.bias {
                d.setExposureTargetBias(
                    max(d.minExposureTargetBias, min(d.maxExposureTargetBias, Float(v.bias))))
            }
            if v.balanced && d.isLockingWhiteBalanceWithCustomDeviceGainsSupported
                && (!current.balanced || v.kelvin != current.kelvin || v.tint != current.tint)
            {
                let g = d.deviceWhiteBalanceGains(
                    for: .init(temperature: Float(v.kelvin), tint: Float(v.tint)))
                func clamp(_ n: Float) -> Float { max(1, min(d.maxWhiteBalanceGain, n)) }
                d.setWhiteBalanceModeLocked(
                    with: .init(
                        redGain: clamp(g.redGain), greenGain: clamp(g.greenGain), blueGain: clamp(g.blueGain))
                )
            } else if !v.balanced && current.balanced
                && d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance)
            {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            current = v
        } catch { fail(error.localizedDescription) }
    }
}
struct ProPanel: View {
    @Bindable var studio: Studio
    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(active ? .black : .white.opacity(0.82))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(active ? Color.signal : .white.opacity(0.09), in: Capsule())
        }
    }
    private func readout(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.45))
            Text(value.isEmpty ? "—" : value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }
    var body: some View {
        let l = studio.limits
        let v = studio.controls
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Live exposure meter bar + compact histogram
                HStack(spacing: 14) {
                    readout("ISO", studio.readings.iso.replacingOccurrences(of: "ISO ", with: ""))
                    readout("SHUTTER", studio.readings.shutter)
                    readout("EV", studio.readings.bias)
                    if !studio.readings.balance.isEmpty {
                        readout("WB", studio.readings.balance)
                    }
                    Spacer(minLength: 8)
                    Histogram(bins: studio.bins)
                        .frame(width: 92, height: 28)
                        .padding(4)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }

                Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)

                // Quick mode/assist pills (replaces cluttered stacked switches)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if l.iso != nil && l.time != nil && !v.holdExposure && !v.locked {
                            chip("Manual", active: v.manual) {
                                studio.setManualExposure(!v.manual)
                            }
                        }
                        if l.balance && !v.locked {
                            chip("Manual WB", active: v.balanced) {
                                studio.controls.balanced.toggle()
                            }
                        }
                        if l.lock && !v.manual && !v.manualFocus && !v.holdExposure {
                            chip("AE/AF Lock", active: v.locked) {
                                studio.controls.locked.toggle()
                            }
                        }
                        if Engine.guides != nil {
                            chip("Zebra", active: studio.zebra) { studio.zebra.toggle() }
                            chip("Peaking", active: studio.peaking) { studio.peaking.toggle() }
                        }
                    }
                }

                if !v.locked {
                    if let iso = l.iso, let time = l.time, v.manual, !v.holdExposure {
                        dial("ISO", $studio.controls.iso, iso, display: String(format: "%.0f", v.iso))
                        dial(
                            "Shutter",
                            Binding(get: { log2(v.time) }, set: { studio.controls.time = exp2($0) }),
                            log2(time.lowerBound)...log2(time.upperBound),
                            display: Readings.duration(v.time))
                    } else if let bias = l.bias, !v.manual, !v.holdExposure {
                        dial("EV", $studio.controls.bias, bias, display: String(format: "%+.1f EV", v.bias))
                    }
                    if l.canFocus {
                        HStack(spacing: 8) {
                            Text("Focus")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(width: 64, alignment: .leading)
                            Picker(
                                "Focus",
                                selection: Binding(
                                    get: { studio.controls.focusMode },
                                    set: { mode in
                                        if mode == .manual, studio.readings.focus > 0 {
                                            studio.controls.focus = studio.readings.focus
                                        }
                                        studio.controls.focusMode = mode
                                    })
                            ) {
                                Text("AF-S").tag(AFMode.single).disabled(!l.singleFocus)
                                Text("AF-C").tag(AFMode.continuous)
                                Text("MF").tag(AFMode.manual).disabled(!l.manualFocus)
                            }.pickerStyle(.segmented)
                        }
                        if v.focusMode == .manual {
                            dial("Position", $studio.controls.focus, 0...1)
                        }
                    }
                }
                if l.balance && v.balanced {
                    dial("Temp", $studio.controls.kelvin, 2500...9000, display: String(format: "%.0f K", v.kelvin))
                    dial("Tint", $studio.controls.tint, -100...100, display: String(format: "%+.0f", v.tint))
                }
                if l.adjustmentRange.upperBound > l.adjustmentRange.lowerBound {
                    dial(
                        l.usesCrop ? "Crop" : "Zoom",
                        Binding(get: { studio.zoom }, set: { studio.zoom = $0 }),
                        l.adjustmentRange,
                        display: l.label(studio.zoom))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .font(.caption)
        .tint(Color.signal)
    }
}
func dial(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, display: String? = nil)
    -> some View
{
    HStack(spacing: 8) {
        Text(title)
            .foregroundStyle(.white.opacity(0.68))
            .frame(width: 64, alignment: .leading)
        Slider(value: value, in: range).accessibilityLabel(title)
        Text(display ?? String(format: "%.2f", value.wrappedValue))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(minWidth: 54, alignment: .trailing)
    }
}
struct Histogram: View {
    let bins: [Int]
    var body: some View {
        Canvas { context, size in

            let maximum = Double(max(1, bins.max() ?? 1))
            let width = size.width / 64
            for (index, count) in bins.enumerated() {
                let height = size.height * sqrt(Double(count) / maximum)
                let bar = CGRect(
                    x: CGFloat(index) * width, y: size.height - height, width: width,
                    height: height)
                context.fill(Path(bar), with: .color(.white))
            }
        }.accessibilityLabel("Luminance histogram")
    }
}
