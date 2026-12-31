@preconcurrency import AVFoundation
import Foundation

struct Readings: Equatable {
    var iso = ""
    var shutter = ""
    var bias = ""
    var focal = ""
    var balance = ""
    var zoom = 1.0
    var seconds = 0.0
    var sensitivity = 0.0
    var focus = 0.0
    var focusing = false
    var focusLocked = false
    init() {}
    init(_ device: AVCaptureDevice) {
        iso = String(format: "ISO %.0f", device.iso)
        shutter = Self.duration(device.exposureDuration.seconds)
        bias = String(format: "%+.1f EV", device.exposureTargetBias)
        zoom = device.videoZoomFactor
        seconds = device.exposureDuration.seconds
        sensitivity = Double(device.iso)
        focus = Double(device.lensPosition)
        focusing = device.isAdjustingFocus
        focusLocked = device.focusMode == .locked
        let horizontal = Double(device.activeFormat.videoFieldOfView)
        if horizontal > 0 && horizontal < 180 {
            focal = String(format: "≈%.0f mm", 18 * zoom / tan(horizontal * .pi / 360))
        }
        let temperature = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains).temperature
        if temperature.isFinite && temperature > 0 { balance = String(format: "%.0f K", temperature) }
    }
    static func duration(_ seconds: Double) -> String {
        guard seconds > 0 && seconds.isFinite else { return "—" }
        return seconds < 1 ? String(format: "1/%.0f", 1 / seconds) : String(format: "%.2f s", seconds)
    }
}
extension Limits {
    var presets: [Double] {
        let zoom = adjustmentRange
        var steps = (usesCrop ? [] : stops) + [zoom.lowerBound]
        if stops.isEmpty || usesCrop {
            for scale in [2.0, 4.0] where zoom.contains(zoom.lowerBound * scale) {
                steps.append(zoom.lowerBound * scale)
            }
        }
        return Set(steps.filter { zoom.contains($0) }).sorted()
    }
    func label(_ zoom: Double) -> String {
        (zoom * (usesCrop ? 1 : multiplier)).formatted(.number.precision(.fractionLength(0...1))) + "×"
    }
}
