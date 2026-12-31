@preconcurrency import AVFoundation
import AVKit
import MetalKit
import SwiftUI

/// UIKit owns geometry. AVFoundation delivers frames on the render queue.
/// The drawable pool is bounded so delayed GPU work drops frames instead of accumulating latency.
struct Viewfinder: UIViewRepresentable {
    let studio: Studio
    @MainActor final class Coordinator {
        let buttons: AVCaptureEventInteraction
        var lens = ""
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
        init(_ buttons: AVCaptureEventInteraction) { self.buttons = buttons }
    }
    func makeCoordinator() -> Coordinator {
        // The primary action includes Volume Down. Only secondary releases take stills.
        Coordinator(
            AVCaptureEventInteraction(
                primary: { event in
                    #if DEBUG
                        if event.phase == .ended { print("GRAIN_PRIMARY_RELEASE") }
                    #endif
                },
                secondary: { [weak studio] event in
                    guard event.phase == .ended else { return }
                    #if DEBUG
                        print("GRAIN_SECONDARY_RELEASE")
                    #endif
                    Task { @MainActor in studio?.hardwareShutter() }
                }))
    }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: Engine.device)
        #if DEBUG
            if FinderCheck.enabled {
                FinderCheck.mounted = view
                FinderCheck.builds += 1
            }
        #endif
        view.addInteraction(context.coordinator.buttons)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = false
        view.autoResizeDrawable = true
        view.colorPixelFormat = .bgra8Unorm
        if let layer = view.layer as? CAMetalLayer {
            layer.colorspace = Engine.space
            studio.camera.renderer.attach(layer)
        }
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        let coordinator = context.coordinator
        let id = studio.lens
        if id != coordinator.lens, let device = AVCaptureDevice(uniqueID: id) {
            coordinator.lens = id
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: view.layer)
            coordinator.rotation = rotation
            coordinator.observation = rotation.observe(
                \.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]
            ) { [weak studio] rotation, _ in
                let angle = rotation.videoRotationAngleForHorizonLevelPreview
                Task { @MainActor in
                    guard let studio, studio.lens == id else { return }
                    studio.previewAngle = angle
                    studio.camera.queue.async { [camera = studio.camera] in
                        if camera.device?.uniqueID == id { camera.orient(angle) }
                    }
                }
            }
        }
        coordinator.buttons.isEnabled = studio.active && studio.ready && studio.panel != .settings
    }
}

final class LiveRenderer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable
{
    let queue = DispatchQueue(label: "grain.frames", qos: .userInteractive)
    private let commands = Engine.device?.makeCommandQueue()
    private let slots = DispatchSemaphore(value: 2)
    private weak var layer: CAMetalLayer?
    private weak var owner: Studio?
    private var recipe: ColourGradeConfiguration?
    private var parameters: [CIVector]?
    #if DEBUG
        private var checkStart = 0.0
        private var firstPTS = 0.0
    #endif
    private var tick = 0
    private var renderFailed = false
    private var constrained = false
    private var diagnostics = false
    private var zebra = false
    private var peaking = false
    private var pixels = [UInt8](repeating: 0, count: 64 * 48 * 4)

    /// Sample a small graded image at reduced cadence. No full frame readback.
    private func histogram(_ image: CIImage) -> [Int] {
        let normalized = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let scaled = normalized.transformed(
            by: .init(scaleX: 64 / image.extent.width, y: 48 / image.extent.height))
        Engine.context.render(
            scaled, toBitmap: &pixels, rowBytes: 256, bounds: CGRect(x: 0, y: 0, width: 64, height: 48),
            format: .RGBA8, colorSpace: Engine.space)
        var bins = [Int](repeating: 0, count: 64)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let luminance = Int(pixels[i]) * 54 + Int(pixels[i + 1]) * 183 + Int(pixels[i + 2]) * 19
            bins[luminance >> 10] += 1
        }
        return bins
    }
    func attach(_ layer: CAMetalLayer) {
        nonisolated(unsafe) let drawableLayer = layer
        queue.async { self.layer = drawableLayer }
    }
    func update(
        _ recipe: ColourGradeConfiguration, owner: Studio, diagnostics: Bool, zebra: Bool,
        peaking: Bool
    ) {
        queue.async { [self] in
            self.owner = owner
            self.diagnostics = diagnostics
            self.zebra = zebra
            self.peaking = peaking
            if self.recipe?.profile != recipe.profile { parameters = Engine.uniforms(recipe.profile) }
            self.recipe = recipe
        }
    }
    var mirror = false
    var recordSound: Bool?
    private var movie: Movie?
    func finishMovie(_ failure: String? = nil) {
        recordSound = nil
        let complete: @Sendable (URL?, String?) -> Void = { [weak owner] url, message in
            Task { @MainActor in
                guard let camera = owner?.camera else { return }
                camera.queue.async { camera.movieFinished(url, failure ?? message) }
            }
        }
        if let movie { movie.finish(complete) } else { complete(nil, failure) }
        movie = nil
    }
    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if output is AVCaptureAudioDataOutput {
            movie?.appendAudio(sampleBuffer)
            return
        }
        guard let recipe, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
            let layer, slots.wait(timeout: .now()) == .success
        else { return }
        guard let command = commands?.makeCommandBuffer(), let drawable = layer.nextDrawable() else {
            slots.signal()
            return
        }
        let source = CIImage(cvPixelBuffer: buffer)
        if let sound = recordSound {
            do {
                guard let frame = Engine.render(source, recipe, parameters: parameters) else {
                    throw MovieError.write
                }
                if movie == nil { movie = try Movie(extent: frame.extent, sound: sound) }
                try movie?.append(frame, at: sampleBuffer.presentationTimeStamp)
            } catch { finishMovie(error.localizedDescription) }
        }
        let target = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        let bounds = recipe.bounds(source.extent.size)
        if tick % 30 == 0 {
            let system = ProcessInfo.processInfo
            constrained =
                system.isLowPowerModeEnabled || system.thermalState == .serious
                || system.thermalState == .critical
        }
        let fit = min(target.width / bounds.width, target.height / bounds.height)
        let scale = constrained ? min(1, fit * 0.75) : fit
        let resized = source.transformed(by: .init(scaleX: scale, y: scale))
        guard let rendered = Engine.render(resized, recipe, parameters: parameters) else {
            slots.signal()
            if !renderFailed {
                renderFailed = true
                Task { @MainActor [weak owner] in
                    owner?.ready = false
                    owner?.error = "Unable to render this grade. Choose another look."
                }
            }
            return
        }
        renderFailed = false
        var display = rendered
        if zebra || peaking {
            let edges =
                peaking ? resized.applyingFilter("CIEdges", parameters: ["inputIntensity": 3]) : resized
            let flags = CIVector(x: zebra ? 1 : 0, y: peaking ? 1 : 0)
            display =
                Engine.guides?.apply(extent: rendered.extent, arguments: [rendered, edges, flags]) ?? rendered
        }
        #if DEBUG
            if CameraCheck.enabled && tick == 10 {
                checkStart = CACurrentMediaTime()
                firstPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            }
            if CameraCheck.enabled && tick == 60 {
                let fps = 50 / (CACurrentMediaTime() - checkStart)
                let elapsed = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds - firstPTS
                print(
                    "GRAIN_CAMERA_SOURCE format=\(CVPixelBufferGetPixelFormatType(buffer)) elapsed=\(elapsed)"
                )
                print("GRAIN_CAMERA_VIDEO size=\(source.extent.size) submittedFPS=\(fps)")
                let before = CameraCheck.sample(source.cropped(to: bounds))
                let grid = CameraCheck.sample(rendered)
                Task { @MainActor [weak owner] in
                    owner?.checkSource = before
                    owner?.checkSample = grid
                    owner?.shoot()
                }
            }
        #endif
        if mirror {
            display = display.transformed(
                by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * display.extent.midX, ty: 0))
        }
        if scale < fit { display = display.transformed(by: .init(scaleX: fit / scale, y: fit / scale)) }
        let placed = display.transformed(
            by: .init(
                translationX: target.width / 2 - rendered.extent.midX,
                y: target.height / 2 - rendered.extent.midY))
        let canvas = CGRect(origin: .zero, size: target)
        let preview = placed.composited(over: CIImage(color: .black)).cropped(to: canvas)
        Engine.context.render(
            preview, to: drawable.texture, commandBuffer: command, bounds: canvas, colorSpace: Engine.space)
        command.present(drawable)
        command.addCompletedHandler { [slots] _ in slots.signal() }
        command.commit()
        tick += 1
        if tick % (constrained ? 12 : 6) == 1 {
            let bins = diagnostics ? histogram(rendered) : []
            let ratio = source.extent.width / source.extent.height
            Task { @MainActor [weak owner] in
                guard owner?.active == true else { return }
                if !bins.isEmpty { owner?.bins = bins }
                if owner?.nativeAspect != ratio { owner?.nativeAspect = ratio }
                if owner?.ready == false { owner?.ready = true }

            }
        }
    }
}
