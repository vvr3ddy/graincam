#if DEBUG
    import CoreImage
    import Foundation

    /// Runs only when explicitly requested by the simulator test harness.
    enum RenderChecks {
        @MainActor static func run() async throws {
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
        let first = await swatches.render(nil, profile:custom)
        let again = await swatches.render(nil, profile:custom)
        precondition(first != nil && first === again)
        custom[.exposure] = 1
        let edited = await swatches.render(nil, profile:custom)
        precondition(edited != nil && first !== edited)
        let neutral = FilterProfile(id:"identity",family:"Checks",name:"Identity",values:[:])
            var limits = Limits()
            limits.cropLimit = 2.8
            precondition(limits.usesCrop && limits.presets == [1,2])
            limits.zoom = 1...8
            limits.stops = [2,5,10]
            precondition(!limits.usesCrop && limits.presets == [1,2,5])
            let original = ColourGradeConfiguration(profile: neutral)
            var cropped = original
            cropped.crop = 2
            precondition(cropped.bounds(CGSize(width:4000,height:3000)) == CGRect(x:1000,y:750,width:2000,height:1500))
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
