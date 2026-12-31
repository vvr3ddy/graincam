@preconcurrency import AVFoundation
import CoreImage
import UIKit

@MainActor @Observable final class Studio {
    let profiles = ProfileStore()
    var delay = 0
    var countdown = 0
    var burstRemaining = 0
    private var timer: Task<Void, Never>?
    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["strength": 1.0, "haptics": true])
        recipe.profile =
            profiles.all.first { $0.id == defaults.string(forKey: "defaultProfile") }
            ?? FilterProfile.builtins[0]
        recipe.strength = defaults.double(forKey: "strength")
        recipe.aspect = defaults.double(forKey: "aspect")
    }
    func trigger() {
        guard ready && !busy && countdown == 0 else { return }
        burstRemaining = delay < 0 ? 2 : 0
        countdown = max(delay, 0)
        timer = Task {
            while countdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                countdown -= 1
            }
            if !Task.isCancelled { shoot() }
        }
    }
    func cancelCountdown() {
        timer?.cancel()
        countdown = 0
        burstRemaining = 0
    }
    #if DEBUG
        var checkSample = [UInt8]()
        var checkSource = [UInt8]()
    #endif
    let camera = Camera()
    var recipe = ColourGradeConfiguration(profile: FilterProfile.builtins[0]) {
        didSet { refresh() }
    }
    var limits = Limits()
    var lens = ""
    var readings = Readings()
    var zoom: Double {
        get { limits.usesCrop ? recipe.crop : controls.zoom }
        set {
            let range = limits.adjustmentRange
            let factor = min(range.upperBound, max(range.lowerBound, newValue))
            if limits.usesCrop { recipe.crop = factor } else { controls.zoom = factor }
        }
    }
    var histogram = false { didSet { refresh() } }
    func setManualExposure(_ enabled: Bool, thirds: Int = 0) {
        guard let duration = limits.time, let iso = limits.iso else { return }
        var next = controls
        if enabled {
            next.locked = false
            next.holdExposure = false
            if !next.manual && readings.seconds > 0 {
                next.time = readings.seconds
                next.iso = min(iso.upperBound, max(iso.lowerBound, readings.sensitivity))
            }
            next.time = min(
                duration.upperBound, max(duration.lowerBound, next.time * exp2(Double(thirds) / 3)))
        }
        next.manual = enabled
        controls = next
    }
    func switchLens(_ id: String) {
        guard !busy, !recording, lens != id else { return }
        camera.queue.async { [camera] in camera.change(id) }
    }
    func focus(_ point: CGPoint, focusOnly: Bool = false) {
        if !controls.manualFocus && !controls.locked {
            readings.focusLocked = false
            readings.focusing = true
        }
        camera.queue.async { [camera, controls] in camera.apply(controls, point: point, focusOnly: focusOnly)
        }
    }
    /// Cycles AF-C -> AF-S -> MF (skipping unsupported modes), starting manual
    /// focus from the current lens position to avoid a focus jump.
    func cycleFocusMode() {
        guard limits.canFocus, !controls.locked else { return }
        var next = controls.focusMode
        for _ in 0..<3 {
            next = next.next
            if next == .single && !limits.singleFocus { continue }
            if next == .manual && !limits.manualFocus { continue }
            break
        }
        guard next != controls.focusMode else { return }
        if next == .manual && readings.focus > 0 { controls.focus = readings.focus }
        controls.focusMode = next
        if next != .manual { focus(.init(x: 0.5, y: 0.5), focusOnly: true) }
    }
    var controls = Controls() {
        didSet { camera.queue.async { [camera, controls] in camera.apply(controls) } }
    }
    var active = false
    var ready = false
    var previewAngle: CGFloat = 0
    var nativeAspect = 4.0 / 3
    private var lastPress = ContinuousClock.now - .seconds(1)
    func hardwareShutter() {
        guard active, ready, !busy, countdown == 0, panel != .settings,
            lastPress.duration(to: .now) > .milliseconds(350)
        else { return }
        lastPress = .now
        trigger()
    }
    var panel: FinderPanel? { didSet { refresh() } }
    func toggle(_ next: FinderPanel) { panel = panel == next ? nil : next }
    var bins = [Int]()
    var peaking = false { didSet { refresh() } }
    var zebra = false { didSet { refresh() } }
    func refresh() {
        camera.renderer.update(
            recipe, owner: self, diagnostics: histogram || panel == .exposure, zebra: zebra, peaking: peaking)
    }
    var error: String?
    var captureTick = 0
    var busy = false
    var recording = false
    var finishing = false
    var movies = [URL]()
    var shots: [Shot] = []
    func replace(_ shot: Shot) {
        if let index = shots.firstIndex(where: { $0.id == shot.id }) { shots[index] = shot }
    }
    func load() async {
        do {
            movies = try await PhotoLibrary.shared.movieFiles()
            shots = try await PhotoLibrary.shared.list()
            for shot in shots where !FileManager.default.fileExists(atPath: shot.developed.path) {
                try await PhotoLibrary.shared.develop(shot)
            }
        } catch { self.error = error.localizedDescription }
    }
    func receive(_ request: CaptureRequest) async {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--button-check") {
                print("GRAIN_STILL_RECEIVED count=\(captureTick) bytes=\(request.original?.count ?? 0)")
                busy = false
                return
            }
            if CameraCheck.enabled {
                await CameraCheck.compare(request, preview: checkSample, ungraded: checkSource)
                exit(0)
            }
        #endif
        guard let data = request.original else {
            busy = false
            return
        }
        defer {
            busy = false
            if burstRemaining > 0 && ready && error == nil {
                burstRemaining -= 1
                shoot()
            }
        }
        do {
            let shot = try await PhotoLibrary.shared.capture(
                data, recipe: request.recipe, raw: request.negative, latitude: request.location?.latitude,
                longitude: request.location?.longitude)
            try await PhotoLibrary.shared.develop(shot)
            shots.insert(shot, at: 0)
            if request.mode == .raw && request.negative == nil {
                error = "Original saved, but the camera did not deliver a DNG."
            }
            let defaults = UserDefaults.standard
            var copies = [URL]()
            if defaults.bool(forKey: "original") { copies.append(shot.original) }
            if defaults.bool(forKey: "processed") { copies.append(shot.developed) }
            if !copies.isEmpty { try await PhotoLibrary.shared.export(copies) }
        } catch { self.error = error.localizedDescription }
    }
    func activate(_ active: Bool) {
        #if DEBUG && targetEnvironment(simulator)
            if FinderCheck.enabled { return }
        #endif
        self.active = active
        geotags.enable(active && UserDefaults.standard.bool(forKey: "geotag"))
        refresh()
        camera.queue.async { [camera] in
            camera.owner = self
            if active { camera.start() } else { camera.stop() }
        }
        if !active {
            if recording { toggleMovie() }
            ready = false
            timer?.cancel()
            countdown = 0
            burstRemaining = 0
        }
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
            recipe.aspect =
                mode == .square
                ? 1 : mode == .landscape ? 1.5 : UserDefaults.standard.double(forKey: "aspect")
        }
    }
    func shoot() {
        guard active, !busy, ready else { return }
        if UserDefaults.standard.bool(forKey: "haptics") {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        captureTick += 1
        busy = true
        let request = CaptureRequest(recipe: recipe, mode: mode, location: geotags.coordinate)
        camera.queue.async { [camera] in camera.capture(request) }
    }
}
