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
                    do { try await RenderChecks.run() }
                    catch { print("GRAIN_CHECKS_FAILED",error) }
                    exit(0)
                }
            } else { Finder().tint(.brass).preferredColorScheme(.dark) }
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
                Button { studio.browsing.toggle(); studio.pro = false } label: {
                    VStack {
                        Text(studio.recipe.profile.family.uppercased()).font(.caption2).tracking(2)
                        Text(studio.recipe.profile.name).font(.headline)
                    }
                }
                Spacer()
                Icon("Settings", "gearshape") { page = .settings }
            }
            ZStack {
                Color.black
                Viewfinder(renderer:studio.camera.renderer)
            }
            if studio.browsing { GradePanel(studio:studio) }
            if studio.pro { ProPanel(studio: studio) }
            HStack {
                Icon("Controls", "slider.horizontal.3") { studio.pro.toggle(); studio.browsing = false }
                if studio.limits.flash { Icon("Flash", studio.controls.flash ? "bolt.fill" : "bolt.slash") { studio.controls.flash.toggle() } }
                Menu(studio.mode.rawValue) {
                    ForEach(studio.modes,id:\.self) { mode in Button(mode.rawValue) { studio.mode = mode } }
                }
                Menu(aspectName(studio.recipe.aspect)) {
                    ForEach([0.0,1,1.5,16.0/9],id:\.self) { ratio in
                        Button(aspectName(ratio)) { studio.mode = .photo; studio.recipe.aspect = ratio }
                    }
                }
                Spacer()
                Menu(String(format:"%.1f×",studio.controls.zoom)) {
                    ForEach(studio.limits.lenses.keys.sorted(), id: \.self) { id in
                        Button(studio.limits.lenses[id] ?? id) { studio.camera.queue.async { [camera = studio.camera] in camera.change(id) } }
                    }
                }
            }.padding(.horizontal)
            Button { studio.shoot() } label: {
                Circle().fill(.white).padding(5).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 76)
            }.accessibilityLabel("Take photo").disabled(studio.busy || !studio.ready)
        }.onChange(of: phase == .active && page == nil, initial: true) { _, active in studio.activate(active) }
        .task { await studio.load() }
        .alert("Camera", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Close", role: .cancel) {}
        } message: { Text(studio.error ?? "") }
        .background(Color.charcoal).sheet(item: $page) { route in
            if route == .gallery { Gallery(studio:studio) } else { Text("Settings") }
        }
    }
}
