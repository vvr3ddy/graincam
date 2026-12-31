@preconcurrency import AVFoundation
import UIKit
import CoreImage

@MainActor @Observable final class Studio {
    let profiles = ProfileStore()
    var delay = 0
    var countdown = 0
    var burstRemaining = 0
    private var timer: Task<Void,Never>?
    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults:["strength":1.0,"haptics":true])
        recipe.profile = profiles.all.first { $0.id == defaults.string(forKey:"defaultProfile") } ?? FilterProfile.builtins[0]
        recipe.strength = defaults.double(forKey:"strength")
        recipe.aspect = defaults.double(forKey:"aspect")
    }
    func trigger() {
        guard ready && !busy && countdown == 0 else { return }
        burstRemaining = delay < 0 ? 2 : 0
        countdown = max(delay,0)
        timer = Task {
            while countdown > 0 {
                try? await Task.sleep(for:.seconds(1))
                guard !Task.isCancelled else { return }
                countdown -= 1
            }
            if !Task.isCancelled { shoot() }
        }
    }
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
    var bins = [Int]()
    var peaking = false { didSet { refresh() } }
    var zebra = false { didSet { refresh() } }
    func refresh() {
        camera.renderer.update(recipe,owner:self,thumbnails:browsing,diagnostics:pro,zebra:zebra,peaking:peaking)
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
    func receive(_ request: CaptureRequest) async {
        guard let data = request.original else { busy = false; return }
        defer {
            busy = false
            if burstRemaining > 0 && ready && error == nil {
                burstRemaining -= 1
                shoot()
            }
        }
        do {
            let shot = try await PhotoLibrary.shared.capture(data, recipe:request.recipe, raw:request.negative,latitude:request.location?.latitude,longitude:request.location?.longitude)
            try await PhotoLibrary.shared.develop(shot)
            shots.insert(shot,at:0)
            if request.mode == .raw && request.negative == nil { error = "Original saved, but the camera did not deliver a DNG." }
            let defaults = UserDefaults.standard
            var copies = [URL]()
            if defaults.bool(forKey:"original") { copies.append(shot.original) }
            if defaults.bool(forKey:"processed") { copies.append(shot.developed) }
            if !copies.isEmpty { try await PhotoLibrary.shared.export(copies) }
        } catch { self.error = error.localizedDescription }
    }
    func activate(_ active: Bool) {
        geotags.enable(active && UserDefaults.standard.bool(forKey:"geotag"))
        refresh()
        camera.queue.async { [camera] in
            camera.owner = self
            if active { camera.start() } else { camera.stop() }
        }
        if !active { ready = false; timer?.cancel(); countdown = 0; burstRemaining = 0 }
    }
    let geotags = Geotags()
    var modes: [Mode] {
        Mode.allCases.filter { ($0 != .raw || limits.raw) && ($0 != .portrait || limits.depth) }
    }
    var mode = Mode.photo {
        didSet {
            recipe.mono = mode == .monochrome
            recipe.night = mode == .night
            recipe.portrait = mode == .portrait
            recipe.aspect = mode == .square ? 1 : mode == .landscape ? 1.5 : UserDefaults.standard.double(forKey:"aspect")
        }
    }
    func shoot() {
        guard !busy, ready else { return }
        if UserDefaults.standard.bool(forKey:"haptics") { UIImpactFeedbackGenerator(style:.medium).impactOccurred() }
        busy = true
        let request = CaptureRequest(recipe:recipe,mode:mode,location:geotags.coordinate)
        camera.queue.async { [camera] in camera.capture(request) }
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
    private var meterTimer: DispatchSourceTimer?
    private func monitor() {
        guard meterTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue:queue)
        timer.schedule(deadline:.now(),repeating:.milliseconds(250))
        timer.setEventHandler { [weak self] in
            guard let self, let device = self.device else { return }
            let value = String(format:"ISO %.0f    1/%.0f s    %+.1f EV",device.iso,1/device.exposureDuration.seconds,device.exposureTargetOffset)
            let flash = device.isFlashAvailable && self.photo.supportedFlashModes.contains(.on)
            Task { @MainActor [weak owner = self.owner] in
                owner?.meter = value
                if owner?.limits.flash != flash { owner?.limits.flash = flash }
            }
        }
        meterTimer = timer
        timer.resume()
    }
    var initialMode = true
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
        meterTimer?.cancel()
        meterTimer = nil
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
            let preferred = UserDefaults.standard.string(forKey:"preferredLens")
            guard let d = Self.lenses().first(where: { $0.uniqueID == preferred }) ?? AVCaptureDevice.default(for: .video),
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
            configureOutput()
        }
        if !session.isRunning { session.startRunning() }
        if initialMode { configure() }
        monitor()
    }
    func orient() {
        for output in [video as AVCaptureOutput, photo] {
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }
    var pending: CaptureRequest?
    var captureID: Int64?
}
