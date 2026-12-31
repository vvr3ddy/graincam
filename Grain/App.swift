import SwiftUI

enum Page: String, Identifiable {
    case gallery, settings
    var id: String { rawValue }
}

extension Color {
    static let brass = Color(red: 0.92, green: 0.73, blue: 0.45)
    static let charcoal = Color(white: 0.075)
}

struct Icon: View {
    let title: String
    let symbol: String
    let action: () -> Void
    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(minWidth: 44, minHeight: 44)
        }.accessibilityLabel(title)
    }
}

@main struct GrainApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--render-checks") {
                    ProgressView().task {
                        do { try await RenderChecks.run() } catch { print("GRAIN_CHECKS_FAILED", error) }
                        exit(0)
                    }
                } else {
                    Finder().tint(.brass).preferredColorScheme(.dark)
                }
            #else
                Finder().tint(.brass).preferredColorScheme(.dark)
            #endif
        }
    }
}

struct Finder: View {
    @Environment(\.scenePhase) var phase
    @State var studio = Studio()
    @State private var page: Page?
    var body: some View {
        VStack {
            HStack {
                Icon("Gallery", "square.grid.2x2") { page = .gallery }
                Spacer()
                Button {
                    studio.browsing.toggle()
                    studio.pro = false
                } label: {
                    VStack {
                        Text(studio.recipe.profile.family.uppercased()).font(.caption2).tracking(2)
                        Text(studio.recipe.profile.name).font(.headline)
                    }
                }
                Spacer()
                Icon("Settings", "gearshape") { page = .settings }
            }
            Composition(studio: studio)
                .overlay {
                    if studio.countdown > 0 {
                        Text(String(studio.countdown)).font(.largeTitle.monospacedDigit())
                    }
                }
                .overlay { if studio.busy { Color.black.opacity(0.14).allowsHitTesting(false) } }
            if studio.browsing { GradePanel(studio: studio) }
            if studio.pro { ProPanel(studio: studio) }
            HStack {
                Icon("Controls", "slider.horizontal.3") {
                    studio.pro.toggle()
                    studio.browsing = false
                }
                if studio.limits.flash {
                    Icon("Flash", studio.controls.flash ? "bolt.fill" : "bolt.slash") {
                        studio.controls.flash.toggle()
                    }
                }
                Menu(studio.mode.rawValue) {
                    ForEach(studio.modes, id: \.self) { mode in Button(mode.rawValue) { studio.mode = mode } }
                }
                Menu(aspectName(studio.recipe.aspect)) {
                    ForEach([0.0, 1, 1.5, 16.0 / 9], id: \.self) { ratio in
                        Button(aspectName(ratio)) {
                            studio.mode = .photo
                            studio.recipe.aspect = ratio
                        }
                    }
                }
                Spacer()
                Menu(String(format: "%.1f×", studio.controls.zoom)) {
                    ForEach(studio.limits.lenses.keys.sorted(), id: \.self) { id in
                        Button(studio.limits.lenses[id] ?? id) {
                            studio.camera.queue.async { [camera = studio.camera] in camera.change(id) }
                        }
                    }
                }
                .accessibilityLabel("Lens and zoom").disabled(studio.busy || studio.limits.lenses.isEmpty)
            }.font(.subheadline.monospacedDigit()).padding(.horizontal)
            HStack {
                Menu {
                    ForEach([0, 3, 10], id: \.self) { seconds in
                        Button(seconds == 0 ? "Off" : "\(seconds) s") { studio.delay = seconds }
                    }
                    Button("Three shots") { studio.delay = -1 }
                } label: {
                    VStack {
                        Image(systemName: "timer")
                        Text(studio.delay < 0 ? "×3" : studio.delay == 0 ? "Off" : "\(studio.delay)s").font(
                            .caption2)
                    }.frame(width: 56, height: 56)
                }
                Spacer()
                Button {
                    studio.trigger()
                } label: {
                    Circle().fill(Color(white: 0.96)).padding(5).overlay(
                        Circle().stroke(.white, lineWidth: 2)
                    ).frame(width: 72)
                        .scaleEffect(studio.busy ? 0.89 : 1).animation(.snappy, value: studio.busy)
                }.accessibilityLabel("Take photo").disabled(
                    studio.busy || !studio.ready || studio.countdown > 0)
                Spacer()
                Button {
                    page = .gallery
                } label: {
                    Color.charcoal.frame(width: 56, height: 56).overlay {
                        if let shot = studio.shots.first {
                            PhotoImage(url: shot.developed, pixels: 180).scaledToFill()
                        } else {
                            Image(systemName: "photo")
                        }
                    }.clipped()
                }.accessibilityLabel("Camera roll")
            }.padding(.horizontal, 22).padding(.bottom, 6)
        }.onChange(of: phase == .active && page == nil, initial: true) { _, active in studio.activate(active)
        }
        .task { await studio.load() }
        .alert(
            "Camera",
            isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })
        ) {
            Button("Settings") {
                UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }
            Button("Close", role: .cancel) {}
        } message: {
            Text(studio.error ?? "")
        }
        .background(Color.charcoal).sheet(item: $page) { route in
            Group {
                if route == .gallery { Gallery(studio: studio) } else { Preferences(studio: studio) }
            }.preferredColorScheme(nil).presentationDragIndicator(.visible)
        }
    }
}
