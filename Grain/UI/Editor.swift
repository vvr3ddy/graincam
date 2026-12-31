import CoreImage
import SwiftUI

private actor DraftRenderer {
    func render(_ source: CGImage, recipe: ColourGradeConfiguration) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        guard let image = Engine.render(CIImage(cgImage: source), recipe) else { return nil }
        return Engine.context.createCGImage(image, from: image.extent)
    }
}

struct Editor: View {
    @Environment(\.dismiss) private var dismiss
    let studio: Studio
    let shot: Shot
    @State private var draft: ColourGradeConfiguration
    @State private var renderer = DraftRenderer()
    @State private var source: CGImage?
    @State private var sample: CGImage?
    @State private var result: CGImage?
    @State private var comparing = false
    @State private var saving = false
    @State private var parameter = Parameter.exposure
    @State private var message: String?
    init(studio: Studio, shot: Shot) {
        self.studio = studio
        self.shot = shot
        _draft = State(initialValue: shot.edit)
    }
    var body: some View {
        NavigationStack {
            HStack {
                ZStack {
                    Color.black
                    if let image = comparing ? source : result {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        ProgressView()
                    }
                }.task(id: draft) { await update() }
                ScrollView {
                    HStack {
                        Button(comparing ? "After" : "Before") { comparing.toggle() }
                        Spacer()
                        Button("Reset") { draft = shot.capture }
                        Icon("Rotate", "rotate.right") { draft.turns = (draft.turns + 1) % 4 }
                        Menu("Crop") {
                            ForEach([0.0, 1, 2.0 / 3, 3.0 / 2, 9.0 / 16, 16.0 / 9], id: \.self) { ratio in
                                Button(aspectName(ratio)) { draft.aspect = ratio }
                            }
                        }
                    }.padding(.horizontal)
                    GrainDial("Crop", $draft.crop, 1...4).padding(.horizontal)
                    ProfileStrip(store: studio.profiles, source: sample, recipe: $draft)
                    Picker("Adjustment", selection: $parameter) {
                        ForEach(Parameter.allCases, id: \.self) { key in
                            Text(key.rawValue.capitalized).tag(key)
                        }
                    }
                    GrainDial(
                        parameter.rawValue.capitalized,
                        Binding(get: { draft.profile[parameter] }, set: { draft.profile[parameter] = $0 }),
                        parameter.range
                    ).padding(.horizontal)
                }.frame(maxWidth: 360)
            }.font(.caption).disabled(saving)
                .navigationTitle("Develop").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(saving || result == nil)
                    }
                }
                .interactiveDismissDisabled(saving)
                .alert(
                    "Develop",
                    isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
                ) {
                    Button("OK") {}
                } message: {
                    Text(message ?? "")
                }
        }
    }
    private func update() async {
        do {
            if source == nil {
                source = try await PhotoLibrary.shared.thumbnail(shot.original, pixels: 1600)
                sample = try await PhotoLibrary.shared.thumbnail(shot.original, pixels: 220)
            }
            guard let source, !Task.isCancelled else { return }
            try await Task.sleep(for: .milliseconds(35))
            let output = await renderer.render(source, recipe: draft)
            if !Task.isCancelled { result = output }
        } catch is CancellationError {} catch { message = error.localizedDescription }
    }
    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                studio.replace(try await PhotoLibrary.shared.commit(shot, recipe: draft))
                dismiss()
            } catch { message = error.localizedDescription }
        }
    }
}

func aspectName(_ ratio: Double) -> String {
    switch ratio {
    case 0: "Native"
    case 1: "1:1"
    case 2.0 / 3: "2:3"
    case 3.0 / 2: "3:2"
    case 9.0 / 16: "9:16"
    default: "16:9"
    }
}
