#if DEBUG
    import AVFoundation
    import MetalKit

    /// Exercise the real session and views. No scene data leaves the device.
    /// Test clips live in the temporary directory and are removed after validation.
    @MainActor enum FinderCheck {
        static let enabled = ProcessInfo.processInfo.arguments.contains("--finder-check")
        static weak var mounted: MTKView?
        static var builds = 0
        static func run(_ studio: Studio) async throws {
            func wait(_ condition: () -> Bool) async throws {
                for _ in 0..<150 {
                    if condition() { return }
                    try await Task.sleep(for: .milliseconds(80))
                }
                throw MovieError.write
            }
            #if targetEnvironment(simulator)
                try await wait { mounted != nil && mounted?.drawableSize.width ?? 0 > 0 }
            #else
                try await wait { studio.ready && !studio.lens.isEmpty && mounted != nil }
            #endif
            guard let view = mounted else { return }
            let size = view.drawableSize
            let originalLens = studio.lens
            for panel in [FinderPanel.grading, .exposure, .settings, .grading] {
                studio.panel = panel
                if panel == .grading {
                    for group in ["Ricoh", "Kodak", "Nikon"] {
                        guard let profile = studio.profiles.profiles(in: group).first else { continue }
                        studio.recipe.profile = profile
                        try await Task.sleep(for: .milliseconds(300))
                    }
                }
                try await Task.sleep(for: .milliseconds(350))
                precondition(view === mounted && view.drawableSize == size && builds == 1)
            }
            studio.panel = nil
            try await Task.sleep(for: .milliseconds(300))
            precondition(
                view === mounted && view.drawableSize == size && builds == 1 && size.width > size.height)
            print("GRAIN_LAYOUT_PASS drawable=\(size) mounts=\(builds)")
            #if !targetEnvironment(simulator)
                studio.panel = .grading
                let profile = studio.recipe.profile
                print(
                    "GRAIN_CAPABILITIES front=\(studio.limits.front) zoom=\(studio.limits.zoom) lock=\(studio.limits.lock) bias=\(String(describing:studio.limits.bias))"
                )
                let target = min(
                    studio.limits.adjustmentRange.upperBound, studio.limits.adjustmentRange.lowerBound * 1.5)
                studio.zoom = target
                try await wait {
                    abs((studio.limits.usesCrop ? studio.recipe.crop : studio.readings.zoom) - target) < 0.05
                }
                print("GRAIN_ZOOM_PASS target=\(target) crop=\(studio.limits.usesCrop)")
                studio.panel = nil
                studio.focus(.init(x: 0.45, y: 0.45))
                if let range = studio.limits.bias, range.contains(0.5) {
                    studio.controls.bias = 0.5
                    try await wait { studio.readings.bias.hasPrefix("+0.5") }
                    print("GRAIN_BIAS_PASS")
                    studio.controls.bias = 0
                }
                if studio.limits.lock {
                    studio.controls.locked = true
                    try await Task.sleep(for: .milliseconds(250))
                    let camera = studio.camera
                    let locked = await withCheckedContinuation { continuation in
                        camera.queue.async {
                            continuation.resume(
                                returning: camera.device?.focusMode == .locked
                                    && camera.device?.exposureMode == .locked)
                        }
                    }
                    precondition(locked)
                    print("GRAIN_LOCK_PASS")
                    studio.controls.locked = false
                }
                if let opposite = studio.limits.opposite {
                    studio.switchLens(opposite)
                    try await wait { studio.lens == opposite }
                    try await Task.sleep(for: .milliseconds(650))
                    print(
                        "GRAIN_FRONT rotation=\(studio.previewAngle) ratio=\(studio.nativeAspect) front=\(studio.limits.front)"
                    )
                    studio.switchLens(originalLens)
                    try await wait { studio.lens == originalLens }
                    try await Task.sleep(for: .milliseconds(450))
                    print("GRAIN_REAR rotation=\(studio.previewAngle) ratio=\(studio.nativeAspect)")
                    precondition(studio.recipe.profile == profile)
                    print("GRAIN_LENS_ROUNDTRIP_PASS")
                }
                studio.activate(false)
                try await Task.sleep(for: .milliseconds(450))
                studio.activate(true)
                try await wait { studio.ready }
                precondition(studio.recipe.profile == profile)
                print("GRAIN_FINDER_PASS drawable=\(size) mounts=\(builds) zoom=\(target)")
                let before = Set(studio.movies)
                studio.toggleMovie()
                try await Task.sleep(for: .seconds(2))
                guard studio.recording else { throw MovieError.write }
                studio.toggleMovie()
                try await wait { !studio.recording }
                guard let url = studio.movies.first, !before.contains(url),
                    url.deletingLastPathComponent().standardizedFileURL
                        == URL.temporaryDirectory.standardizedFileURL
                else { throw MovieError.write }
                defer { try? FileManager.default.removeItem(at: url) }
                let asset = AVURLAsset(url: url)
                let duration = try await asset.load(.duration)
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard let track = tracks.first, duration.seconds > 0.2 else { throw MovieError.write }
                let dimensions = try await track.load(.naturalSize)
                let generator = AVAssetImageGenerator(asset: asset)
                let frame = try await generator.image(at: .zero)
                precondition(frame.image.width > 0 && frame.image.height > 0)
                print("GRAIN_MOVIE_PASS duration=\(duration.seconds) size=\(dimensions)")
            #endif
        }
    }
#endif
