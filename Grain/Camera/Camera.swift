@preconcurrency import AVFoundation
import UIKit
import CoreImage

@MainActor @Observable final class Studio {
    let profiles = ProfileStore()
    var sample: CGImage?
    let camera = Camera()
    var recipe = ColourGradeConfiguration(profile: FilterProfile.builtins[0]) {
        didSet { refresh() }
    }
    var limits = Limits()
    var lens = ""
    var meter = ""
    var controls = Controls() {
        didSet { camera.queue.async { [camera, controls] in camera.apply(controls) } }
    }
    var ready = false
    var nativeAspect = 0.75
    var browsing = false { didSet { refresh() } }
    var pro = false { didSet { refresh() } }
    var zebra = false { didSet { refresh() } }
    func refresh() {
        camera.renderer.update(recipe,owner:self,thumbnails:browsing,diagnostics:pro,zebra:zebra)
    }
    var error: String?
    var busy = false
    var shots: [Shot] = []
    func replace(_ shot: Shot) {
        if let index = shots.firstIndex(where: { $0.id == shot.id }) { shots[index] = shot }
    }
    func load() async {
        do {
            shots = try await PhotoLibrary.shared.list()
            for shot in shots where !FileManager.default.fileExists(atPath:shot.developed.path) {
                try await PhotoLibrary.shared.develop(shot)
            }
        } catch { self.error = error.localizedDescription }
    }
    func receive(_ data: Data, recipe: ColourGradeConfiguration) async {
        defer { busy = false }
        do {
            let shot = try await PhotoLibrary.shared.capture(data, recipe:recipe)
            shots.insert(shot,at:0)
            try await PhotoLibrary.shared.develop(shot)
            let defaults = UserDefaults.standard
            var copies = [URL]()
            if defaults.bool(forKey:"original") { copies.append(shot.original) }
            if defaults.bool(forKey:"processed") { copies.append(shot.developed) }
            if !copies.isEmpty { try await PhotoLibrary.shared.export(copies) }
        } catch { self.error = error.localizedDescription }
    }
    func activate(_ active: Bool) {
        refresh()
        camera.queue.async { [camera] in
            camera.owner = self
            if active { camera.start() } else { camera.stop() }
        }
        if !active { ready = false }
    }
    func shoot() {
        guard !busy, ready else { return }
        busy = true
        camera.queue.async { [camera, recipe] in camera.capture(recipe) }
    }
}

// Session, output delegates and device mutations are confined to queue.
final class Camera: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate {
    let queue = DispatchQueue(label: "grain.camera", qos: .userInitiated)
    weak var owner: Studio?
    let session = AVCaptureSession()
    let video = AVCaptureVideoDataOutput()
    let photo = AVCapturePhotoOutput()
    let renderer = LiveRenderer()
    var device: AVCaptureDevice?
    var current = Controls()
    var tick = 0
    var wanted = false
    override init() {
        super.init()
        let center = NotificationCenter.default
        for event in [AVCaptureSession.interruptionEndedNotification, AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            center.addObserver(self, selector: #selector(changed(_:)), name: event, object: session)
        }
        center.addObserver(self, selector: #selector(pressure), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }
    @objc func pressure() { Engine.context.clearCaches() }
    @objc func changed(_ note: Notification) {
        let interrupted = note.name == AVCaptureSession.wasInterruptedNotification
        queue.async { [self] in
            guard wanted else { return }
            if interrupted { fail("Camera interrupted. Waiting for access.") }
            else if !session.isRunning { start() }
        }
    }
    func fail(_ text: String) {
        Task { @MainActor [weak owner] in owner?.error = text; owner?.busy = false }
    }
    func stop() {
        wanted = false
        session.stopRunning()
    }
    func start() {
        guard Engine.kernel != nil, Engine.device != nil else { return fail("Metal colour processing unavailable.") }
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [self] _ in
                queue.async { if self.wanted { self.start() } }
            }
            return
        case .authorized: break
        default: return fail("Camera access unavailable. Check Settings or device restrictions.")
        }
        if device == nil {
            session.beginConfiguration()
            session.sessionPreset = .photo
            defer { session.commitConfiguration() }
            guard let d = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input) else {
                return fail("No camera available. Connect a physical iPhone.")
            }
            session.addInput(input)
            for output in [video as AVCaptureOutput, photo] {
                guard session.canAddOutput(output) else {
                    for o in session.outputs { session.removeOutput(o) }
                    session.removeInput(input)
                    return fail("Camera outputs unavailable.")
                }
                session.addOutput(output)
            }
            device = d
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            video.setSampleBufferDelegate(renderer, queue: renderer.queue)
            video.alwaysDiscardsLateVideoFrames = true
            orient()
        }
        if !session.isRunning { session.startRunning() }
        configure()
    }
    func orient() {
        for output in [video as AVCaptureOutput, photo] {
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }
    var pending: ColourGradeConfiguration?
    func capture(_ recipe: ColourGradeConfiguration) {
        pending = recipe
        guard session.isRunning, !session.isInterrupted else { return fail("Camera unavailable.") }
        let settings = AVCapturePhotoSettings()
        if current.flash && device?.isFlashAvailable == true && photo.supportedFlashModes.contains(.on) { settings.flashMode = .on }
        if photo.isShutterSoundSuppressionSupported { settings.isShutterSoundSuppressionEnabled = UserDefaults.standard.bool(forKey: "silent") }
        photo.capturePhoto(with: settings, delegate: self)
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        queue.async { [self] in
            guard let data else { return fail(error?.localizedDescription ?? "Capture failed.") }
            guard let recipe = pending else { return fail("Missing capture settings.") }
            Task { @MainActor [weak owner] in await owner?.receive(data,recipe:recipe) }
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error { queue.async { self.fail(error.localizedDescription) } }
    }
}
