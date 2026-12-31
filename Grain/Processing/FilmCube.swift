
import CoreImage
import Foundation
import simd

/// Family-level creative colour transforms.
///
/// Each cube provides a subtle base colour character.
/// Individual FilterProfiles provide the additional film-stock
/// and photographic characteristics.
///
/// Cube ordering: blue outermost, green middle, red innermost.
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

    private struct Look {
        let shadowSplit: Float
        let highlightSplit: Float
        let foliageSaturation: Float
    }

    private var look: Look {
        switch self {
        case .ricoh:
            Look(shadowSplit: -0.042, highlightSplit: 0.046, foliageSaturation: -0.18)

        case .pentax:
            Look(shadowSplit: 0.018, highlightSplit: 0.060, foliageSaturation: 0.14)

        case .leica:
            Look(shadowSplit: -0.012, highlightSplit: 0.031, foliageSaturation: -0.08)

        case .nikon:
            Look(shadowSplit: -0.021, highlightSplit: 0.008, foliageSaturation: 0.06)

        case .fujifilm:
            Look(shadowSplit: -0.048, highlightSplit: 0.030, foliageSaturation: -0.12)

        case .kodak:
            Look(shadowSplit: -0.013, highlightSplit: 0.075, foliageSaturation: -0.06)

        case .canon:
            Look(shadowSplit: 0.003, highlightSplit: 0.043, foliageSaturation: -0.03)

        case .sony:
            Look(shadowSplit: -0.029, highlightSplit: 0.005, foliageSaturation: 0.02)

        case .creative:
            Look(shadowSplit: -0.070, highlightSplit: 0.068, foliageSaturation: -0.11)
        }
    }

    private static let dimension = 17

    /// Generated once and reused by every camera preview and export.
    private static let tables: [FilmCube: Data] = {
        Dictionary(
            uniqueKeysWithValues: allCases.map {
                ($0, $0.makeCubeData())
            }
        )
    }()

    private func smoothstep(
        _ edge0: Float,
        _ edge1: Float,
        _ value: Float
    ) -> Float {
        let t = min(1, max(0, (value - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    private func makeCubeData() -> Data {

        let look = look

        let axis = (0..<Self.dimension).map {
            Float($0) / Float(Self.dimension - 1)
        }

        var table = [Float]()
        table.reserveCapacity(
            Self.dimension * Self.dimension * Self.dimension * 4
        )

        for blue in axis {
            for green in axis {
                for red in axis {

                    // Perceptual luminance approximation.
                    let luminance =
                        red * 0.2126 +
                        green * 0.7152 +
                        blue * 0.0722

                    // Independent shadow and highlight weighting.
                    let shadowWeight =
                        1 - smoothstep(0.08, 0.72, luminance)

                    let highlightWeight =
                        smoothstep(0.28, 0.92, luminance)

                    let split =
                        look.shadowSplit * shadowWeight +
                        look.highlightSplit * highlightWeight

                    // Red/cyan tonal separation.
                    var r = red * (1 + split)
                    var g = green
                    var b = blue * (1 - split)

                    // Detect green-dominant pixels.
                    let greenDominance =
                        green - max(red, blue)

                    let foliageMask =
                        smoothstep(0.015, 0.18, greenDominance) *
                        smoothstep(0.08, 0.35, green)

                    // Adjust green-region saturation around luminance
                    // instead of independently pushing the green channel.
                    let foliageMultiplier =
                        1 + look.foliageSaturation * foliageMask

                    r = luminance + (r - luminance) * foliageMultiplier
                    g = luminance + (g - luminance) * foliageMultiplier
                    b = luminance + (b - luminance) * foliageMultiplier

                    // Clamp output to the cube's valid range.
                    table.append(min(1, max(0, r)))
                    table.append(min(1, max(0, g)))
                    table.append(min(1, max(0, b)))
                    table.append(1)
                }
            }
        }

        return table.withUnsafeBytes {
            Data($0)
        }
    }

    func apply(
        to image: CIImage,
        strength: Double
    ) -> CIImage {

        let amount = min(1, max(0, strength))

        guard amount > 0,
              let data = Self.tables[self]
        else {
            return image
        }

        let transformed = image.applyingFilter(
            "CIColorCube",
            parameters: [
                "inputCubeDimension": Self.dimension,
                "inputCubeData": data
            ]
        )

        guard amount < 1 else {
            return transformed
        }

        return image.applyingFilter(
            "CIDissolveTransition",
            parameters: [
                "inputTargetImage": transformed,
                "inputTime": amount
            ]
        )
    }
}
