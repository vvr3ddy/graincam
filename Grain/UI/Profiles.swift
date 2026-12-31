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
    var onAdjust: (() -> Void)? = nil
    var onSaveRecipe: (() -> Void)? = nil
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
        VStack(spacing: 12) {
            // Single calm header row: film families + Adjust + options menu
            HStack(spacing: 8) {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.groups, id: \.self) { family in
                                let active = group == family
                                Button {
                                    group = family
                                } label: {
                                    Text(family)
                                        .font(.caption.weight(active ? .semibold : .medium))
                                        .foregroundStyle(active ? .black : .white.opacity(0.7))
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(
                                            active ? Color.white : .white.opacity(0.07), in: Capsule())
                                }
                                .id(family)
                            }
                        }
                    }.onAppear {
                        group = recipe.profile.family
                        scroll.scrollTo(group, anchor: .center)
                    }
                }
                if let onAdjust {
                    Button(action: onAdjust) {
                        Label("Adjust", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(.white.opacity(0.12), in: Capsule())
                    }
                }
                Menu {
                    Button {
                        store.star(recipe.profile)
                    } label: {
                        Label(
                            store.favourite(recipe.profile) ? "Unfavourite" : "Favourite",
                            systemImage: store.favourite(recipe.profile) ? "star.slash" : "star")
                    }
                    Button {
                        draft = recipe.profile
                        draft?.intensity = recipe.strength
                    } label: {
                        Label("Edit profile", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        select(store.save(recipe.profile, duplicate: true))
                        group = "Custom"
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    if let onSaveRecipe {
                        Button(action: onSaveRecipe) {
                            Label("Save recipe", systemImage: "bookmark")
                        }
                    }
                    if recipe.profile.family == "Custom" {
                        Divider()
                        Button(role: .destructive) {
                            deleting = true
                        } label: {
                            Label("Delete profile", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .accessibilityLabel("Profile options")
            }
            .padding(.horizontal, 14)

            // Spacious swatch carousel
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    let profiles = store.profiles(in: group)
                    if profiles.isEmpty {
                        Text("No profiles here yet").foregroundStyle(.white.opacity(0.55))
                    }
                    ForEach(profiles) { profile in
                        let selected = profile.id == recipe.profile.id
                        Button {
                            select(profile)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Swatch(source: source, profile: profile)
                                    .frame(width: 92, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8).strokeBorder(
                                            selected ? Color.signal : .white.opacity(0.1),
                                            lineWidth: selected ? 2 : 0.5))
                                Text(profile.name)
                                    .font(.caption2.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .white : .white.opacity(0.72))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }.frame(width: 92)
                        }.accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(.horizontal, 14)
            }.frame(height: 78).id(group)

            // Single quiet intensity slider
            HStack(spacing: 10) {
                Text("Intensity")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                Slider(value: $recipe.strength).tint(Color.signal).accessibilityLabel("Intensity")
                Text(recipe.strength, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 38, alignment: .trailing)
            }
            .padding(.horizontal, 14)
        }
        .font(.caption)
        .scrollIndicators(.hidden)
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
