#if DEBUG
    import CoreImage
    import Foundation

    /// Hardware-only diagnostic. The comparison uses a small colour grid and
    /// discards both inputs. No Photos access, writes or scene pixels in logs.
    enum CameraCheck {
        static let enabled = ProcessInfo.processInfo.arguments.contains("--camera-check")
        static func sample(_ image: CIImage) -> [UInt8] {
            let extent = image.extent
            let centered = image.transformed(by: .init(translationX: -extent.minX, y: -extent.minY))
            // Low-pass before reduction so a one-pixel registration error cannot alias a detailed scene.
            let grid = centered.clampedToExtent().applyingFilter(
                "CILanczosScaleTransform",
                parameters: [
                    "inputScale": 32 / extent.height, "inputAspectRatio": 0.75 * extent.height / extent.width,
                ])
            var bytes = [UInt8](repeating: 0, count: 24 * 32 * 4)
            Engine.context.render(
                grid, toBitmap: &bytes, rowBytes: 96, bounds: CGRect(x: 0, y: 0, width: 24, height: 32),
                format: .RGBA8, colorSpace: Engine.space)
            return bytes
        }
        static func compare(_ request: CaptureRequest, preview: [UInt8], ungraded: [UInt8]) async {
            guard let bytes = request.original,
                let image = CIImage(data: bytes, options: [.applyOrientationProperty: true]), !preview.isEmpty
            else {
                print("GRAIN_CAMERA_FAILED missing sample")
                return
            }
            guard let output = Engine.render(image, request.recipe) else {
                print("GRAIN_CAMERA_FAILED render")
                return
            }
            let still = sample(output)
            let base = sample(image.cropped(to: request.recipe.bounds(image.extent.size)))
            let flipped = sample(output.oriented(.down))
            let mirrored = sample(output.oriented(.upMirrored))
            func error(_ lhs: [UInt8], _ rhs: [UInt8]) -> Double {
                guard lhs.count == rhs.count else { return .infinity }
                var sum = 0
                for i in lhs.indices where i % 4 != 3 {
                    sum += abs(Int(lhs[i]) - Int(rhs[i]))
                }
                return Double(sum) / Double(24 * 32 * 3)
            }
            print(
                "GRAIN_CAMERA_RESULT size=\(image.extent.size) graded=\(error(still,preview)) source=\(error(base,ungraded)) rotated180=\(error(flipped,preview)) mirrored=\(error(mirrored,preview))"
            )
        }
    }
#endif
