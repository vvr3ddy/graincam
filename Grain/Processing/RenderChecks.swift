#if DEBUG
    import CoreImage
    import Foundation

    /// Runs only when explicitly requested by the simulator test harness.
    enum RenderChecks {
        @MainActor static func run() async throws {
            let exposure = Studio()
            exposure.limits.iso = 50...800
            exposure.limits.time = 0.001...1
            exposure.readings.seconds = 0.01
            exposure.readings.sensitivity = 200
            exposure.setManualExposure(true, thirds: 3)
            precondition(exposure.controls.manual && exposure.controls.time == 0.02 && exposure.controls.iso == 200)
            exposure.setManualExposure(true, thirds: -3)
            precondition(exposure.controls.time == 0.01)
            exposure.setManualExposure(true, thirds: -30)
            precondition(exposure.controls.time == 0.001)
            exposure.setManualExposure(true, thirds: 60)
            precondition(exposure.controls.time == 1)
            let suite = "grain.checks." + UUID().uuidString
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = ProfileStore(defaults: defaults)
            var custom = store.save(FilterProfile.builtins[0])
            custom.intensity = 0.63
            custom.name = "Check"
            custom[.greenBlue] = -0.24
            custom[.magentaL] = 0.15
            _ = store.save(custom)
            store.star(custom)
            store.select(custom)
            let reloaded = ProfileStore(defaults: defaults)
            precondition(reloaded.profiles(in: "Recent") == [custom])
            precondition(reloaded.profiles(in: "Favourites") == [custom])
            let duplicate = reloaded.save(custom, duplicate: true)
            precondition(duplicate.id != custom.id && duplicate.values == custom.values)
            reloaded.delete(custom)
            precondition(reloaded.profiles(in: "Custom") == [duplicate])
            let swatches = SwatchRenderer.shared
            let first = await swatches.render(nil, profile: custom)
            let again = await swatches.render(nil, profile: custom)
            precondition(first != nil && first === again)
            custom[.exposure] = 1
            let edited = await swatches.render(nil, profile: custom)
            precondition(edited != nil && first !== edited)
            let neutral = FilterProfile(id: "identity", family: "Checks", name: "Identity", values: [:])
            var limits = Limits()
            limits.cropLimit = 2.8
            precondition(limits.usesCrop && limits.presets == [1, 2])
            limits.zoom = 1...8
            limits.stops = [2, 5, 10]
            precondition(!limits.usesCrop && limits.presets == [1, 2, 5])
            let original = ColourGradeConfiguration(profile: neutral)
            var cropped = original
            cropped.crop = 2
            precondition(
                cropped.bounds(CGSize(width: 4000, height: 3000))
                    == CGRect(x: 1000, y: 750, width: 2000, height: 1500))
            let source = CIImage(
                color: CIColor(red: 0.72, green: 0.42, blue: 0.27, colorSpace: Engine.space)!
            ).cropped(to: CGRect(x: 0, y: 0, width: 192, height: 256))
            func pixel(_ input: CIImage?) -> [UInt8] {
                guard let image = input else { preconditionFailure("Missing kernel output") }
                var bytes = [UInt8](repeating: 0, count: 4)
                Engine.context.render(
                    image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: 96, y: 128, width: 1, height: 1),
                    format: .RGBA8, colorSpace: Engine.space)
                return bytes
            }
            precondition(Engine.kernel != nil && Engine.guides != nil)
            let reference = pixel(source)
            let identity = pixel(Engine.render(source, original))
            precondition(zip(reference, identity).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
            precondition(Engine.uniforms(neutral).count == 15 && Engine.grain != nil)
            func gray(_ level: CGFloat, _ key: Parameter, _ amount: Double) -> Int {
                let input = CIImage(
                    color: CIColor(red: level, green: level, blue: level, colorSpace: Engine.space)!
                )
                .cropped(to: source.extent)
                var test = original
                test.profile[key] = amount
                return Int(pixel(Engine.render(input, test))[0])
            }
            // Halving a display code of 0.5 yields 0.25 in sRGB, unlike a linear-light pass.
            let half = gray(0.5, .exposure, -1)
            precondition(abs(half - 64) <= 1)
            precondition(gray(0.1, .black, 0.5) < gray(0.1, .black, 0))
            precondition(gray(0.9, .black, 1) == gray(0.9, .black, 0))
            precondition(gray(0.1, .white, 1) == gray(0.1, .white, 0))
            precondition(gray(0.9, .white, 0.5) < gray(0.9, .white, 0))
            precondition(gray(0, .fade, 1) > 0 && gray(0.85, .fade, 1) == gray(0.85, .fade, 0))
            precondition(gray(0.25, .masterLow, 1) > gray(0.25, .masterLow, 0))
            precondition(gray(0.75, .masterLow, 1) == gray(0.75, .masterLow, 0))
            precondition(gray(0.75, .redHigh, 1) > gray(0.75, .redHigh, 0))
            var test = original
            test.turns = -1
            test.crop = 0
            precondition(Engine.render(source, test)?.extent.size == CGSize(width: 256, height: 192))
            test = original
            test.profile[.grain] = 1
            test.profile[.grainSize] = 0.6
            test.profile[.grainColour] = 1
            test.profile[.grainSeed] = 0.25
            let texture = pixel(Engine.render(source, test))
            precondition(texture == pixel(Engine.render(source, test)))
            test.profile[.grainSeed] = 0.75
            precondition(texture != pixel(Engine.render(source, test)))
            test.mono = true
            test.profile[.redGain] = 0.7
            for strength in [-1.0, 0.5, 1.5] {
                test.strength = strength
                let mono = pixel(Engine.render(source, test))
                precondition(mono[0] == mono[1] && mono[1] == mono[2])
            }
            precondition(
                Composition.sensorPoint(x: 0.25, y: 0.2, front: true, angle: 0) == CGPoint(x: 0.75, y: 0.2))
            precondition(
                Composition.sensorPoint(x: 0.25, y: 0.2, front: true, angle: 270) == CGPoint(x: 0.8, y: 0.75))
            print("GRAIN_TONE_PASS halfGray=\(half) deterministic=1 mono=1")
            var grade = original
            grade.profile[.greenRed] = 0.25
            grade.profile[.red] = -0.4
            grade.profile[.midY] = 0.18
            grade.profile[.redL] = 0.1
            grade.strength = 0.83
            let preview = pixel(Engine.render(source, grade, parameters: Engine.uniforms(grade.profile)))
            precondition(preview != reference)
            let encoded = try JSONEncoder().encode(grade)
            let restored = try JSONDecoder().decode(ColourGradeConfiguration.self, from: encoded)
            precondition(restored == grade && pixel(Engine.render(source, restored)) == preview)
            grade.strength = 0
            precondition(pixel(Engine.render(source, grade)) == reference)
            for profile in FilterProfile.builtins {
                precondition(Parameter.allCases.allSatisfy { $0.range.contains(profile[$0]) })
                let output = Engine.render(source, ColourGradeConfiguration(profile: profile))
                precondition(pixel(output)[3] == 255)
            }
            guard
                let bytes = Engine.context.jpegRepresentation(
                    of: source, colorSpace: Engine.space, options: [:])
            else { throw LibraryFailure.export }
            let library = PhotoLibrary.shared
            let shot = try await library.capture(bytes, recipe: restored)
            try await library.develop(shot)
            let decoded = CIImage(contentsOf: shot.developed)!
            precondition(zip(preview, pixel(decoded)).allSatisfy { abs(Int($0) - Int($1)) <= 6 })
            let revised = try await library.commit(shot, recipe: original)
            let untouched = try Data(contentsOf: revised.original)
            precondition(untouched == bytes)
            do {
                _ = try await library.commit(shot, recipe: grade)
                preconditionFailure("Stale revision accepted")
            } catch LibraryFailure.conflict {}
            try await library.delete(revised)
            print(
                "GRAIN_CHECKS_PASS profiles=\(FilterProfile.builtins.count) preview=\(preview) identity=\(identity)"
            )
        }
    }
#endif
