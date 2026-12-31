import SwiftUI

struct Preferences: View {
    let studio: Studio
    @AppStorage("defaultProfile") private var profile = FilterProfile.builtins[0].id
    @AppStorage("strength") private var strength = 1.0
    @AppStorage("aspect") private var aspect = 0.0
    @AppStorage("mode") private var mode = Mode.photo.rawValue
    @AppStorage("preferredLens") private var lens = ""
    @AppStorage("heif") private var heif = false
    @AppStorage("resolutionMP") private var resolution = 0
    @AppStorage("grid") private var grid = true
    @AppStorage("level") private var level = false
    @AppStorage("haptics") private var haptics = true
    @AppStorage("silent") private var silent = false
    @AppStorage("geotag") private var geotag = false
    @AppStorage("movieAudio") private var movieAudio = false
    @AppStorage("original") private var original = false
    @AppStorage("processed") private var processed = false
    @AppStorage("showISO") private var showISO = false
    @AppStorage("showTime") private var showTime = false
    @AppStorage("showEV") private var showEV = false
    @AppStorage("showFocal") private var showFocal = false
    @AppStorage("showWB") private var showWB = false
    @AppStorage("showHistogram") private var showHistogram = false
    let dismiss: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section("On launch") {
                    Picker("Profile", selection: $profile) {
                        ForEach(studio.profiles.all) { p in Text(p.family + " · " + p.name).tag(p.id) }
                    }
                    GrainDial("Intensity", $strength, 0...1).font(.caption)
                    Picker("Aspect", selection: $aspect) {
                        ForEach([0.0, 1, 1.5, 16.0 / 9], id: \.self) { value in
                            Text(aspectName(value)).tag(value)
                        }
                    }
                    Picker("Mode", selection: $mode) {
                        ForEach(studio.modes, id: \.self) { value in Text(value.rawValue).tag(value.rawValue)
                        }
                    }
                    Picker("Lens", selection: $lens) {
                        Text("System default").tag("")
                        ForEach(
                            studio.limits.lenses.keys.sorted {
                                (studio.limits.lenses[$0] ?? $0) < (studio.limits.lenses[$1] ?? $1)
                            }, id: \.self
                        ) { id in
                            Text(studio.limits.lenses[id] ?? id).tag(id)
                        }
                    }
                }
                Section("Finder information") {
                    Toggle("ISO", isOn: $showISO)
                    Toggle("Shutter speed", isOn: $showTime)
                    Toggle("Exposure compensation", isOn: $showEV)
                    Toggle("Equivalent focal length", isOn: $showFocal)
                    Toggle("White balance", isOn: $showWB)
                    Toggle("Histogram", isOn: $showHistogram)
                }
                Section("Camera") {
                    if studio.limits.heif { Toggle("HEIF original", isOn: $heif) }
                    if studio.limits.resolutions.count > 1 {
                        Picker(
                            "Resolution",
                            selection: Binding(
                                get: {
                                    studio.limits.resolutions.contains(resolution)
                                        ? resolution : studio.limits.resolutions.last ?? 0
                                },
                                set: { resolution = $0 })
                        ) {
                            ForEach(studio.limits.resolutions.reversed(), id: \.self) { mp in
                                Text("\(mp) MP").tag(mp)
                            }
                        }
                    }
                    Toggle("Thirds grid", isOn: $grid)
                    Toggle("Horizon", isOn: $level)
                    Toggle("Movie audio", isOn: $movieAudio).disabled(studio.recording)
                    Toggle("Haptics", isOn: $haptics)
                    if studio.limits.sound { Toggle("Silent shutter", isOn: $silent) }
                    Toggle("Geotag photos", isOn: $geotag)
                }
                Section {
                    Toggle("Save original", isOn: $original)
                    Toggle("Save graded JPEG", isOn: $processed)
                } header: {
                    Text("Automatic copies to Apple Photos")
                } footer: {
                    Text(
                        "Grain always keeps the original and edit in its local Roll. DNG files can be exported separately. Shared images include location when geotagged."
                    )
                }
                Section("About the looks") {
                    Text(
                        "Independent creative interpretations. Camera and film names describe inspiration. Grain is unaffiliated with those manufacturers."
                    )
                }
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}
