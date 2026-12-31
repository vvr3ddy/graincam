import AVKit
import SwiftUI

struct PhotoImage: View {
    let url: URL
    let pixels: Int
    var onSize: ((CGSize) -> Void)? = nil
    @State private var image: CGImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable()
            } else if failed {
                Image(systemName: "exclamationmark.triangle")
            } else {
                Color.clear
            }
        }.task(id: url) {
            failed = false
            do {
                let result = try await PhotoLibrary.shared.thumbnail(url, pixels: pixels)
                if !Task.isCancelled {
                    image = result
                    onSize?(CGSize(width: result.width, height: result.height))
                }
            } catch { failed = true }
        }
    }
}
struct Gallery: View {
    @Environment(\.dismiss) private var dismiss
    let studio: Studio
    @State private var favourites = false
    @State private var deleting: Shot?
    @State private var message: String?
    @State private var path: [UUID]
    init(studio: Studio, opening: UUID? = nil) {
        self.studio = studio
        _path = State(initialValue: opening.map { [$0] } ?? [])
    }
    private func dayLabel(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.month(.abbreviated).day().year())
    }
    private func toggleFavourite(_ shot: Shot) {
        Task {
            do { studio.replace(try await PhotoLibrary.shared.favourite(shot)) } catch {
                message = error.localizedDescription
            }
        }
    }
    var body: some View {
        let visible = studio.shots.filter { !favourites || $0.favourite }
        let grouped = Dictionary(grouping: visible) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 118), spacing: 2)], spacing: 2,
                    pinnedViews: [.sectionHeaders]
                ) {
                    ForEach(grouped, id: \.key) { day, shots in
                        Section {
                            ForEach(shots) { shot in
                                NavigationLink(value: shot.id) {
                                    GalleryTile(shot: shot)
                                }
                                .accessibilityLabel(
                                    shot.date.formatted()
                                        + (shot.favourite ? ", favourite" : "")
                                )
                                .contextMenu {
                                    Button {
                                        toggleFavourite(shot)
                                    } label: {
                                        Label(
                                            shot.favourite ? "Remove Favourite" : "Favourite",
                                            systemImage: shot.favourite ? "heart.slash" : "heart.fill")
                                    }
                                    ShareLink(item: shot.developed) {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                    }
                                    Button(role: .destructive) {
                                        deleting = shot
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            GalleryHeader(title: dayLabel(day), count: shots.count)
                        }
                    }
                }
            }.background(Color.black)
                .overlay {
                if studio.shots.isEmpty {
                    ContentUnavailableView(
                        "No photographs", systemImage: "camera",
                        description: Text("Your local captures appear here."))
                } else if visible.isEmpty {
                    ContentUnavailableView(
                        "No favourites", systemImage: "heart",
                        description: Text("Tap the heart on a photo to keep it here."))
                }
            }.navigationTitle("Roll")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            dismiss()
                        } label: {
                            Label("Camera", systemImage: "camera")
                                .labelStyle(.titleAndIcon)
                        }
                        .accessibilityLabel("Back to camera")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !studio.movies.isEmpty { NavigationLink("Movies") { MovieList(studio: studio) } }
                        Button {
                            withAnimation { favourites.toggle() }
                        } label: {
                            Label(
                                "Favourites", systemImage: favourites ? "heart.fill" : "heart")
                                .foregroundStyle(favourites ? Color.signal : .white)
                        }.accessibilityAddTraits(favourites ? .isSelected : [])
                    }
                }.toolbar {
                ToolbarItem(placement: .bottomBar) {
                    if !visible.isEmpty {
                        Text(
                            visible.count == 1
                                ? "1 \(favourites ? "favourite" : "photo")"
                                : "\(visible.count) \(favourites ? "favourites" : "photos")"
                        ).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }.navigationDestination(for: UUID.self) { id in
                if let shot = studio.shots.first(where: { $0.id == id }) {
                    Viewer(studio: studio, shot: shot)
                }
            }
            .confirmationDialog(
                "Delete local original and edits? Photos copies are kept.",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { shot in
                Button("Delete from Roll", role: .destructive) {
                    Task {
                        do {
                            try await PhotoLibrary.shared.delete(shot)
                            studio.shots.removeAll { $0.id == shot.id }
                        } catch { message = error.localizedDescription }
                    }
                }
            }.alert(
                "Roll",
                isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .tint(.white)
    }
}
private struct GalleryTile: View {
    let shot: Shot
    var body: some View {
        Color.black.aspectRatio(1, contentMode: .fit)
            .overlay {
                PhotoImage(url: shot.developed, pixels: 640).scaledToFill()
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if shot.favourite {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.signal)
                        .padding(5)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(6)
                }
            }
    }
}

private struct GalleryHeader: View {
    let title: String
    let count: Int
    var body: some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
            Text(count == 1 ? "1 photo" : "\(count) photos")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)
        }
    }
}

struct Viewer: View {
    @Environment(\.dismiss) var dismiss
    let studio: Studio
    let shot: Shot
    @State private var editing = false
    @State private var zoom = 1.0
    @State private var pinchBase: Double?
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize?
    @State private var imageSize: CGSize = .zero
    @State private var original = false
    @State private var confirm = false
    @State private var showDetails = false
    // 0 = full preview, 1 = inspector open. Driven continuously by the swipe drag.
    @State private var reveal = 0.0
    @State private var inspectorHeight: CGFloat = 152
    @State private var metadata = ShotMetadata()
    @State private var message: String?
    @State private var toast: String?
    @State private var toastToken = 0
    private var url: URL { original ? shot.original : shot.developed }
    private var formatLabel: String {
        let base = shot.originalName.lowercased().hasSuffix(".heic") ? "HEIC" : "JPEG"
        return shot.raw ? "DNG + \(base)" : base
    }
    private func clampedPan(_ candidate: CGSize, in size: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let fit = min(size.width / imageSize.width, size.height / imageSize.height)
        let sheetScale = max(0.5, 1 - Double(inspectorHeight) / max(1, Double(size.height)))
        let effective = zoom * (1 - (1 - sheetScale) * reveal)
        let maxX = max(0, (imageSize.width * fit * effective - size.width) / 2)
        let maxY = max(0, (imageSize.height * fit * effective - size.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, candidate.width)),
            height: min(maxY, max(-maxY, candidate.height)))
    }
    private func toggleDetails() {
        withAnimation(.snappy(duration: 0.28)) {
            showDetails.toggle()
            reveal = showDetails ? 1 : 0
        }
    }
    private func toggleFavourite() {
        Task {
            do { studio.replace(try await PhotoLibrary.shared.favourite(shot)) } catch {
                message = error.localizedDescription
            }
        }
    }
    var body: some View {
        GeometryReader { geometry in
            let height = max(1, geometry.size.height)
            let targetScale = max(0.5, Double(height - inspectorHeight) / Double(height))
            let photoScale = zoom * (1 - (1 - targetScale) * reveal)
            let photoOffsetY = pan.height - (inspectorHeight * 0.5) * reveal
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                PhotoImage(url: url, pixels: 2560, onSize: { imageSize = $0 }).scaledToFit()
                    .scaleEffect(photoScale)
                    .offset(x: pan.width, y: photoOffsetY)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2).onEnded { tap in
                            if zoom > 1 {
                                withAnimation(.snappy(duration: 0.24)) {
                                    zoom = 1
                                    pan = .zero
                                }
                            } else {
                                withAnimation(.snappy(duration: 0.24)) {
                                    showDetails = false
                                    reveal = 0
                                    zoom = 2
                                    pan = clampedPan(
                                        CGSize(
                                            width: -(tap.location.x - geometry.size.width / 2) * 2,
                                            height: -(tap.location.y - geometry.size.height / 2) * 2),
                                        in: geometry.size)
                                }
                            }
                        })
                    .simultaneousGesture(
                        SpatialTapGesture(count: 1).onEnded { _ in
                            if zoom <= 1.01 { toggleDetails() }
                        })
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in
                                if pinchBase == nil { pinchBase = zoom }
                                let oldZoom = zoom
                                zoom = min(
                                    4, max(1, (pinchBase ?? zoom) * Double(value.magnification)))
                                if oldZoom > 0, zoom != oldZoom {
                                    let ratio = CGFloat(zoom / oldZoom)
                                    let fx = value.startLocation.x - geometry.size.width / 2
                                    let fy = value.startLocation.y - geometry.size.height / 2
                                    pan = clampedPan(
                                        CGSize(
                                            width: fx - (fx - pan.width) * ratio,
                                            height: fy - (fy - pan.height) * ratio),
                                        in: geometry.size)
                                }
                            }.onEnded { _ in
                                pinchBase = nil
                                if zoom <= 1 {
                                    withAnimation(.snappy(duration: 0.24)) { pan = .zero }
                                }
                            }
                    )
                    .accessibilityAction(
                        named: Text(showDetails ? "Hide photo information" : "Show photo information")
                    ) { toggleDetails() }
                // Quiet swipe-up cue when inspector is closed.
                Capsule().fill(.white.opacity(0.45)).frame(width: 34, height: 4)
                    .opacity(max(0, 1 - reveal * 2.5))
                    .padding(.bottom, 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if reveal > 0.001 || showDetails {
                    PhotoInspector(
                        shot: shot,
                        metadata: metadata,
                        formatLabel: formatLabel,
                        original: $original,
                        onSave: { export(url) },
                        onSaveDNG: { export(shot.negative) },
                        onDelete: { confirm = true }
                    )
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        inspectorHeight = $0
                    }
                    .offset(y: (1 - reveal) * inspectorHeight)
                    .opacity(min(1, reveal * 1.4))
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if zoom > 1.01 {
                            if panBase == nil { panBase = pan }
                            pan = clampedPan(
                                CGSize(
                                    width: (panBase?.width ?? 0) + value.translation.width,
                                    height: (panBase?.height ?? 0) + value.translation.height),
                                in: geometry.size)
                        } else {
                            let dragDistance = max(120, inspectorHeight)
                            let base = showDetails ? 1.0 : 0.0
                            reveal = min(1, max(0, base - Double(value.translation.height) / Double(dragDistance)))
                        }
                    }.onEnded { value in
                        panBase = nil
                        guard zoom <= 1.01 else { return }
                        let dragDistance = max(120, inspectorHeight)
                        let base = showDetails ? 1.0 : 0.0
                        let projected =
                            base - Double(value.predictedEndTranslation.height) / Double(dragDistance)
                        let open = projected > 0.45
                        withAnimation(.snappy(duration: 0.28)) {
                            showDetails = open
                            reveal = open ? 1 : 0
                        }
                    }
            )
            .overlay(alignment: .top) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.78), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .background(Color.black)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    toggleFavourite()
                } label: {
                    Image(systemName: shot.favourite ? "heart.fill" : "heart")
                        .foregroundStyle(shot.favourite ? Color.signal : .white)
                }
                .accessibilityLabel(shot.favourite ? "Remove favourite" : "Favourite")
                Button("Edit") { editing = true }
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share")
                Menu {
                    Button {
                        export(url)
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    if shot.raw {
                        Button {
                            export(shot.negative)
                        } label: {
                            Label("Save DNG to Photos", systemImage: "raw")
                        }
                        ShareLink(item: shot.negative) {
                            Label("Share DNG", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { original.toggle() }
                    } label: {
                        Label(
                            original ? "Show Edited" : "Show Original",
                            systemImage: "circle.lefthalf.filled")
                    }
                    Divider()
                    Button(role: .destructive) {
                        confirm = true
                    } label: {
                        Label("Delete from Roll", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More actions")
            }
        }
        .fullScreenCover(isPresented: $editing) { Editor(studio: studio, shot: shot) }
        .task { metadata = await PhotoLibrary.shared.metadata(shot) }
        .confirmationDialog(
            "Delete local original and edits? Photos copies are kept.", isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Delete from Roll", role: .destructive) {
                Task {
                    do {
                        try await PhotoLibrary.shared.delete(shot)
                        dismiss()
                        studio.shots.removeAll { $0.id == shot.id }
                    } catch { message = error.localizedDescription }
                }
            }
        }
        .alert("Roll", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }
    func export(_ url: URL) {
        Task {
            do {
                try await PhotoLibrary.shared.export([url])
                toastToken += 1
                let token = toastToken
                withAnimation(.snappy) { toast = "Saved to Photos" }
                try? await Task.sleep(for: .seconds(1.6))
                if toastToken == token {
                    withAnimation(.snappy) { toast = nil }
                }
            } catch { message = error.localizedDescription }
        }
    }
}

/// Sculpted darkroom inspector docked to the bottom edge of the viewer.
/// Designed for landscape width: header + compare pill, horizontal metadata
/// strip with tabular numerals, and quiet file actions.
private struct PhotoInspector: View {
    let shot: Shot
    let metadata: ShotMetadata
    let formatLabel: String
    @Binding var original: Bool
    let onSave: () -> Void
    let onSaveDNG: () -> Void
    let onDelete: () -> Void

    private var activeProfile: FilterProfile { original ? shot.capture.profile : shot.edit.profile }

    private var metadataItems: [(label: String, value: String)] {
        var items = [(label: String, value: String)]()
        if let iso = metadata.iso { items.append(("ISO", iso)) }
        if let shutter = metadata.shutter { items.append(("SHUTTER", shutter)) }
        if let aperture = metadata.aperture { items.append(("APERTURE", aperture)) }
        if let focal = metadata.focal { items.append(("FOCAL", focal)) }
        if !original {
            items.append(("STRENGTH", shot.edit.strength.formatted(.percent.precision(.fractionLength(0)))))
        }
        items.append(("FORMAT", formatLabel))
        if let dimensions = metadata.dimensions { items.append(("SIZE", dimensions)) }
        if let lat = shot.latitude, let lon = shot.longitude {
            items.append(("LOCATION", String(format: "%.4f, %.4f", lat, lon)))
        }
        return items
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 20, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 20)
        VStack(alignment: .leading, spacing: 12) {
            // Grabber
            HStack {
                Spacer()
                Capsule().fill(.white.opacity(0.28)).frame(width: 34, height: 4)
                Spacer()
            }
            .padding(.top, -2)

            // Header: Film profile + date + Edited/Original toggle
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(activeProfile.name)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(activeProfile.family)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Text(shot.date.formatted(date: .abbreviated, time: .shortened))
                        if shot.capture.profile.id != shot.edit.profile.id {
                            Text("·")
                            Text("Captured \(shot.capture.profile.name)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                compareToggle
            }

            Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)

            // Metadata strip + quiet contextual actions
            HStack(alignment: .center, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        let items = metadataItems
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            if index > 0 {
                                Rectangle()
                                    .fill(.white.opacity(0.1))
                                    .frame(width: 0.5, height: 24)
                                    .padding(.horizontal, 14)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(.white.opacity(0.48))
                                Text(item.value)
                                    .font(.footnote.weight(.medium).monospacedDigit())
                                    .foregroundStyle(
                                        item.label == "STRENGTH" && shot.edit.strength < 0.999
                                            ? Color.signal : .white
                                    )
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button(action: onSave) {
                        Label("Save", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(.white.opacity(0.12), in: Capsule())
                    }
                    if shot.raw {
                        Button(action: onSaveDNG) {
                            Text("DNG")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                    }
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("Delete from Roll")
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.08), in: shape)
        .overlay(alignment: .top) {
            shape.stroke(.white.opacity(0.12), lineWidth: 0.5)
        }
    }

    private var compareToggle: some View {
        HStack(spacing: 2) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { original = false }
            } label: {
                Text("Edited")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(!original ? .black : .white.opacity(0.68))
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(!original ? .white : .clear, in: Capsule())
            }
            Button {
                withAnimation(.snappy(duration: 0.2)) { original = true }
            } label: {
                Text("Original")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(original ? .black : .white.opacity(0.68))
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(original ? .white : .clear, in: Capsule())
            }
        }
        .padding(2)
        .background(.white.opacity(0.10), in: Capsule())
        .fixedSize()
    }
}

private struct MovieList: View {
    let studio: Studio
    @State private var message: String?
    @State private var deleting: URL?
    var body: some View {
        List(studio.movies, id: \.self) { url in
            NavigationLink {
                MoviePlayer(url: url)
                    .toolbar {
                        ShareLink(item: url)
                        Button("Save to Photos") {
                            Task {
                                do {
                                    try await PhotoLibrary.shared.export([url])
                                    message = "Copy saved to Photos."
                                } catch { message = error.localizedDescription }
                            }
                        }
                    }.alert(
                        "Movie",
                        isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
                    ) {
                        Button("Close") {}
                    } message: {
                        Text(message ?? "")
                    }
            } label: {
                MovieRow(url: url)
            }.swipeActions {
                Button("Delete", role: .destructive) { deleting = url }
            }
        }.navigationTitle("Movies")
            .confirmationDialog(
                "Delete local movie?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { url in
                Button("Delete", role: .destructive) {
                    do {
                        try FileManager.default.removeItem(at: url)
                        studio.movies.removeAll { $0 == url }
                    } catch { message = error.localizedDescription }
                }
            }
    }
}

private struct MovieRow: View {
    let url: URL
    @State private var image: CGImage?
    @State private var duration: String?
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.black
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
            }.frame(width: 72, height: 54).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)?.formatted()
                        ?? "Movie")
                if let duration {
                    Text(duration).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
        }.task(id: url) {
            let loaded = await Task.detached(priority: .utility) { () -> (CGImage?, String?) in
                let asset = AVURLAsset(url: url)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                let frame = try? await generator.image(
                    at: CMTime(seconds: 1, preferredTimescale: 600)
                ).image
                let seconds = (try? await asset.load(.duration).seconds) ?? 0
                let label =
                    seconds.isFinite && seconds > 0
                    ? String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) : nil
                return (frame, label)
            }.value
            guard !Task.isCancelled else { return }
            image = loaded.0
            duration = loaded.1
        }
    }
}

private struct MoviePlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).onAppear {
            player = AVPlayer(url: url)
            player?.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
