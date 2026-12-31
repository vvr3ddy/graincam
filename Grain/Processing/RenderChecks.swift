#if DEBUG
import CoreImage
import Foundation

/// Runs only when explicitly requested by the simulator test harness.
enum RenderChecks {
    @MainActor static func run() async throws {
        let neutral = FilterProfile.builtins.first { $0.id == "Nikon/Neutral" }!
        let original = ColourGradeConfiguration(profile:neutral)
        let source = CIImage(color:CIColor(red:0.72,green:0.42,blue:0.27,colorSpace:Engine.space)!).cropped(to:CGRect(x:0,y:0,width:192,height:256))
        func pixel(_ image: CIImage) -> [UInt8] {
            var bytes = [UInt8](repeating:0,count:4)
            Engine.context.render(image,toBitmap:&bytes,rowBytes:4,bounds:CGRect(x:96,y:128,width:1,height:1),format:.RGBA8,colorSpace:Engine.space)
            return bytes
        }
        precondition(Engine.kernel != nil)
        let reference = pixel(source)
        let identity = pixel(Engine.render(source,original))
        precondition(zip(reference,identity).allSatisfy { abs(Int($0)-Int($1)) <= 1 })
        var grade = original
        grade.profile[.greenRed] = 0.25
        grade.profile[.red] = -0.4
        grade.profile[.midY] = 0.18
        grade.profile[.redL] = 0.1
        grade.strength = 0.83
        let preview = pixel(Engine.render(source,grade,parameters:Engine.uniforms(grade.profile)))
        precondition(preview != reference)
        let encoded = try JSONEncoder().encode(grade)
        let restored = try JSONDecoder().decode(ColourGradeConfiguration.self,from:encoded)
        precondition(restored == grade && pixel(Engine.render(source,restored)) == preview)
        grade.strength = 0
        precondition(pixel(Engine.render(source,grade)) == reference)
        for profile in FilterProfile.builtins {
            precondition(Parameter.allCases.allSatisfy { $0.range.contains(profile[$0]) })
            let output = Engine.render(source,ColourGradeConfiguration(profile:profile))
            precondition(pixel(output)[3] == 255)
        }
        let bytes = try Engine.context.jpegRepresentation(of:source,colorSpace:Engine.space,options:[:]).unwrap()
        let library = PhotoLibrary.shared
        let shot = try await library.capture(bytes,recipe:restored)
        try await library.develop(shot)
        let decoded = CIImage(contentsOf:shot.developed)!
        precondition(zip(preview,pixel(decoded)).allSatisfy { abs(Int($0)-Int($1)) <= 6 })
        let revised = try await library.commit(shot,recipe:original)
        let untouched = try Data(contentsOf:revised.original)
        precondition(untouched == bytes)
        do {
            _ = try await library.commit(shot,recipe:grade)
            preconditionFailure("Stale revision accepted")
        } catch LibraryFailure.conflict {}
        try await library.delete(revised)
        print("GRAIN_CHECKS_PASS profiles=\(FilterProfile.builtins.count) preview=\(preview) identity=\(identity)")
    }
}
private extension Optional {
    func unwrap() throws -> Wrapped {
        guard let value = self else { throw LibraryFailure.export }
        return value
    }
}
#endif
