import SwiftUI

private enum SectionName: String, CaseIterable {
    case looks = "Looks"
    case rgb = "RGB"
    case curves = "Curves"
    case wheels = "Colour Wheels"
    case hsl = "HSL"
    case tone = "Tone"
    case film = "Film"
    var rows: [[Parameter]] {
        switch self {
        case .rgb:
            [
                [.redGain, .redGreen, .redBlue], [.greenGain, .greenRed, .greenBlue],
                [.blueGain, .blueRed, .blueGreen],
            ]
        case .curves: [[.master], [.red], [.green], [.blue]]
        case .wheels: [[.shadowX, .shadowY], [.midX, .midY], [.highX, .highY]]
        case .hsl:
            [
                [.redH, .redS, .redL], [.yellowH, .yellowS, .yellowL], [.greenH, .greenS, .greenL],
                [.cyanH, .cyanS, .cyanL], [.blueH, .blueS, .blueL], [.magentaH, .magentaS, .magentaL],
            ]
        case .tone:
            [
                [.temperature, .tint, .exposure], [.contrast, .highlights, .shadows],
                [.saturation, .gamma, .hue], [.black, .white, .rolloff],
            ]
        case .film: [[.grain, .vignette, .fade], [.lut, .sharpness, .bloom]]
        case .looks: []
        }
    }
    var channels: [String] {
        switch self {
        case .rgb: ["Red", "Green", "Blue"]
        case .curves: ["RGB", "Red", "Green", "Blue"]
        case .wheels: ["Shadows", "Midtones", "Highlights"]
        case .hsl: ["R", "Y", "G", "C", "B", "M"]
        case .tone: ["Balance", "Light", "Colour", "Range"]
        case .film: ["Texture", "Detail"]
        case .looks: []
        }
    }
}
struct GradePanel: View {
    @Bindable var studio: Studio
    @State private var section = SectionName.looks
    @State private var channel = 0
    @State private var naming = false
    @State private var name = ""
    private func binding(_ key: Parameter) -> Binding<Double> {
        Binding(get: { studio.recipe.profile[key] }, set: { studio.recipe.profile[key] = $0 })
    }
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(SectionName.allCases, id: \.self) { tab in
                            Button(tab.rawValue) {
                                channel = 0
                                section = tab
                            }
                            .foregroundStyle(section == tab ? Color.signal : .white)
                        }
                    }.frame(height: 34)
                }.scrollIndicators(.hidden)
                Button {
                    name = studio.recipe.profile.name
                    naming = true
                } label: { Image(systemName:"bookmark").frame(width:42,height:34) }.accessibilityLabel("Save recipe")
            }.padding(.horizontal, 12)
            if section == .looks {
                ProfileStrip(store: studio.profiles, source: nil, recipe: $studio.recipe)
            } else {
                Picker("Channel", selection: $channel) {
                    ForEach(section.channels.indices, id: \.self) { i in Text(section.channels[i]).tag(i) }
                }.pickerStyle(.segmented)
                if section.rows.indices.contains(channel) {
                    let keys = section.rows[channel]
                    Group {
                        switch section {
                        case .curves: CurvePad(value: binding(keys[0]))
                        case .wheels: WheelPad(x: binding(keys[0]), y: binding(keys[1]))
                        default:
                            VStack(spacing: 2) {
                                ForEach(keys.indices, id: \.self) { index in
                                    let key = keys[index]
                                    let title =
                                        section == .hsl
                                        ? ["Hue", "Saturation", "Lightness"][index]
                                        : (key == .lut ? "LUT" : key.rawValue.capitalized)
                                    dial(title, binding(key), key.range)
                                }
                            }
                        }
                    }.frame(height: 120)
                }
                HStack {
                    dial("Intensity", $studio.recipe.strength, 0...1)
                    Button("Reset") {
                        for key in section.rows.flatMap({ $0 }) { studio.recipe.profile[key] = 0 }
                    }
                }
            }
        }.font(.caption).padding(.horizontal, 8).background(Color.charcoal)
            .alert("Save recipe", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    var copy = studio.recipe.profile
                    copy.family = "Draft"
                    copy.name = name
                    copy.intensity = studio.recipe.strength
                    studio.recipe.profile = studio.profiles.save(copy)
                    studio.profiles.select(studio.recipe.profile)
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
    }
}
private struct CurvePad: View {
    @Binding var value: Double
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Path { path in
                    for index in 1...3 {
                        let t = CGFloat(index) / 4
                        path.move(to: CGPoint(x: t * width, y: 0))
                        path.addLine(to: CGPoint(x: t * width, y: height))
                        path.move(to: CGPoint(x: 0, y: t * height))
                        path.addLine(to: CGPoint(x: width, y: t * height))
                    }
                }.stroke(.white.opacity(0.15))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height))
                    path.addQuadCurve(
                        to: CGPoint(x: width, y: 0),
                        control: CGPoint(x: width / 2, y: height * (0.5 - value / 2)))
                }.stroke(Color.signal, lineWidth: 2)
                Circle().fill(.white).frame(width: 14).position(x: width / 2, y: height * (0.5 - value / 4))
            }.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { event in
                    value = min(1, max(-1, 4 * (0.5 - event.location.y / height)))
                })
        }.padding(8).accessibilityElement().accessibilityLabel("Curve midpoint")
            .accessibilityValue(String(format: "%.2f", value))
            .accessibilityAdjustableAction {
                value = max(-1, min(1, value + ($0 == .increment ? 0.05 : -0.05)))
            }
    }
}
private struct WheelPad: View {
    @Binding var x: Double
    @Binding var y: Double
    var body: some View {
        HStack {
            ZStack {
                Circle().fill(
                    AngularGradient(
                        colors: [.red, Color(uiColor: .magenta), .blue, .cyan, .green, .yellow, .red],
                        center: .center))
                Circle().fill(
                    RadialGradient(colors: [.gray, .clear], center: .center, startRadius: 0, endRadius: 55))
                Circle().stroke(.white, lineWidth: 2).frame(width: 12).offset(x: x * 55, y: -y * 55)
            }.frame(width: 110, height: 110).contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        let dx = event.location.x - 55
                        let dy = 55 - event.location.y
                        let length = max(55, hypot(dx, dy))
                        x = dx / length
                        y = dy / length
                    })
            VStack {
                dial("X", $x, -1...1)
                dial("Y", $y, -1...1)
            }
        }
    }
}
