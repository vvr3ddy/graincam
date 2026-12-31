import CoreMotion
import SwiftUI

struct Composition: View {
    let studio: Studio
    @AppStorage("grid") private var grid = true
    @AppStorage("level") private var level = false
    @State private var zoom: Double?
    @State private var bias: Double?
    @State private var point: CGPoint?
    @State private var angle = 0.0
    @State private var motion = CMMotionManager()
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let ratio = studio.recipe.aspect == 0 ? studio.nativeAspect : studio.recipe.aspect
            let width = min(size.width, size.height * ratio)
            let height = width / ratio
            ZStack {
                Viewfinder(renderer: studio.camera.renderer)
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
                        Rectangle().fill(abs(angle) < 0.02 ? Color.signal : .white).frame(width: 92, height: 1)
                            .rotationEffect(.radians(angle))
                    }
                    if let point {
                        Rectangle().stroke(Color.signal).frame(width: 52, height: 52).position(point)
                    }
                }.frame(width: width, height: height).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { drag in
                            let controls = studio.controls
                            guard !controls.locked else { return }
                            if bias == nil {
                                bias = controls.bias
                                let native = CGSize(width: studio.nativeAspect, height: 1)
                                let crop = studio.recipe.bounds(native)
                                let x = (crop.minX + drag.startLocation.x / width * crop.width) / native.width
                                let y = crop.minY + drag.startLocation.y / height * crop.height
                                let target = CGPoint(x: max(0, min(1, y)), y: max(0, min(1, 1 - x)))
                                if studio.limits.point && (!controls.manual || !controls.manualFocus) {
                                    point = drag.startLocation
                                    studio.camera.queue.async { [camera = studio.camera] in
                                        camera.apply(controls, point: target)
                                    }
                                }
                            }
                            if !controls.manual, let range = studio.limits.bias, let bias {
                                studio.controls.bias = min(
                                    range.upperBound,
                                    max(range.lowerBound, bias - drag.translation.height / 72))
                            }
                        }.onEnded { _ in bias = nil }
                    )
                    .simultaneousGesture(
                        MagnifyGesture().onChanged { event in
                            if zoom == nil { zoom = studio.controls.zoom }
                            let range = studio.limits.zoom
                            studio.controls.zoom = min(
                                range.upperBound, max(range.lowerBound, (zoom ?? 1) * event.magnification))
                        }.onEnded { _ in zoom = nil }
                    )
                    .task(id: point) {
                        try? await Task.sleep(for: .seconds(1))
                        if !Task.isCancelled { point = nil }
                    }
            }.frame(width: size.width, height: size.height)
        }.background(.black)
            .task(id: level && studio.ready) {
                guard level && studio.ready && motion.isDeviceMotionAvailable else { return }
                motion.deviceMotionUpdateInterval = 1.0 / 30
                motion.startDeviceMotionUpdates()
                defer { motion.stopDeviceMotionUpdates() }
                while !Task.isCancelled {
                    if let gravity = motion.deviceMotion?.gravity { angle = atan2(gravity.x, -gravity.y) }
                    try? await Task.sleep(for: .milliseconds(33))
                }
            }
    }
}
