@preconcurrency import AVFoundation
import CoreImage
import UIKit

// Session, output delegates and device mutations are confined to queue.
final class Camera: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate {
    let queue = DispatchQueue(label: "grain.camera", qos: .userInitiated)
    weak var owner: Studio?
    let session = AVCaptureSession()
    let audioOutput = AVCaptureAudioDataOutput()
    var microphoneInput: AVCaptureDeviceInput?
    let video = AVCaptureVideoDataOutput()
    let photo = AVCapturePhotoOutput()
    let renderer = LiveRenderer()
    var device: AVCaptureDevice?
    var current = Controls()
    private var meterTimer: DispatchSourceTimer?
    private func monitor() {
        guard meterTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            guard let self, let device = self.device else { return }
            let value = Readings(device)
            let zoom = Double(device.minAvailableVideoZoomFactor)...Double(device.maxAvailableVideoZoomFactor)
            let flash = device.isFlashAvailable && self.photo.supportedFlashModes.contains(.on)
            Task { @MainActor [weak owner = self.owner] in
                if owner?.readings != value { owner?.readings = value }
                if owner?.limits.zoom != zoom { owner?.limits.zoom = zoom }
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
        for event in [
            AVCaptureSession.interruptionEndedNotification, AVCaptureSession.runtimeErrorNotification,
            AVCaptureSession.wasInterruptedNotification,
        ] {
            center.addObserver(self, selector: #selector(changed(_:)), name: event, object: session)
        }
        center.addObserver(
            self, selector: #selector(pressure), name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(subjectChanged(_:)),
            name: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil)
    }
    @objc func subjectChanged(_ note: Notification) {
        let source = note.object as? AVCaptureDevice
        queue.async { [self] in
            guard let d = device,
                source === d,
                current.focusMode == .continuous,
                !current.locked
            else { return }
            let center = CGPoint(x: 0.5, y: 0.5)
            guard
                d.focusPointOfInterest != center
                    || (d.exposurePointOfInterest != center && !current.manual && !current.holdExposure)
            else { return }
            apply(current, point: center)
        }
    }
    @objc func pressure() {
        Engine.context.clearCaches()
        Task { await SwatchRenderer.shared.purge() }
    }
    @objc func changed(_ note: Notification) {
        let interrupted = note.name == AVCaptureSession.wasInterruptedNotification
        queue.async { [self] in
            guard wanted else { return }
            if interrupted {
                Task { @MainActor [weak owner] in if owner?.recording == true { owner?.toggleMovie() } }
                fail("Camera interrupted. Waiting for access.")
            } else if !session.isRunning {
                start()
            }
        }
    }
    func fail(_ text: String) {
        Task { @MainActor [weak owner] in
            owner?.error = text
            owner?.busy = false
        }
    }
    func stop() {
        wanted = false
        meterTimer?.cancel()
        meterTimer = nil
        session.stopRunning()
    }
    func start() {
        guard Engine.kernel != nil, Engine.device != nil else {
            return fail("Metal colour processing unavailable.")
        }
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
            let preferred = UserDefaults.standard.string(forKey: "preferredLens")
            guard
                let d = Self.lenses().first(where: { $0.uniqueID == preferred })
                    ?? AVCaptureDevice.default(for: .video),
                let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input)
            else {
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
            configurePixelFormat()
            video.setSampleBufferDelegate(renderer, queue: renderer.queue)
            video.alwaysDiscardsLateVideoFrames = true
            orient()
            configureOutput()
        }
        if !session.isRunning { session.startRunning() }
        guard session.isRunning else { return fail("Camera failed to start. Reopen the finder to retry.") }
        if initialMode { configure() }
        monitor()
    }
    /// Core Image can consume native YUV directly, avoiding a BGRA conversion in AVFoundation.
    func configurePixelFormat() {
        let formats = video.availableVideoPixelFormatTypes
        let preferred = [
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelFormatType_32BGRA,
        ]
        if let format = preferred.first(where: formats.contains) {
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format]
        }
    }
    /// Both output connections use the landscape view's sensor compensation.
    /// Mirror only the selfie finder. Still files and recordings stay unmirrored.
    func orient(_ angle: CGFloat = 0) {
        for output in [video as AVCaptureOutput, photo] {
            guard let link = output.connection(with: .video), link.isVideoRotationAngleSupported(angle) else {
                continue
            }
            link.videoRotationAngle = angle
            if link.isVideoMirroringSupported {
                link.automaticallyAdjustsVideoMirroring = false
                link.isVideoMirrored = false
            }
        }
        renderer.queue.async { [renderer, front = device?.position == .front] in renderer.mirror = front }
    }
    var pending: CaptureRequest?
    var captureID: Int64?
}
