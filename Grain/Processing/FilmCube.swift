import CoreImage
import Foundation

/// A small, smooth cross-channel transform for each family. The values describe
/// creative shadow split, highlight split and foliage saturation, respectively.
/// Cubes are generated once and shared between preview and export.
enum FilmCube: String, Codable, CaseIterable {
    case ricoh = "Ricoh"
    case pentax = "Pentax"
    case leica = "Leica"
    case nikon = "Nikon"
    case fujifilm = "Fujifilm"
    case kodak = "Kodak"
    case canon = "Canon"
    case sony = "Sony"
    case creative = "Creative"

    private var bias: SIMD3<Float> {
        switch self {
        case .ricoh: [-0.042, 0.046, -0.18]
        case .pentax: [0.018, 0.060, 0.14]
        case .leica: [-0.012, 0.031, -0.08]
        case .nikon: [-0.021, 0.008, 0.06]
        case .fujifilm: [-0.048, 0.030, -0.12]
        case .kodak: [-0.013, 0.075, -0.06]
        case .canon: [0.003, 0.043, -0.03]
        case .sony: [-0.029, 0.005, 0.02]
        case .creative: [-0.070, 0.068, -0.11]
        }
    }
    private static let dimension = 17
    private static let tables = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.data()) })
    private func data() -> Data {
        let axis = (0..<Self.dimension).map { Float($0) / Float(Self.dimension - 1) }
        let bias = bias
        var table = [Float]()
        table.reserveCapacity(Self.dimension * Self.dimension * Self.dimension * 4)
        for blue in axis {
            for green in axis {
                for red in axis {
                    let y = red * 0.2126 + green * 0.7152 + blue * 0.0722
                    let split = 4 * y * (1 - y) * (bias.x * (1 - y) + bias.y * y)
                    let foliage = max(0, green - max(red, blue))
                    table.append(min(1, max(0, red + split)))
                    table.append(min(1, max(0, green + foliage * bias.z)))
                    table.append(min(1, max(0, blue - split)))
                    table.append(1)
                }
            }
        }
        return table.withUnsafeBytes { Data($0) }
    }

    func apply(to image: CIImage, strength: Double) -> CIImage {
        guard strength > 0, let data = Self.tables[self] else { return image }
        let transformed = image.applyingFilter(
            "CIColorCube", parameters: ["inputCubeDimension": Self.dimension, "inputCubeData": data])
        return image.applyingFilter(
            "CIDissolveTransition", parameters: ["inputTargetImage": transformed, "inputTime": strength])
    }
}
