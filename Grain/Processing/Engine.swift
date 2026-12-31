import CoreImage
import Foundation
import Metal

enum Parameter: String, CaseIterable, Codable {
    case lut, grainSize, grainColour, grainSeed
    case exposure, contrast, saturation, temperature, tint, highlights, shadows, black, white, gamma, red,
        green, blue, hue, grain, vignette, fade, sharpness, bloom, rolloff
    case redGain, greenGain, blueGain, redGreen, redBlue, greenRed, greenBlue, blueRed, blueGreen
    case masterLow, masterHigh, redLow, redHigh, greenLow, greenHigh, blueLow, blueHigh
    case master, shadowX, shadowY, midX, midY, highX, highY
    case redH, redS, redL, yellowH, yellowS, yellowL, greenH, greenS, greenL
    case cyanH, cyanS, cyanL, blueH, blueS, blueL, magentaH, magentaS, magentaL
    var range: ClosedRange<Double> {
        switch self {
        case .exposure: -3...3
        case .lut, .grainSize, .grainColour, .grainSeed, .grain, .vignette, .fade, .sharpness, .bloom,
            .rolloff:
            0...1
        default: -1...1
        }
    }
}
struct FilterProfile: Codable, Identifiable, Hashable {
    var id: String
    var family: String
    var name: String
    var values: [String: Double]
    var intensity: Double?
    var cube: FilmCube?
    subscript(_ key: Parameter) -> Double {
        get { values[key.rawValue] ?? 0 }
        set { values[key.rawValue] = newValue }
    }
}
struct ColourGradeConfiguration: Codable, Hashable {
    var profile: FilterProfile
    var strength = 1.0
    var aspect = 0.0
    var turns = 0
    var crop = 1.0
    var mono = false
    var night = false
    var portrait = false
    func bounds(_ size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return .zero }
        let ratio = aspect.isFinite && aspect > 0 ? aspect : size.width / size.height
        let crop = self.crop.isFinite ? min(4, max(1, self.crop)) : 1
        let width = min(size.width, size.height * ratio) / crop
        let height = width / ratio
        return CGRect(
            x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}
enum Engine {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let device = MTLCreateSystemDefaultDevice()
    static let context: CIContext = {
        let options: [CIContextOption: Any] = [
            .cacheIntermediates: false, .workingColorSpace: space, .outputColorSpace: space,
        ]
        if let device { return CIContext(mtlDevice: device, options: options) }
        return CIContext(options: options)
    }()
    static let kernel = load("grade")
    static let grain = load("filmGrain")
    static let guides = load("guides")
    private static func load(_ function: String) -> CIColorKernel? {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? CIColorKernel(functionName: function, fromMetalLibraryData: data)
    }

    /// Uniform layout matches Grade.metal. The same arguments drive live and still rendering.
    static func uniforms(_ p: FilterProfile) -> [CIVector] {
        func vector(_ x: Double, _ y: Double, _ z: Double, _ w: Double = 0) -> CIVector {
            CIVector(x: x, y: y, z: z, w: w)
        }
        return [
            vector(1 + p[.redGain], p[.redGreen], p[.redBlue], p[.redLow]),
            vector(p[.greenRed], 1 + p[.greenGain], p[.greenBlue], p[.greenLow]),
            vector(p[.blueRed], p[.blueGreen], 1 + p[.blueGain], p[.blueLow]),
            vector(p[.exposure], p[.contrast], p[.saturation], p[.gamma]),
            vector(p[.temperature] * 0.64, p[.tint] * 0.42, p[.hue] * 0.1, p[.rolloff]),
            vector(
                p[.shadows], p[.highlights], p[.black] * 0.12,
                1 + p[.white] * 0.15),
            vector(p[.red], p[.green], p[.blue], p[.master]),
            vector(p[.shadowX], p[.shadowY], p[.midX], p[.midY]),
            vector(p[.highX], p[.highY], p[.fade], p[.masterLow]),
            vector(p[.redH], p[.redS], p[.redL], p[.redHigh]),
            vector(p[.yellowH], p[.yellowS], p[.yellowL]),
            vector(p[.greenH], p[.greenS], p[.greenL], p[.greenHigh]),
            vector(p[.cyanH], p[.cyanS], p[.cyanL]),
            vector(p[.blueH], p[.blueS], p[.blueL], p[.blueHigh]),
            vector(p[.magentaH], p[.magentaS], p[.magentaL], p[.masterHigh]),
        ]
    }
    static func render(_ source: CIImage, _ recipe: ColourGradeConfiguration, parameters: [CIVector]? = nil)
        -> CIImage?
    {
        let turns = ((recipe.turns % 4) + 4) % 4
        var image = source.oriented([.up, .right, .down, .left][turns])
        let rect = recipe.bounds(image.extent.size).offsetBy(dx: image.extent.minX, dy: image.extent.minY)
        guard !rect.isEmpty, !rect.isInfinite else { return nil }
        image = image.cropped(to: rect)
        if recipe.night {
            image = image.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.04])
        }
        func finish(_ result: CIImage) -> CIImage {
            guard recipe.mono else { return result }
            let y = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
            return result.applyingFilter(
                "CIColorMatrix", parameters: ["inputRVector": y, "inputGVector": y, "inputBVector": y])
        }
        let a = recipe.strength.isFinite ? min(1, max(0, recipe.strength)) : 0
        guard a > 0 else { return finish(image) }
        let p = recipe.profile
        let scale = max(rect.width, rect.height) / 1600
        let input = p.cube?.apply(to: image, strength: min(1, max(0, p[.lut]))) ?? image
        var arguments: [Any] = [input]
        arguments.append(contentsOf: parameters ?? uniforms(p))
        guard var out = kernel?.apply(extent: image.extent, arguments: arguments) else {
            return nil
        }
        if p[.sharpness] > 0 {
            out = out.applyingFilter(
                "CISharpenLuminance",
                parameters: ["inputSharpness": p[.sharpness], "inputRadius": max(0.5, scale)])
        }
        if p[.bloom] > 0 {
            out = out.clampedToExtent().applyingFilter(
                "CIBloom", parameters: ["inputRadius": scale * 12, "inputIntensity": p[.bloom]]
            ).cropped(to: rect)
        }
        if p[.vignette] > 0 {
            out = out.applyingFilter(
                "CIVignette", parameters: ["inputIntensity": p[.vignette] * 2, "inputRadius": 1.2])
        }
        if p[.grain] > 0 {
            let size = max(0.001, scale * (1 + 3 * p[.grainSize]))
            let geometry = CIVector(x: rect.minX, y: rect.minY, z: size, w: (65535 * p[.grainSeed]).rounded())
            let response = CIVector(x: p[.grain], y: p[.grainColour])
            guard let textured = grain?.apply(extent: rect, arguments: [out, geometry, response]) else {
                return nil
            }
            out = textured
        }
        if a < 1 {
            out = image.applyingFilter(
                "CIDissolveTransition", parameters: ["inputTargetImage": out, "inputTime": a])
        }
        return finish(out.cropped(to: rect))
    }
}
