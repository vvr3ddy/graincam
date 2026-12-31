import CoreImage
import SwiftUI

/// The editor can supply its own immutable image. Only the bundled reference
/// enters the shared cache, so private photos never cross between sessions.
actor SwatchRenderer {
    static let shared = SwatchRenderer()
    private let cache = NSCache<NSData, CGImage>()
    private lazy var reference: CIImage? = {
        guard let url = Bundle.main.url(forResource: "Reference", withExtension: "jpg"),
            let image = CIImage(contentsOf: url)
        else { return nil }
        let scale = 216 / image.extent.width
        return image.transformed(by: .init(scaleX: scale, y: scale))
    }()
    init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 96
    }
    func purge() { cache.removeAllObjects() }
    func render(_ source: CGImage?, profile: FilterProfile) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let key = try? encoder.encode(profile) as NSData else { return nil }
        if source == nil, let image = cache.object(forKey: key) { return image }
        guard let input = source.map({ CIImage(cgImage: $0) }) ?? reference,
            let image = Engine.render(
                input, ColourGradeConfiguration(profile: profile, strength: profile.intensity ?? 1)),
            let output = Engine.context.createCGImage(image, from: image.extent)
        else { return nil }
        if source == nil { cache.setObject(output, forKey: key, cost: output.bytesPerRow * output.height) }
        return output
    }
}
private struct Swatch: View {
    let source: CGImage?
    let profile: FilterProfile
    @State private var output: CGImage?
    var body: some View {
        Color.black.overlay {
            if let output { Image(decorative: output, scale: 1).resizable().scaledToFill() }
        }.clipped().task(id: profile, priority: .utility) {
            let result = await SwatchRenderer.shared.render(source, profile: profile)
            if !Task.isCancelled { output = result }
        }.id(source.map(ObjectIdentifier.init))
    }
}
struct ProfileStrip: View {
    let store: ProfileStore
    let source: CGImage?
    @Binding var recipe: ColourGradeConfiguration
    @State private var group = ""
    @State private var draft: FilterProfile?
    @State private var deleting = false
    private func select(_ profile: FilterProfile) {
        var next = recipe
        next.profile = profile
        if let intensity = profile.intensity { next.strength = intensity }
        recipe = next
        store.select(profile)
    }
    var body: some View {
        VStack(spacing: 1) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(store.groups, id: \.self) { family in
                            Button(family) { group = family }.fontWeight(.medium)
                                .foregroundStyle(group == family ? Color.signal : .secondary).id(family)
                        }
                    }.padding(.horizontal).frame(height: 26)
                }.onAppear {
                    group = recipe.profile.family
                    scroll.scrollTo(group, anchor: .center)
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    let profiles = store.profiles(in: group)
                    if profiles.isEmpty { Text("No profiles here yet").foregroundStyle(.secondary) }
                    ForEach(profiles) { profile in
                        Button {
                            select(profile)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Swatch(source: source, profile: profile).frame(width: 76, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6).strokeBorder(
                                            profile.id == recipe.profile.id ? Color.signal : .clear,
                                            lineWidth: 2))
                                Text(profile.name).lineLimit(1).minimumScaleFactor(0.6)
                            }.frame(width: 76).foregroundStyle(.primary)
                        }.accessibilityAddTraits(profile.id == recipe.profile.id ? .isSelected : [])
                    }
                }.padding(.horizontal)
            }.frame(height: 62).id(group)
            HStack {
                Icon("Favourite profile", store.favourite(recipe.profile) ? "star.fill" : "star") {
                    store.star(recipe.profile)
                }
                Slider(value: $recipe.strength).accessibilityLabel("Intensity")
                Text(recipe.strength, format: .percent).monospacedDigit()
                Menu {
                    Button("Edit profile") {
                        draft = recipe.profile
                        draft?.intensity = recipe.strength
                    }
                    Button("Duplicate") {
                        select(store.save(recipe.profile, duplicate: true))
                        group = "Custom"
                    }
                    if recipe.profile.family == "Custom" {
                        Button("Delete profile", role: .destructive) { deleting = true }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }
            }.padding(.horizontal, 8)
        }.font(.caption).scrollIndicators(.hidden).background(Color.charcoal)
            .confirmationDialog("Delete profile?", isPresented: $deleting) {
                Button("Delete", role: .destructive) {
                    store.delete(recipe.profile)
                    select(FilterProfile.builtins[0])
                    group = recipe.profile.family
                }
            }.sheet(item: $draft) { profile in
                ProfileForm(profile: profile, source: source) { updated in
                    select(store.save(updated))
                    group = "Custom"
                }
            }
    }
}
private struct ProfileForm: View {
    @Environment(\.dismiss) private var dismiss
    @State var profile: FilterProfile
    let source: CGImage?
    let save: (FilterProfile) -> Void
    var body: some View {
        NavigationStack {
            HStack {
                Swatch(source: source, profile: profile).id(profile).aspectRatio(1.5, contentMode: .fit)
                    .frame(maxWidth: 240)
                Form {
                    TextField("Profile name", text: $profile.name)
                    ForEach(Parameter.allCases, id: \.self) { key in
                        dial(
                            key.rawValue.capitalized,
                            Binding(get: { profile[key] }, set: { profile[key] = $0 }), key.range
                        ).font(.caption)
                    }
                }
            }.navigationTitle("Custom profile").navigationBarTitleDisplayMode(.inline).toolbar {
                Button("Cancel") { dismiss() }
                Button("Save") {
                    save(profile)
                    dismiss()
                }.disabled(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
