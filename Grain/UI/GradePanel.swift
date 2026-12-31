import SwiftUI

extension Parameter {
    var title: String {
        switch self {
        case .lut: "LUT"
        case .grainSize: "Size"
        case .grainColour: "Chroma"
        case .grainSeed: "Seed"
        case .rolloff: "Roll-off"
        case .temperature: "Warmth"
        default: rawValue.capitalized
        }
    }
}
private enum SectionName: String, CaseIterable {
    case looks = "Looks"
    case tone = "Light"
    case colour = "Colour"
    case rgb = "RGB"
    case hsl = "Colour mixer"
    case wheels = "Colour wheels"
    case curves = "Curves"
    case film = "Finishing"
    var rows: [[Parameter]] {
        switch self {
        case .rgb:
            [
                [.redGain, .redGreen, .redBlue], [.greenGain, .greenRed, .greenBlue],
                [.blueGain, .blueRed, .blueGreen],
            ]
        case .curves:
            [
                [.masterLow, .master, .masterHigh], [.redLow, .red, .redHigh],
                [.greenLow, .green, .greenHigh], [.blueLow, .blue, .blueHigh],
            ]
        case .wheels: [[.shadowX, .shadowY], [.midX, .midY], [.highX, .highY]]
        case .hsl:
            [
                [.redH, .redS, .redL], [.yellowH, .yellowS, .yellowL], [.greenH, .greenS, .greenL],
                [.cyanH, .cyanS, .cyanL], [.blueH, .blueS, .blueL], [.magentaH, .magentaS, .magentaL],
            ]
        case .tone:
            [[.exposure, .contrast, .gamma], [.shadows, .highlights, .rolloff], [.black, .white, .fade]]
        case .colour: [[.temperature, .tint], [.saturation, .hue]]
        case .film:
            [[.grain, .grainSize, .grainColour], [.grainSeed, .vignette], [.lut, .sharpness, .bloom]]
        case .looks: []
        }
    }
    var channels: [String] {
        switch self {
        case .rgb: ["Red", "Green", "Blue"]
        case .curves: ["RGB", "Red", "Green", "Blue"]
        case .wheels: ["Shadows", "Midtones", "Highlights"]
        case .hsl: ["R", "Y", "G", "C", "B", "M"]
        case .tone: ["Light", "Recovery", "Range"]
        case .colour: ["Balance", "Colour"]
        case .film: ["Grain", "Texture", "Detail"]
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
        VStack(spacing: 8) {
            if section == .looks {
                ProfileStrip(
                    store: studio.profiles,
                    source: nil,
                    recipe: $studio.recipe,
                    onAdjust: {
                        channel = 0
                        section = .tone
                    },
                    onSaveRecipe: {
                        name = studio.recipe.profile.name
                        naming = true
                    })
            } else {
                // Adjust mode header: back to Looks + grading tabs + Reset/Save
                HStack(spacing: 8) {
                    Button {
                        section = .looks
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                            Text("Looks")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(.white.opacity(0.12), in: Capsule())
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(SectionName.allCases.filter { $0 != .looks }, id: \.self) { tab in
                                let selected = section == tab
                                Button {
                                    channel = 0
                                    section = tab
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.caption.weight(selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? .black : .white.opacity(0.72))
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(
                                            selected ? Color.white : .white.opacity(0.07), in: Capsule())
                                }
                            }
                        }
                    }
                    Button("Reset") {
                        var profile = studio.recipe.profile
                        for key in section.rows.flatMap({ $0 }) { profile[key] = 0 }
                        studio.recipe.profile = profile
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
                    Button {
                        name = studio.recipe.profile.name
                        naming = true
                    } label: {
                        Image(systemName: "bookmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("Save recipe")
                }
                .padding(.horizontal, 14)

                VStack(spacing: 8) {
                    if section == .hsl {
                        HStack(spacing: 10) {
                            ForEach(0..<6, id: \.self) { i in
                                let colors: [Color] = [
                                    .red, .yellow, .green, .cyan, .blue, Color(uiColor: .magenta),
                                ]
                                Button {
                                    channel = i
                                } label: {
                                    Circle().fill(colors[i]).padding(4)
                                        .overlay(
                                            Circle().stroke(channel == i ? Color.white : .clear, lineWidth: 2)
                                        ).frame(width: 28, height: 28)
                                }
                                .accessibilityLabel(
                                    ["Red", "Yellow", "Green", "Cyan", "Blue", "Magenta"][i]
                                )
                                .accessibilityAddTraits(channel == i ? .isSelected : [])
                            }
                        }
                    } else {
                        Picker("Channel", selection: $channel) {
                            ForEach(section.channels.indices, id: \.self) { i in
                                Text(section.channels[i]).tag(i)
                            }
                        }.pickerStyle(.segmented)
                    }
                    if section.rows.indices.contains(channel) {
                        let keys = section.rows[channel]
                        Group {
                            switch section {
                            case .curves:
                                CurvePad(low: binding(keys[0]), mid: binding(keys[1]), high: binding(keys[2]))
                            case .wheels: WheelPad(x: binding(keys[0]), y: binding(keys[1]))
                            default:
                                VStack(spacing: 4) {
                                    ForEach(keys.indices, id: \.self) { index in
                                        let key = keys[index]
                                        let title =
                                            section == .hsl
                                            ? ["Hue", "Saturation", "Lightness"][index]
                                            : key.title
                                        dial(title, binding(key), key.range)
                                    }
                                }
                            }
                        }.frame(minHeight: 104)
                    }
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)
                    dial(
                        "Intensity", $studio.recipe.strength, 0...1,
                        display: studio.recipe.strength.formatted(.percent.precision(.fractionLength(0))))
                }
                .padding(.horizontal, 14)
            }
        }
        .font(.caption)
        .tint(Color.signal)
        .padding(.top, 2)
        .padding(.bottom, 10)
        .animation(.snappy(duration: 0.22), value: section)
        .cameraFeedback(trigger: section)
        .cameraFeedback(trigger: channel)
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
    @Binding var low: Double
    @Binding var mid: Double
    @Binding var high: Double
    @State private var selected: Int?
    private func value(_ x: Double) -> Double {
        let segment = x < 0.5 ? 0.0 : 1.0
        let local = 2 * x - segment
        let base = x + 0.5 * (segment == 0 ? low : high) * local * (1 - local)
        return base + mid * base * (1 - base)
    }
    private func move(_ point: Int, to y: Double) {
        if point == 2 {
            mid = min(1, max(-1, 4 * (y - 0.5)))
            return
        }
        // Invert the master bend before setting either local midpoint.
        let root = sqrt(max(0, (1 + mid) * (1 + mid) - 4 * mid * y))
        let base = 2 * y / max(0.000001, 1 + mid + root)
        let amount = min(1, max(-1, (base - Double(point) / 4) * 8))
        if point == 1 { low = amount } else { high = amount }
    }
    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            ZStack {
                Path { path in
                    for index in 1...3 {
                        let x = CGFloat(index) / 4
                        path.move(to: .init(x: w * x, y: 0))
                        path.addLine(to: .init(x: w * x, y: h))
                        path.move(to: .init(x: 0, y: h * x))
                        path.addLine(to: .init(x: w, y: h * x))
                    }
                }.stroke(.white.opacity(0.15))
                Path { path in
                    path.move(to: .init(x: 0, y: h))
                    for index in 1...80 {
                        let x = Double(index) / 80
                        path.addLine(to: .init(x: w * x, y: h * (1 - value(x))))
                    }
                }.stroke(Color.signal, lineWidth: 2)
                ForEach(1...3, id: \.self) { index in
                    let x = Double(index) / 4
                    Circle().fill(.white).frame(width: 13).position(x: w * x, y: h * (1 - value(x)))
                        .accessibilityLabel(["Shadows", "Midpoint", "Highlights"][index - 1])
                        .accessibilityAdjustableAction { direction in
                            move(
                                index, to: min(1, max(0, value(x) + (direction == .increment ? 0.02 : -0.02)))
                            )
                        }
                }
            }.contentShape(Rectangle()).highPriorityGesture(
                DragGesture(minimumDistance: 0).onChanged { event in
                    let index = selected ?? min(3, max(1, Int((4 * event.location.x / w).rounded())))
                    selected = index
                    move(index, to: min(1, max(0, 1 - event.location.y / h)))
                }.onEnded { _ in selected = nil })
        }.padding(8)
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
