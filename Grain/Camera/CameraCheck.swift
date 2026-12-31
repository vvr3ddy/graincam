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
            let grid = centered.transformed(by: .init(scaleX: 24 / extent.width, y: 32 / extent.height))
            var bytes = [UInt8](repeating: 0, count: 24 * 32 * 4)
            Engine.context.render(
                grid, toBitmap: &bytes, rowBytes: 96, bounds: CGRect(x: 0, y: 0, width: 24, height: 32),
                format: .RGBA8, colorSpace: Engine.space)
            return bytes
        }
        static func compare(_ request: CaptureRequest, preview: [UInt8]) async {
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
            var difference = 0
            for i in still.indices where i % 4 != 3 {
                difference += abs(Int(still[i]) - Int(preview[i]))
            }
            print(
                "GRAIN_CAMERA_RESULT size=\(image.extent.size) meanAbsoluteRGBError=\(Double(difference)/Double(24*32*3))"
            )
        }
    }
#endif
