@preconcurrency import AVFoundation
import CoreImage

/// Writer and both capture delegates share LiveRenderer.queue. Dimensions stay fixed
/// during recording even if the drawable changes size.
final class Movie {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private var start: CMTime?
    init(extent: CGRect, sound: Bool) throws {
        var directory = URL.documentsDirectory
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--finder-check") {
                directory = .temporaryDirectory
            }
        #endif
        url = directory.appending(path: UUID().uuidString + ".mov")
        let width = Int(extent.width) / 2 * 2
        let height = Int(extent.height) / 2 * 2
        size = CGSize(width: width, height: height)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: video,
            sourcePixelBufferAttributes: [
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
        guard writer.canAdd(video) else { throw MovieError.write }
        writer.add(video)
        if sound {
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 96000,
                ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw MovieError.write }
            writer.add(input)
            audio = input
        } else {
            audio = nil
        }
        guard writer.startWriting() else { throw writer.error ?? MovieError.write }
    }
    func append(_ image: CIImage, at time: CMTime) throws {
        guard writer.status == .writing else { throw writer.error ?? MovieError.write }
        if start == nil {
            writer.startSession(atSourceTime: time)
            start = time
        }
        guard video.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var frame: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &frame) == kCVReturnSuccess, let frame else {
            throw MovieError.write
        }
        let normalized = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let output = normalized.transformed(
            by: .init(scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
        Engine.context.render(
            output, to: frame, bounds: CGRect(origin: .zero, size: size), colorSpace: Engine.space)
        guard adaptor.append(frame, withPresentationTime: time) else {
            throw writer.error ?? MovieError.write
        }
    }
    func appendAudio(_ sample: CMSampleBuffer) {
        guard let start, sample.presentationTimeStamp >= start, writer.status == .writing,
            let audio, audio.isReadyForMoreMediaData
        else { return }
        audio.append(sample)
    }
    func finish(_ complete: @escaping @Sendable (URL?, String?) -> Void) {
        guard writer.status == .writing else {
            complete(nil, writer.error?.localizedDescription ?? MovieError.write.localizedDescription)
            return
        }
        guard start != nil else {
            writer.cancelWriting()
            complete(nil, MovieError.write.localizedDescription)
            return
        }
        video.markAsFinished()
        audio?.markAsFinished()
        nonisolated(unsafe) let completed = writer
        writer.finishWriting { [url] in
            let writer = completed
            if writer.status == .completed {
                complete(url, nil)
            } else {
                complete(nil, writer.error?.localizedDescription ?? MovieError.write.localizedDescription)
            }
        }
    }
}
enum MovieError: LocalizedError {
    case write
    var errorDescription: String? { "Could not record the movie. Check available storage and try again." }
}

extension Camera {
    func record(sound: Bool) {
        guard wanted, session.isRunning else { return movieFinished(nil, "Camera unavailable.") }
        if sound {
            guard let microphone = AVCaptureDevice.default(for: .audio),
                let input = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(input)
            else {
                return movieFinished(nil, "Microphone unavailable. Turn off movie audio to record silently.")
            }
            session.beginConfiguration()
            session.addInput(input)
            guard session.canAddOutput(audioOutput) else {
                session.removeInput(input)
                session.commitConfiguration()
                return movieFinished(nil, "Cannot add microphone to this session.")
            }
            session.addOutput(audioOutput)
            audioOutput.setSampleBufferDelegate(renderer, queue: renderer.queue)
            microphoneInput = input
            session.commitConfiguration()
        }
        renderer.queue.async { [renderer] in renderer.recordSound = sound }
    }
    func movieFinished(_ url: URL?, _ message: String?) {
        if let input = microphoneInput {
            session.beginConfiguration()
            session.removeOutput(audioOutput)
            session.removeInput(input)
            microphoneInput = nil
            session.commitConfiguration()
        }
        Task { @MainActor [weak owner] in
            owner?.recording = false
            owner?.finishing = false
            if let url { owner?.movies.insert(url, at: 0) }
            if let message { owner?.error = message }
        }
    }
}
extension Studio {
    func toggleMovie() {
        guard !finishing else { return }
        if recording {
            finishing = true
            // Serialize stop behind any pending microphone/session configuration.
            camera.queue.async { [camera] in
                camera.renderer.queue.async { [renderer = camera.renderer] in renderer.finishMovie() }
            }
            return
        }
        guard active, ready, !busy else { return }
        var sound = UserDefaults.standard.bool(forKey: "movieAudio")
        #if DEBUG
            if FinderCheck.enabled { sound = false }
        #endif
        if sound && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                Task { @MainActor in
                    if !allowed {
                        self?.error = "Enable microphone access or switch off movie audio."
                    } else if self?.active == true && self?.recording == false {
                        self?.toggleMovie()
                    }
                }
            }
            return
        }
        recording = true
        camera.queue.async { [camera, sound] in camera.record(sound: sound) }
    }
}
