import SwiftUI

enum FinderPanel { case grading, exposure, settings }

struct Finder: View {
    @Environment(\.scenePhase) private var phase
    @State private var studio = Studio()
    @State private var roll = false
    @State private var opening: UUID?
    @AppStorage("geotag") private var geotag = false
    @AppStorage("showHistogram") private var histogram = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let deck = min(322, max(216, size.width * 0.365))
            HStack(spacing: 0) {
                ShootingDisplay(studio: studio)
                    .frame(width: size.width - deck, height: size.height).clipped()
                CameraDeck(studio: studio) { last in
                    opening = last ? studio.shots.first?.id : nil
                    roll = true
                }.frame(width: deck, height: size.height).background(Color.charcoal)
            }
            .overlay(alignment: .bottomLeading) {
                if let panel = studio.panel {
                    let settings = panel == .settings
                    CameraDrawer(panel: panel, available: size.height - 8, dismiss: { studio.panel = nil }) {
                        switch panel {
                        case .grading: GradePanel(studio: studio)
                        case .exposure: ProPanel(studio: studio)
                        case .settings: Preferences(studio: studio) { studio.panel = nil }
                        }
                    }.frame(width: settings ? min(430, size.width - deck) : size.width - deck)
                        .id(panel).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }.animation(.snappy(duration: 0.22), value: studio.panel)
        }.background(.black).ignoresSafeArea(.keyboard).statusBarHidden()
            .cameraFeedback(trigger: studio.mode)
            .cameraFeedback(trigger: studio.recipe.profile.id)
            .cameraFeedback(trigger: studio.panel)
            .cameraFeedback(.impact(weight: .light), trigger: studio.controls.locked)
            .cameraFeedback(.impact(weight: .light), trigger: studio.controls.holdExposure)
            .sensoryFeedback(trigger: studio.recording && !studio.finishing) { _, started in
                guard UserDefaults.standard.bool(forKey: "haptics") else { return nil }
                return started ? .start : .stop
            }
            .sensoryFeedback(.selection, trigger: studio.lens) { old, _ in
                !old.isEmpty && UserDefaults.standard.bool(forKey: "haptics")
            }
            .onChange(of: phase == .active && !roll, initial: true) { _, active in studio.activate(active) }
            .onChange(of: geotag) { _, enabled in studio.geotags.enable(enabled && studio.active) }
            .onChange(of: histogram, initial: true) { _, enabled in studio.histogram = enabled }
            .task {
                await studio.load()
                #if DEBUG
                    if FinderCheck.enabled {
                        do { try await FinderCheck.run(studio) } catch {
                            print("GRAIN_FINDER_FAILED", error, studio.error ?? "")
                        }
                        exit(0)
                    }
                #endif
            }
            .fullScreenCover(isPresented: $roll) {
                Gallery(studio: studio, opening: opening)
            }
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
    }
}

private struct ShootingDisplay: View {
    @Bindable var studio: Studio
    @AppStorage("showISO") private var iso = false
    @AppStorage("showTime") private var time = false
    @AppStorage("showEV") private var ev = false
    @AppStorage("showFocal") private var focal = false
    @AppStorage("showWB") private var white = false
    @State private var flash = false
    var body: some View {
        Color.black
            .overlay {
                Composition(studio: studio)
                    .padding(.bottom, 44).clipped()
                    .overlay { if flash { Color.white.opacity(0.21).allowsHitTesting(false) } }
                    .task(id: studio.captureTick) {
                        guard studio.captureTick > 0 else { return }
                        flash = true
                        try? await Task.sleep(for: .milliseconds(55))
                        withAnimation(.easeOut(duration: 0.12)) { flash = false }
                    }
            }
            .overlay(alignment: .top) { topBar }
            .overlay(alignment: .leading) { modes.padding(.bottom, 24) }
            .overlay(alignment: .bottom) { infoBar }
            .overlay {
                if studio.countdown > 0 { Text(String(studio.countdown)).font(.largeTitle.monospacedDigit()) }
            }
            .overlay(alignment: .bottom) {
                if showFocusSlider {
                    FocusSlider(studio: studio)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 50)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if studio.histogram {
                    Histogram(bins: studio.bins).frame(width: 112, height: 44).padding(6).background(
                        .black.opacity(0.6)
                    ).padding(.bottom, showFocusSlider ? 102 : 50)
                }
            }
            .animation(.snappy(duration: 0.2), value: showFocusSlider)
            .font(.caption.weight(.medium)).monospacedDigit().tint(.white)
    }
    private var showFocusSlider: Bool {
        studio.controls.focusMode == .manual
            && studio.limits.manualFocus
            && !studio.controls.locked
            && studio.panel == nil
    }
    private var topBar: some View {
        HStack(spacing: 10) {
            Menu(studio.mode.rawValue) {
                ForEach(studio.modes, id: \.self) { mode in Button(mode.rawValue) { studio.mode = mode } }
            }.disabled(studio.recording)
            Menu(aspectName(studio.recipe.aspect)) {
                ForEach([0.0, 1, 1.5, 16.0 / 9], id: \.self) { ratio in
                    Button(aspectName(ratio)) {
                        studio.mode = .photo
                        studio.recipe.aspect = ratio
                    }
                }
            }.disabled(studio.recording)
            Spacer(minLength: 0)
            if studio.recording {
                Label(studio.finishing ? "Saving" : "REC", systemImage: "circle.fill").foregroundStyle(.red)
            }
            ZoomControls(studio: studio)
        }.padding(.horizontal, 10).frame(height: 44).background(.black.opacity(0.5))
    }
    private var modes: some View {
        VStack(spacing: 0) {
            Button("P") {
                if !studio.recording { studio.mode = .photo }
                studio.controls.locked = false
                studio.controls.holdExposure = false
                studio.controls.manual = false
            }.frame(width: 48, height: 44).accessibilityLabel("Automatic exposure")
                .foregroundStyle(!studio.controls.manual && studio.mode == .photo ? Color.signal : .white)
            if studio.limits.time != nil {
                Button("M") {
                    studio.controls.locked = false
                    studio.controls.holdExposure = false
                    studio.setManualExposure(true)
                    studio.toggle(.exposure)
                }.frame(width: 48, height: 44).accessibilityLabel("Manual exposure")
                    .foregroundStyle(studio.controls.manual ? Color.signal : .white)
            }
            Icon("Looks", "camera.filters") { studio.toggle(.grading) }
        }.font(.headline).background(.black.opacity(0.58), in: Capsule()).padding(.leading, 6)
            .disabled(studio.recording && studio.mode != .photo)
    }
    private var infoBar: some View {
        HStack(spacing: 10) {
            Button {
                studio.toggle(.grading)
            } label: {
                Label(studio.recipe.profile.name, systemImage: "camera.filters").lineLimit(1).frame(
                    height: 44)
            }
            Spacer(minLength: 0)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    if time { Text(studio.readings.shutter) }
                    if iso { Text(studio.readings.iso) }
                    if focal { Text(studio.readings.focal) }
                    if white { Text(studio.readings.balance) }
                    if ev { Text(studio.readings.bias) }
                }.frame(height: 44)
            }.scrollIndicators(.hidden).defaultScrollAnchor(.trailing)
            Icon("Exposure controls", "plusminus") { studio.toggle(.exposure) }
        }.padding(.leading, 12).frame(height: 44).background(.black)
    }
}

private struct FocusSlider: View {
    @Bindable var studio: Studio
    var body: some View {
        HStack(spacing: 10) {
            Text("MF").font(.caption.bold()).foregroundStyle(Color.signal)
            Image(systemName: "camera.macro").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: $studio.controls.focus, in: 0...1)
                .tint(Color.signal)
                .accessibilityLabel("Manual focus")
            Image(systemName: "infinity").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(String(format: "%.2f", studio.controls.focus))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .frame(maxWidth: 420)
        .background(.black.opacity(0.68), in: Capsule())
        .contentShape(Capsule())
    }
}

private struct ZoomControls: View {
    let studio: Studio
    var body: some View {
        let l = studio.limits
        let current = l.usesCrop ? studio.zoom : studio.readings.zoom
        HStack(spacing: 6) {
            if l.usesCrop { Image(systemName: "crop").accessibilityLabel("Digital crop") }
            ForEach(Array(l.presets.prefix(4)), id: \.self) { value in
                Button(l.label(value)) { studio.zoom = value }
                    .frame(minWidth: 32, minHeight: 44)
                    .foregroundStyle(abs(current - value) < 0.03 ? Color.signal : .white)
            }
            Menu {
                Section("Camera input") {
                    ForEach(
                        l.lenses.keys.sorted { (l.lenses[$0] ?? $0) < (l.lenses[$1] ?? $1) },
                        id: \.self
                    ) { id in
                        Button {
                            studio.switchLens(id)
                        } label: {
                            if studio.lens == id {
                                Label(l.lenses[id] ?? id, systemImage: "checkmark")
                            } else {
                                Text(l.lenses[id] ?? id)
                            }
                        }.disabled(studio.recording)
                    }
                }
                Section(
                    (l.usesCrop ? "Digital crop · " : "Zoom · ") + l.label(l.adjustmentRange.lowerBound)
                        + " – " + l.label(l.adjustmentRange.upperBound)
                ) {
                    ForEach(l.presets, id: \.self) { value in Button(l.label(value)) { studio.zoom = value } }
                    Button("Fine adjustment") { studio.toggle(.exposure) }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "camera.aperture")
                    if !l.presets.contains(where: { abs(current - $0) < 0.03 }) { Text(l.label(current)) }
                }.frame(minWidth: 32, minHeight: 44)
            }.accessibilityLabel("Lens and zoom " + l.label(current))
        }.fixedSize()
    }
}

private struct CameraDeck: View {
    @Bindable var studio: Studio
    let gallery: (Bool) -> Void
    @AppStorage("grid") private var grid = true
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let diameter = min(width * 0.62, geometry.size.height - 166)
            VStack(spacing: 6) {
                SpeedSelector(studio: studio).frame(height: 66)
                HStack {
                    let singleLocked =
                        studio.controls.focusMode == .single && studio.readings.focusLocked
                        && !studio.readings.focusing
                    let focusActive = studio.controls.focusMode == .manual || singleLocked
                    Button {
                        studio.cycleFocusMode()
                    } label: {
                        HStack(spacing: 4) {
                            if singleLocked {
                                Circle().fill(Color.signal).frame(width: 5, height: 5)
                            }
                            Text(studio.controls.focusMode.label)
                        }
                    }
                    .foregroundStyle(focusActive ? Color.signal : .white)
                    .accessibilityLabel("Focus mode: \(studio.controls.focusMode.label)")
                    .accessibilityValue(
                        studio.controls.focusMode == .single
                            ? (studio.readings.focusing ? "Focusing" : singleLocked ? "Locked" : "Ready")
                            : studio.controls.focusMode == .manual
                                ? String(format: "%.2f", studio.controls.focus)
                                : "Continuous"
                    )
                    .accessibilityHint("Tap to cycle through AF-C, AF-S and MF.")
                    .disabled(!studio.limits.canFocus || studio.controls.locked)
                    Button("AEL") { studio.controls.holdExposure.toggle() }
                        .foregroundStyle(studio.controls.holdExposure ? Color.signal : .white)
                        .disabled(
                            !studio.limits.canHoldExposure || studio.controls.manual || studio.controls.locked
                        )
                }.buttonStyle(DeckKey())
                HStack(spacing: 0) {
                    if studio.limits.flash {
                        Icon("Flash", studio.controls.flash ? "bolt.fill" : "bolt.slash") {
                            studio.controls.flash.toggle()
                        }
                    }
                    Icon("Grid", "grid") { grid.toggle() }.foregroundStyle(grid ? Color.signal : .white)
                    Spacer(minLength: 0)
                    Icon("Grading", "camera.filters") { studio.toggle(.grading) }
                    Icon("Advanced controls", "slider.horizontal.3") { studio.toggle(.exposure) }
                    Icon("Settings", "gearshape") { studio.toggle(.settings) }
                }.frame(height: 38)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    wheel(diameter)
                    Spacer(minLength: 0)
                    VStack(spacing: 6) {
                        Menu {
                            Button("Automatic") { studio.controls.balanced = false }
                            if studio.limits.balance {
                                Button("Manual temperature and tint") {
                                    studio.controls.balanced = true
                                    studio.panel = .exposure
                                }
                            }
                        } label: {
                            Text(studio.controls.balanced ? "WB" : "AWB").font(.caption.bold())
                                .frame(width: 48, height: 44).background(.white.opacity(0.08), in: Circle())
                        }.disabled(!studio.limits.balance)
                        Button {
                            studio.toggleMovie()
                        } label: {
                            ZStack {
                                Circle().fill(.black.opacity(0.45)).overlay(
                                    Circle().strokeBorder(.white.opacity(0.22)))
                                RoundedRectangle(cornerRadius: studio.recording ? 4 : 16).fill(.red)
                                    .frame(
                                        width: studio.recording ? 18 : 24, height: studio.recording ? 18 : 24)
                            }.frame(width: min(70, width * 0.25), height: min(70, width * 0.25))
                        }.disabled(!studio.ready || studio.finishing || (studio.busy && !studio.recording))
                            .accessibilityLabel(studio.recording ? "Stop recording" : "Record video")
                    }
                }
            }.padding(10).frame(width: width, height: geometry.size.height)
                .font(.subheadline.weight(.medium)).tint(.white)
        }
    }
    private func wheel(_ diameter: CGFloat) -> some View {
        ZStack {
            Circle().fill(.white.opacity(0.055)).overlay(Circle().strokeBorder(.white.opacity(0.14)))
            VStack(spacing: 0) {
                Button {
                    studio.toggle(.settings)
                } label: {
                    VStack(spacing: 1) {
                        Image(systemName: "arrowtriangle.up.fill")
                        Text("MENU").font(.caption2)
                    }.frame(width: 60, height: 44)
                }
                Spacer(minLength: 0)
                Button {
                    gallery(true)
                } label: {
                    HStack(spacing: 4) {
                        if let shot = studio.shots.first {
                            PhotoImage(url: shot.developed, pixels: 96).scaledToFill().frame(
                                width: 26, height: 26
                            ).clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        Image(systemName: "arrowtriangle.down.fill")
                    }.frame(width: 64, height: 44)
                }.accessibilityLabel("Albums and last photograph").disabled(studio.recording)
                    .contextMenu { Button("Albums") { gallery(false) } }
            }
            HStack(spacing: 0) {
                Menu {
                    ForEach([0, 3, 10], id: \.self) { seconds in
                        Button(seconds == 0 ? "Timer off" : "\(seconds) seconds") { studio.delay = seconds }
                    }
                    Button("Three shots") { studio.delay = -1 }
                } label: {
                    Image(systemName: "timer").frame(width: 42, height: 44).foregroundStyle(
                        studio.delay == 0 ? Color.white : Color.signal)
                }
                Spacer(minLength: 0)
                if let id = studio.limits.opposite {
                    Icon("Switch cameras", "arrow.triangle.2.circlepath.camera") { studio.switchLens(id) }
                        .disabled(studio.busy || studio.recording)
                }
            }
            Button {
                if studio.countdown > 0 { studio.cancelCountdown() } else { studio.trigger() }
            } label: {
                Circle().fill(.white).padding(4).overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .frame(width: min(64, diameter * 0.39), height: min(64, diameter * 0.39))
                    .scaleEffect(studio.busy ? 0.88 : 1).animation(.snappy, value: studio.busy)
            }.accessibilityLabel(studio.countdown > 0 ? "Cancel countdown" : "Take photo")
                .disabled(!studio.ready || studio.busy)
        }.frame(width: diameter, height: diameter)
    }
}
private struct DeckKey: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(maxWidth: .infinity, minHeight: 44)
            .background(
                .white.opacity(configuration.isPressed ? 0.22 : 0.09), in: RoundedRectangle(cornerRadius: 7))
    }
}
private struct SpeedSelector: View {
    @State private var detent = 0
    @GestureState private var dragX: CGFloat = 0
    @State private var stripBase: Double?
    @State private var stripTarget = 0
    @State private var lastDetent = 0
    @State private var settle: Double?
    @State private var settleStamp = 0
    @State private var resetStamp = 0
    @State private var resetAt: Date?
    let studio: Studio
    private func step(_ thirds: Int) {
        guard thirds != 0, studio.limits.time != nil, !studio.controls.locked,
            !studio.controls.holdExposure else { return }
        let previous = studio.controls.time
        studio.setManualExposure(true, thirds: thirds)
        if previous != studio.controls.time { detent += 1 }
    }
    // The exposure a step starts from: the manual value, or the metered reading in auto
    // (mirrors Studio.setManualExposure).
    private var effectiveTime: Double {
        !studio.controls.manual && studio.readings.seconds > 0
            ? studio.readings.seconds : studio.controls.time
    }
    private func neighbour(_ thirds: Int) -> String? {
        guard let range = studio.limits.time, effectiveTime > 0 else { return nil }
        let value = min(
            range.upperBound, max(range.lowerBound, effectiveTime * exp2(Double(thirds) / 3)))
        guard value != effectiveTime else { return nil }
        return Readings.duration(value)
    }
    private func stepper(_ thirds: Int, _ title: String, _ symbol: String) -> some View {
        let value = neighbour(thirds)
        return Button {
            step(thirds)
        } label: {
            VStack(spacing: 1) {
                Image(systemName: symbol)
                Text(value ?? "—").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }.frame(width: 54, height: 44)
                .foregroundStyle(value == nil ? Color.secondary : .white)
        }.accessibilityLabel(value.map { "\(title), \($0)" } ?? title)
    }
    private func commit(_ thirds: Int) {
        guard thirds != 0, studio.limits.time != nil, !studio.controls.locked,
            !studio.controls.holdExposure else { return }
        studio.setManualExposure(true, thirds: thirds)
    }
    private func resetToAuto() {
        // Also suppresses the tap that fires when the long press is released.
        resetAt = .now
        guard studio.controls.manual else { return }
        studio.setManualExposure(false)
        stripBase = nil
        settle = nil
        stripTarget = 0
        lastDetent = 0
        resetStamp += 1
    }
    // Third-stop indices reachable from base within the device range.
    private func thirdRange(base: Double, range: ClosedRange<Double>) -> ClosedRange<Int> {
        let lower = Int((log2(range.lowerBound / base) * 3).rounded(.up))
        let upper = max(lower, Int((log2(range.upperBound / base) * 3).rounded(.down)))
        return lower...upper
    }
    private func dragChanged(_ previous: CGFloat, _ current: CGFloat) {
        if current != 0 {
            if settle != nil {
                settle = nil
                stripBase = nil
            }
            if stripBase == nil {
                stripBase = effectiveTime
                lastDetent = 0
                stripTarget = 0
            }
            if let base = stripBase, base > 0, let range = studio.limits.time {
                let thirds = thirdRange(base: base, range: range)
                let target = min(
                    thirds.upperBound,
                    max(thirds.lowerBound, Int((Double(current) / 16).rounded())))
                stripTarget = target
                if target != lastDetent {
                    lastDetent = target
                    detent += 1
                }
            }
        } else if previous != 0 {
            // GestureState resets to 0 on release or cancellation. Keep the chosen speed.
            commit(stripTarget)
            settle = Double(previous) / 16
            settleStamp += 1
            withAnimation(.snappy(duration: 0.25)) { settle = Double(stripTarget) }
        }
    }
    private var stripFloat: Double {
        dragX != 0 ? Double(dragX) / 16 : settle ?? Double(stripTarget)
    }
    @ViewBuilder
    private func stripValue(
        _ index: Int, base: Double, range: ClosedRange<Double>, float: Double
    ) -> some View {
        let value = base * exp2(Double(index) / 3)
        if value >= range.lowerBound, value <= range.upperBound {
            let distance = Double(index) - float
            Text(Readings.duration(value))
                .font(.title3.monospacedDigit())
                .scaleEffect(max(0.7, 1 - abs(distance) * 0.12))
                .opacity(max(0, 1 - abs(distance) * 0.5))
                .offset(x: CGFloat(distance) * 64)
                .rotation3DEffect(
                    .degrees(distance * 18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        }
    }
    @ViewBuilder
    private func strip() -> some View {
        if let base = stripBase, base > 0, let range = studio.limits.time {
            let thirds = thirdRange(base: base, range: range)
            let float = min(Double(thirds.upperBound), max(Double(thirds.lowerBound), stripFloat))
            let centre = min(thirds.upperBound, max(thirds.lowerBound, Int(float.rounded())))
            ZStack {
                ForEach((centre - 3)...(centre + 3), id: \.self) { index in
                    stripValue(index, base: base, range: range, float: float)
                }
            }.accessibilityHidden(true)
        }
    }
    var body: some View {
        let time = studio.controls.time
        let label =
            studio.controls.manual
            ? Readings.duration(time) : studio.readings.shutter.isEmpty ? "Auto" : studio.readings.shutter
        VStack(spacing: 1) {
            Text("SHUTTER SPEED").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                stepper(-1, "Faster", "chevron.left")
                Button {
                    // A long press that just reset to auto also releases as a tap; ignore that tap.
                    if let resetAt, Date().timeIntervalSince(resetAt) < 0.5 { return }
                    studio.setManualExposure(!studio.controls.manual)
                } label: {
                    if stripBase != nil {
                        strip().frame(maxWidth: .infinity, minHeight: 44).clipped()
                    } else {
                        Text(label)
                    }
                }.font(.title3.monospacedDigit())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel(label)
                    .accessibilityHint(
                        """
                        Slide left for faster or right for slower. Tap to toggle manual exposure. \
                        Long press to reset to automatic.
                        """)
                    .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
                    .accessibilityAction(named: Text("Reset to automatic shutter")) {
                        resetToAuto()
                    }
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.45).onEnded { _ in resetToAuto() })
                stepper(1, "Slower", "chevron.right")
            }
        }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 12).updating($dragX) { drag, state, _ in
                    state = drag.translation.width
                }
            )
            .onChange(of: dragX) { previous, current in dragChanged(previous, current) }
            .task(id: settleStamp) {
                guard settle != nil else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                stripBase = nil
                settle = nil
                lastDetent = 0
                stripTarget = 0
            }
            .cameraFeedback(trigger: detent)
            .cameraFeedback(.impact(weight: .medium), trigger: resetStamp)
            .disabled(studio.limits.time == nil || studio.controls.locked || studio.controls.holdExposure)
            .background(.black, in: RoundedRectangle(cornerRadius: 10))
    }
}
private struct CameraDrawer<Content: View>: View {
    let panel: FinderPanel
    let available: CGFloat
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var expanded = false
    @GestureState private var drag = 0.0
    var body: some View {
        let compact: CGFloat = panel == .settings ? 320 : panel == .grading ? 210 : 228
        let limit = max(120, min(available, 540))
        let height = min(limit, expanded ? (panel == .grading ? 316 : limit) : compact)
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 18, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 18)
        VStack(spacing: 0) {
            ZStack {
                Button {
                    expanded.toggle()
                } label: {
                    Capsule().fill(.white.opacity(0.28)).frame(width: 34, height: 4)
                        .frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
                }
                .accessibilityLabel(expanded ? "Collapse panel" : "Expand panel")
                HStack {
                    Spacer()
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 24, height: 24)
                            .background(.white.opacity(0.10), in: Circle())
                    }
                    .accessibilityLabel("Close panel")
                    .padding(.trailing, 10)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8).updating($drag) { value, state, _ in
                    state = value.translation.height
                }.onEnded { value in
                    if value.predictedEndTranslation.height > 65 {
                        dismiss()
                    } else if value.translation.height < -15 {
                        expanded = true
                    }
                })
            if panel == .grading {
                ScrollView { content() }.scrollBounceBehavior(.basedOnSize)
            } else {
                content()
            }
        }
        .frame(height: height, alignment: .top)
        .background(Color(white: 0.08), in: shape)
        .overlay(alignment: .top) {
            shape.stroke(.white.opacity(0.12), lineWidth: 0.5)
        }
        .clipShape(shape)
        .offset(y: max(0, drag))
        .animation(.snappy(duration: 0.24), value: expanded)
        .accessibilityAction(.escape, dismiss)
    }
}
