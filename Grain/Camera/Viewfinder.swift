import SwiftUI
import MetalKit
@preconcurrency import AVFoundation

/// UIKit owns geometry. AVFoundation delivers frames on the render queue.
/// The drawable pool is bounded so delayed GPU work drops frames instead of accumulating latency.
struct Viewfinder: UIViewRepresentable {
    let renderer: LiveRenderer
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame:.zero,device:Engine.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = false
        view.autoResizeDrawable = true
        view.colorPixelFormat = .bgra8Unorm
        if let layer = view.layer as? CAMetalLayer { layer.colorspace = Engine.space; renderer.attach(layer) }
        return view
    }
    func updateUIView(_ view: MTKView,context:Context) {}
}

final class LiveRenderer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label:"grain.frames",qos:.userInteractive)
    private let commands = Engine.device?.makeCommandQueue()
    private let slots = DispatchSemaphore(value:2)
    private weak var layer: CAMetalLayer?
    private weak var owner: Studio?
    private var recipe: ColourGradeConfiguration?
    private var parameters: [CIVector]?
    private var tick = 0
    private var thumbnails = false
    private var diagnostics = false
    private var zebra = false
    func attach(_ layer: CAMetalLayer) {
        nonisolated(unsafe) let drawableLayer = layer
        queue.async { self.layer = drawableLayer }
    }
    func update(_ recipe: ColourGradeConfiguration, owner:Studio, thumbnails:Bool, diagnostics:Bool, zebra:Bool) {
        queue.async { [self] in
            self.owner = owner
            self.thumbnails = thumbnails
            self.diagnostics = diagnostics
            self.zebra = zebra
            if self.recipe?.profile != recipe.profile { parameters = Engine.uniforms(recipe.profile) }
            self.recipe = recipe
        }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        guard let recipe, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let layer, slots.wait(timeout:.now()) == .success else { return }
        guard let command = commands?.makeCommandBuffer(), let drawable = layer.nextDrawable() else {
            slots.signal()
            return
        }
        let source = CIImage(cvPixelBuffer:buffer)
        let target = CGSize(width:drawable.texture.width,height:drawable.texture.height)
        let bounds = recipe.bounds(source.extent.size)
        let scale = min(target.width/bounds.width,target.height/bounds.height)
        let resized = source.transformed(by:.init(scaleX:scale,y:scale))
        let rendered = Engine.render(resized,recipe,parameters:parameters)
        let placed = rendered.transformed(by:.init(translationX:target.width/2-rendered.extent.midX,y:target.height/2-rendered.extent.midY))
        let canvas = CGRect(origin:.zero,size:target)
        let preview = placed.composited(over:CIImage(color:.black)).cropped(to:canvas)
        Engine.context.render(preview,to:drawable.texture,commandBuffer:command,bounds:canvas,colorSpace:Engine.space)
        command.present(drawable)
        command.addCompletedHandler { [slots] _ in slots.signal() }
        command.commit()
        tick += 1
        if tick % 6 == 1 {
            let ratio = source.extent.width/source.extent.height
            let factor = 200/source.extent.width
            let small = source.transformed(by:.init(scaleX:factor,y:factor))
            let sample = thumbnails ? Engine.context.createCGImage(small,from:small.extent) : nil
            Task { @MainActor [weak owner] in
                owner?.nativeAspect = ratio
                owner?.ready = true
                if let sample { owner?.sample = sample }
            }
        }
    }
}
