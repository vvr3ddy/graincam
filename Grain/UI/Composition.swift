import CoreMotion
import SwiftUI

struct Composition: View {
    let studio: Studio
    @AppStorage("grid") private var grid = true
    @AppStorage("level") private var level = false
    @State private var zoom: Double?
    @State private var focusTick = 0
    @State private var interaction = 0
    @State private var point: CGPoint?
    @State private var angle = 0.0
    @State private var motion = CMMotionManager()
    static func sensorPoint(x: CGFloat, y: CGFloat, front: Bool, angle: CGFloat) -> CGPoint {
        let u = front ? 1 - x : x
        switch Int(angle.rounded()) {
        case 90: return CGPoint(x: y, y: 1 - u)
        case 180: return CGPoint(x: 1 - u, y: 1 - y)
        case 270: return CGPoint(x: 1 - y, y: u)
        default: return CGPoint(x: u, y: y)
        }
    }
    private func meter(_ location: CGPoint, _ width: Double, _ height: Double) {
        let v = studio.controls
        let l = studio.limits
        guard !v.locked, (l.focusPoint && !v.manualFocus) || (l.exposurePoint && !v.manual && !v.holdExposure)
        else { return }
        let native = CGSize(width: studio.nativeAspect, height: 1)
        let crop = studio.recipe.bounds(native)
        let x = min(1, max(0, (crop.minX + location.x / width * crop.width) / native.width))
        let y = min(1, max(0, crop.minY + location.y / height * crop.height))
        studio.focus(Self.sensorPoint(x: x, y: y, front: l.front, angle: studio.previewAngle))
        withAnimation(.snappy(duration: 0.18)) { point = location }
        focusTick += 1
        interaction += 1
    }
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let ratio = studio.recipe.aspect == 0 ? studio.nativeAspect : studio.recipe.aspect
            let width = min(size.width, size.height * ratio)
            let height = width / ratio
            ZStack {
                Viewfinder(studio: studio)
                ZStack {
                    if grid {
                        Path { path in
                            for index in 1...2 {
                                let unit = CGFloat(index) / 3
                                path.move(to: .init(x: width * unit, y: 0))
                                path.addLine(to: .init(x: width * unit, y: height))
                                path.move(to: .init(x: 0, y: height * unit))
                                path.addLine(to: .init(x: width, y: height * unit))
                            }
                        }.stroke(.white.opacity(0.34), lineWidth: 0.5)
                    }
                    if level && motion.isDeviceMotionAvailable {
                        Rectangle().fill(abs(angle) < 0.02 ? Color.signal : .white).frame(
                            width: 92, height: 1
                        )
                        .rotationEffect(.radians(angle))
                    }
                    if let point,
                        studio.controls.locked || !studio.controls.manualFocus || !studio.controls.manual
                    {
                        RoundedRectangle(cornerRadius: 6).stroke(Color.signal, lineWidth: 1.5)
                            .frame(width: 46, height: 46).position(point)
                            .transition(.scale(scale: 1.35).combined(with: .opacity)).allowsHitTesting(false)
                    }
                }.frame(width: width, height: height).contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture()).onEnded { tap in
                            switch tap {
                            case .first(let event):
                                if studio.limits.lock && !studio.controls.manual
                                    && !studio.controls.manualFocus
                                {
                                    studio.controls.holdExposure = false
                                    studio.controls.locked.toggle()
                                    point = studio.controls.locked ? event.location : nil
                                    interaction += 1
                                } else {
                                    meter(event.location, width, height)
                                }
                            case .second(let event): meter(event.location, width, height)
                            }
                        }
                    )
                    .overlay {
                        if let point, !studio.controls.manual, !studio.controls.locked,
                            !studio.controls.holdExposure, let range = studio.limits.bias
                        {
                            ExposureRail(studio: studio, range: range) { interaction += 1 }
                                .position(
                                    x: point.x > width - 100 ? point.x - 54 : point.x + 54,
                                    y: min(height - 75, max(75, point.y)))
                        }
                    }
                    .overlay(alignment: .top) {
                        if studio.controls.locked {
                            Button("AE / AF LOCK  ×") {
                                studio.controls.locked = false
                                studio.focus(CGPoint(x: 0.5, y: 0.5))
                                point = nil
                            }.font(.caption.bold()).padding(8).background(.black.opacity(0.8), in: Capsule())
                                .padding(.top, 38)
                        }
                    }
                    .simultaneousGesture(
                        MagnifyGesture().onChanged { event in
                            if zoom == nil { zoom = studio.zoom }
                            let range = studio.limits.adjustmentRange
                            studio.zoom = min(
                                range.upperBound, max(range.lowerBound, (zoom ?? 1) * event.magnification))
                        }.onEnded { _ in zoom = nil }
                    )
                    .task(id: interaction) {
                        guard point != nil, !studio.controls.locked else { return }
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled && !studio.controls.locked {
                            withAnimation { point = nil }
                            studio.focus(CGPoint(x: 0.5, y: 0.5))
                        }
                    }
                    .onChange(of: studio.lens) {
                        point = nil
                        zoom = nil
                    }
                    .onChange(of: studio.controls.locked) { _, held in
                        if !held {
                            point = nil
                            studio.focus(CGPoint(x: 0.5, y: 0.5))
                        }
                    }
            }.frame(width: size.width, height: size.height)
        }.background(.black).cameraFeedback(.impact(weight: .light), trigger: focusTick)
            .task(id: level && studio.ready) {
                guard level && studio.ready && motion.isDeviceMotionAvailable else { return }
                motion.deviceMotionUpdateInterval = 1.0 / 30
                motion.startDeviceMotionUpdates()
                defer { motion.stopDeviceMotionUpdates() }
                while !Task.isCancelled {
                    if let gravity = motion.deviceMotion?.gravity { angle = atan2(-gravity.y, -gravity.x) }
                    try? await Task.sleep(for: .milliseconds(33))
                }
            }
    }
}

private struct ExposureRail: View {
    let studio: Studio
    let range: ClosedRange<Double>
    let touched: () -> Void
    @State private var initial: Double?
    var body: some View {
        VStack(spacing: 2) {
            let value = studio.controls.bias
            Text(String(format: "%+.1f EV", value)).font(.caption2.monospacedDigit()).foregroundStyle(.yellow)
            ZStack {
                Capsule().fill(.white.opacity(0.65)).frame(width: 1, height: 80)
                Image(systemName: "sun.max.fill").foregroundStyle(Color.signal)
                    .offset(y: 40 - 80 * (value - range.lowerBound) / (range.upperBound - range.lowerBound))
            }.frame(width: 54, height: 94).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        if initial == nil { initial = value }
                        studio.controls.bias = min(
                            range.upperBound,
                            max(range.lowerBound, (initial ?? value) - drag.translation.height / 25))
                        touched()
                    }.onEnded { _ in
                        initial = nil
                        touched()
                    }
                )
                .accessibilityElement().accessibilityLabel("Exposure compensation")
                .accessibilityAdjustableAction { direction in
                    studio.controls.bias = min(
                        range.upperBound,
                        max(range.lowerBound, value + (direction == .increment ? 0.33 : -0.33)))
                    touched()
                }
            Button("Reset") {
                studio.controls.bias = 0
                touched()
            }.font(.caption).frame(height: 28).foregroundStyle(.red)
        }.padding(4).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
            .fixedSize()
    }
}
