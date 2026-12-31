import SwiftUI

enum FinderPanel { case grading, exposure, settings }

struct Finder: View {
    @Environment(\.scenePhase) private var phase
    @State private var studio = Studio()
    @State private var roll = false
    @State private var opening: UUID?
    @AppStorage("geotag") private var geotag = false
    @AppStorage("grid") private var grid = true

    var body: some View {
        // Only the window proposes a size to the preview. No controls are its layout siblings.
        Color.black
            .overlay {
                Composition(studio:studio)
                    .padding(.top,48).padding(.bottom,118)
                    .clipped()
                    .allowsHitTesting(studio.ready)
            }
            .overlay(alignment:.top) { header }
            .overlay {
                if studio.countdown > 0 {
                    Text(String(studio.countdown)).font(.largeTitle.monospacedDigit())
                }
            }
            .overlay(alignment:.bottom) { dock }
            .background(.black)
            .ignoresSafeArea(.keyboard)
            .onChange(of:phase == .active && !roll,initial:true) { _,active in studio.activate(active) }
            .onChange(of:geotag) { _,enabled in studio.geotags.enable(enabled && studio.active) }
            .task { await studio.load() }
            .sheet(isPresented:$roll) {
                Gallery(studio:studio,opening:opening).presentationDragIndicator(.visible)
            }
            .alert("Camera",isPresented:Binding(get:{studio.error != nil},set:{if !$0 {studio.error = nil}})) {
                Button("Settings") { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
                Button("Close",role:.cancel) {}
            } message: { Text(studio.error ?? "") }
    }
    private var header: some View {
        HStack(spacing:0) {
            if studio.limits.flash {
                Icon("Flash",studio.controls.flash ? "bolt.fill":"bolt.slash") { studio.controls.flash.toggle() }
                    .foregroundStyle(studio.controls.flash ? Color.signal:.white)
            }
            Icon("Grid",grid ? "grid":"grid.circle") { grid.toggle() }
                .foregroundStyle(grid ? Color.signal:.white)
            Spacer(minLength:4)
            Button { studio.toggle(.grading) } label: {
                HStack(spacing:5) {
                    Image(systemName:"camera.filters")
                    Text(studio.recipe.profile.name).lineLimit(1).minimumScaleFactor(0.72)
                }.font(.subheadline.weight(.medium)).padding(.horizontal,12).frame(height:34)
                    .background(.white.opacity(0.1),in:Capsule())
            }.foregroundStyle(studio.panel == .grading ? Color.signal:.white)
            Spacer(minLength:4)
            Icon("Exposure controls","slider.horizontal.3") { studio.toggle(.exposure) }
                .foregroundStyle(studio.panel == .exposure ? Color.signal:.white)
            Icon("Settings","gearshape") { studio.toggle(.settings) }
        }.padding(.horizontal,6).tint(.white).frame(height:48)
    }
    private var dock: some View {
        GeometryReader { size in
            VStack(spacing:0) {
                Spacer(minLength:0)
                if studio.panel != .settings {
                    zoomBar.frame(height:44)
                }
                if let panel = studio.panel {
                    CameraDrawer(panel:panel,available:size.size.height-180,dismiss:{ studio.panel = nil }) {
                        switch panel {
                        case .grading: GradePanel(studio:studio)
                        case .exposure: ProPanel(studio:studio)
                        case .settings: Preferences(studio:studio) { studio.panel = nil }
                        }
                    }.id(panel).transition(.move(edge:.bottom).combined(with:.opacity))
                }
                shutterRow
            }.animation(.snappy(duration:0.24),value:studio.panel)
        }
    }
    private var zoomBar: some View {
        HStack {
            Menu {
                Picker("Mode",selection:$studio.mode) {
                    ForEach(studio.modes,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Menu("Aspect") {
                    ForEach([0.0,1,1.5,16.0/9],id:\.self) { ratio in
                        Button(aspectName(ratio)) { studio.mode = .photo; studio.recipe.aspect = ratio }
                    }
                }
                Menu("Timer") {
                    ForEach([0,3,10],id:\.self) { seconds in
                        Button(seconds == 0 ? "Off":"\(seconds) s") { studio.delay = seconds }
                    }
                    Button("Three shots") { studio.delay = -1 }
                }
            } label: {
                HStack(spacing:4) {
                    Text(studio.mode.rawValue)
                    if studio.delay != 0 { Image(systemName:"timer") }
                    Image(systemName:"chevron.down").font(.caption2)
                }.frame(height:44)
            }
            Spacer()
            Menu(String(format:"%.1f×",studio.controls.zoom)) {
                ForEach(studio.limits.lenses.keys.sorted(),id:\.self) { id in
                    Button(studio.limits.lenses[id] ?? id) {
                        studio.camera.queue.async { [camera = studio.camera] in camera.change(id) }
                    }
                }
            }
        }.padding(.horizontal,18).font(.subheadline.weight(.medium)).tint(.white)
    }
    private var shutterRow: some View {
        HStack {
            Button {
                opening = studio.shots.first?.id
                roll = true
            } label: {
                Color.charcoal.frame(width:48,height:48).overlay {
                    if let shot = studio.shots.first {
                        PhotoImage(url:shot.developed,pixels:160).scaledToFill().id(shot.revision)
                    } else { Image(systemName:"photo") }
                }.clipShape(RoundedRectangle(cornerRadius:10))
            }.accessibilityLabel("Last photograph").contextMenu {
                Button("Open Roll") { opening = nil; roll = true }
            }
            Spacer()
            Button { studio.trigger() } label: {
                Circle().fill(.white).padding(5).overlay(Circle().strokeBorder(.white,lineWidth:2.5))
                    .frame(width:70,height:70)
                    .scaleEffect(studio.busy ? 0.9:1).animation(.snappy,value:studio.busy)
            }.accessibilityLabel("Take photo").disabled(studio.busy || !studio.ready || studio.countdown > 0)
            Spacer()
            Icon("Roll","square.grid.2x2") { opening = nil; roll = true }.frame(width:48)
        }.frame(height:82).padding(.horizontal,24).background(.black).tint(.white)
    }
}

private struct CameraDrawer<Content:View>: View {
    let panel: FinderPanel
    let available: CGFloat
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var expanded = false
    @GestureState private var drag = 0.0
    var body: some View {
        let compact: CGFloat = panel == .settings ? 390 : panel == .grading ? 260:230
        let limit = max(120,min(available,540))
        let height = min(limit,expanded ? limit:compact)
        VStack(spacing:0) {
            Button {
                if panel == .grading { dismiss() } else { expanded.toggle() }
            } label: {
                Capsule().fill(.secondary).frame(width:36,height:5)
                    .frame(maxWidth:.infinity).frame(height:26).contentShape(Rectangle())
            }.accessibilityLabel(panel == .grading ? "Close grading":"Resize controls")
            .simultaneousGesture(DragGesture(minimumDistance:8).updating($drag) { value,state,_ in
                state = value.translation.height
            }.onEnded { value in
                if value.predictedEndTranslation.height > 65 { dismiss() }
                else if value.translation.height < -15 && panel != .grading { expanded = true }
            })
            if panel == .grading {
                ScrollView { content() }.scrollBounceBehavior(.basedOnSize)
            } else { content() }
        }.frame(height:height,alignment:.top)
        .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:22))
        .clipShape(RoundedRectangle(cornerRadius:22))
        .offset(y:max(0,drag))
        .animation(.snappy,value:expanded)
        .accessibilityAction(.escape,dismiss)
    }
}
