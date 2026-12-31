import SwiftUI

struct Histogram: View {
    let bins: [Int]
    var body: some View {
        Canvas { context, size in

            let maximum = Double(max(1, bins.max() ?? 1))
            let width = size.width / 64
            for (index, count) in bins.enumerated() {
                let height = size.height * sqrt(Double(count) / maximum)
                let bar = CGRect(
                    x: CGFloat(index) * width, y: size.height - height, width: width,
                    height: height)
                context.fill(Path(bar), with: .color(.white))
            }
        }.accessibilityLabel("Luminance histogram")
    }
}
