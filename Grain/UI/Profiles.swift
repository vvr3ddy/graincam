import CoreImage
import SwiftUI

/// Only visible cells request renders. Each cell caches its uniforms across frames.
private actor SwatchRenderer {
    private var previous: FilterProfile?
    private var parameters: [CIVector]?
    func render(_ source: CGImage, profile: FilterProfile) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if profile != previous {
            parameters = Engine.uniforms(profile)
            previous = profile
        }
        guard
            let image = Engine.render(
                CIImage(cgImage: source),
                ColourGradeConfiguration(profile: profile, strength: profile.intensity ?? 1),
                parameters: parameters)
        else { return nil }
        return Engine.context.createCGImage(image, from: image.extent)
    }
}

private struct Swatch: View {
    let source: CGImage?
    let profile: FilterProfile
    @State private var renderer = SwatchRenderer()
    @State private var output: CGImage?
    var body: some View {
        Color.black.overlay {
            if let output { Image(decorative: output, scale: 1).resizable().scaledToFill() }
        }.clipped().task(id: source.map(ObjectIdentifier.init)) {
            if let source, let result = await renderer.render(source, profile: profile), !Task.isCancelled {
                output = result
            }
        }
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
        VStack(spacing: 4) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(store.groups, id: \.self) { family in
                            Button(family.uppercased()) { group = family }
                                .foregroundStyle(group == family ? Color.brass : .secondary).id(family)
                        }
                    }.padding(.horizontal).frame(height: 32)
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
                                Swatch(source: source, profile: profile).frame(width: 94, height: 60)
                                    .overlay(
                                        Rectangle().stroke(
                                            profile.id == recipe.profile.id ? Color.brass : .clear,
                                            lineWidth: 2))
                                Text(profile.name).lineLimit(1).minimumScaleFactor(0.6)
                            }.frame(width: 94).foregroundStyle(.primary)
                        }
                    }
                }.padding(.horizontal)
            }.frame(height: 84).id(group)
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
            VStack {
                Swatch(source: source, profile: profile).id(profile).frame(height: 170)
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
