import Foundation
import CoreImage

enum Parameter: String, CaseIterable, Codable {
    case exposure, contrast, saturation, temperature, tint, highlights, shadows, black, white, gamma, red, green, blue, hue, grain, vignette, fade, sharpness, bloom, rolloff
    var range: ClosedRange<Double> {
        switch self {
        case .exposure: -3...3
        case .grain,.vignette,.fade,.sharpness,.bloom,.rolloff: 0...1
        default: -1...1
        }
    }
}
struct FilterProfile: Codable, Identifiable, Hashable {
    var id: String
    var family: String
    var name: String
    var values: [String:Double]
    subscript(_ key: Parameter) -> Double {
        get { values[key.rawValue] ?? 0 }
        set { values[key.rawValue] = newValue }
    }
}
struct Recipe: Codable, Hashable {
    var profile: FilterProfile
    var strength = 1.0
    var aspect = 0.0
    var turns = 0
    var crop = 1.0
    var mono = false
    var night = false
    func bounds(_ size: CGSize) -> CGRect {
        let ratio = aspect == 0 ? size.width / size.height : aspect
        let width = min(size.width,size.height * ratio) / crop
        let height = width / ratio
        return CGRect(x: (size.width-width)/2, y: (size.height-height)/2, width: width, height: height)
    }
}
enum Engine {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: space, .outputColorSpace: space])
    static let dimension = 33
    static func table(_ p: FilterProfile) -> Data {
        let gain = pow(2,p[.exposure])
        let contrast = 1 + p[.contrast] * 0.8
        let sat = 1 + p[.saturation]
        let temp = p[.temperature]*0.16, tint = p[.tint]*0.12
        let lo = p[.black]*0.12 + p[.fade]*0.15
        let hi = 1 + p[.white]*0.15 - p[.fade]*0.07
        let shadows = p[.shadows]*0.45, highlights = p[.highlights]*0.45
        let power = exp2(-p[.gamma])
        let roll = p[.rolloff]
        let angle = p[.hue]*0.55
        let c = cos(angle), s = sin(angle)
        let red = p[.red], green = p[.green], blue = p[.blue]
        func curve(_ x: Double, _ bend: Double) -> Float {
            var y = pow(max(0,(x * gain - 0.42)*contrast + 0.42),power)
            let t = min(1,y)
            y += 4*t*(1-t)*(bend*0.12 + shadows*(1-t)*(1-t) + highlights*t*t)
            if y > 0.72 { y = 0.72 + (y-0.72)/(1+roll*4*(y-0.72)) }
            return Float(min(1,max(0,lo+(hi-lo)*y)))
        }
        let axis = (0..<dimension).map { Double($0)/Double(dimension-1) }
        var cube = [Float]()
        cube.reserveCapacity(dimension*dimension*dimension*4)
        for b in axis { for g in axis { for r in axis {
            let y = 0.2126*r + 0.7152*g + 0.0722*b
            let u = ((r-y)*c - (b-y)*s)*sat
            let v = ((b-y)*c + (r-y)*s)*sat
            let mid = y - (0.2126*u + 0.0722*v)/0.7152
            cube.append(curve(y+u,red+temp*7+tint*3))
            cube.append(curve(mid,green-tint*6))
            cube.append(curve(y+v,blue-temp*7+tint*3))
            cube.append(1)
        }}}
        return cube.withUnsafeBytes { Data($0) }
    }
    static func render(_ source: CIImage, _ recipe: Recipe, cube: Data? = nil) -> CIImage {
        var image = source.oriented([.up,.right,.down,.left][recipe.turns%4])
        let rect = recipe.bounds(image.extent.size).offsetBy(dx:image.extent.minX,dy:image.extent.minY)
        image = image.cropped(to: rect)
        if recipe.night { image = image.applyingFilter("CINoiseReduction", parameters:["inputNoiseLevel":0.04]) }
        if recipe.mono { image = image.applyingFilter("CIPhotoEffectMono") }
        let a = recipe.strength
        guard a > 0 else { return image }
        let p = recipe.profile
        let scale = max(rect.width,rect.height)/1600
        var out = image.applyingFilter("CIColorCube", parameters:["inputCubeDimension":dimension,"inputCubeData":cube ?? table(p)])
        if p[.sharpness] > 0 { out = out.applyingFilter("CISharpenLuminance", parameters:["inputSharpness":p[.sharpness],"inputRadius":max(0.5,scale)]) }
        if p[.bloom] > 0 { out = out.clampedToExtent().applyingFilter("CIBloom", parameters:["inputRadius":scale*12,"inputIntensity":p[.bloom]]).cropped(to:rect) }
        if p[.vignette] > 0 { out = out.applyingFilter("CIVignette", parameters:["inputIntensity":p[.vignette]*2,"inputRadius":1.2]) }
        if p[.grain] > 0, let noise = CIFilter(name:"CIRandomGenerator")?.outputImage {
            let k = p[.grain]*0.17
            let vector = CIVector(x:k,y:0,z:0,w:0)
            let grain = noise.transformed(by:.init(scaleX:scale,y:scale)).cropped(to:rect).applyingFilter("CIColorMatrix",parameters:["inputRVector":vector,"inputGVector":vector,"inputBVector":vector,"inputBiasVector":CIVector(x:-k/2,y:-k/2,z:-k/2,w:0)])
            out = grain.applyingFilter("CIAdditionCompositing", parameters:[kCIInputBackgroundImageKey:out])
        }
        if a < 1 { out = image.applyingFilter("CIDissolveTransition", parameters:["inputTargetImage":out,"inputTime":a]) }
        return out.cropped(to:rect)
    }
}
