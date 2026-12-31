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
                                    Color.black.aspectRatio(1, contentMode: .fit).overlay {
                                        PhotoImage(url: shot.developed, pixels: 640).scaledToFill()
                                    }.clipped().overlay(alignment: .bottomLeading) {
                                        if shot.favourite {
                                            Image(systemName: "heart.fill").font(.caption2)
                                                .padding(5).background(.black.opacity(0.45), in: Circle())
                                                .padding(6)
                                        }
                                    }
                                }.accessibilityLabel(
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
                            Text(dayLabel(day)).font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).padding(.vertical, 7)
                                .background(Color(.systemBackground))
                        }
                    }
                }
            }.overlay {
                if studio.shots.isEmpty {
                    ContentUnavailableView(
                        "No photographs", systemImage: "camera",
                        description: Text("Your local captures appear here."))
                } else if visible.isEmpty {
                    ContentUnavailableView(
                        "No favourites", systemImage: "heart",
                        description: Text("Tap the heart on a photo to keep it here."))
                }
            }.navigationTitle("Roll").toolbar {
                if !studio.movies.isEmpty { NavigationLink("Movies") { MovieList(studio: studio) } }
                Button {
                    withAnimation { favourites.toggle() }
                } label: {
                    Label(
                        "Favourites", systemImage: favourites ? "heart.fill" : "heart")
                }.accessibilityAddTraits(favourites ? .isSelected : [])
            }.toolbar {
                ToolbarItem(placement: .bottomBar) {
                    if !visible.isEmpty {
                        Text(
                            visible.count == 1
                                ? "1 \(favourites ? "favourite" : "photo")"
                                : "\(visible.count) \(favourites ? "favourites" : "photos")"
                        ).font(.caption).foregroundStyle(.secondary)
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
    // 0 = full preview, 1 = details open. Driven continuously by the swipe drag.
    @State private var reveal = 0.0
    @State private var details = ""
    @State private var message: String?
    @State private var toast: String?
    @State private var toastToken = 0
    private var url: URL { original ? shot.original : shot.developed }
    private func clampedPan(_ candidate: CGSize, in size: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let fit = min(size.width / imageSize.width, size.height / imageSize.height)
        let effective = zoom * (1 - 0.28 * reveal)
        let maxX = max(0, (imageSize.width * fit * effective - size.width) / 2)
        let maxY = max(0, (imageSize.height * fit * effective - size.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, candidate.width)),
            height: min(maxY, max(-maxY, candidate.height)))
    }
    private func toggleDetails() {
        withAnimation {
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
            ZStack(alignment: .bottom) {
                PhotoImage(url: url, pixels: 2560, onSize: { imageSize = $0 }).scaledToFit()
                    .scaleEffect(zoom * (1 - 0.28 * reveal))
                    .offset(x: pan.width, y: pan.height - 20 * reveal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2).onEnded { tap in
                            if zoom > 1 {
                                withAnimation {
                                    zoom = 1
                                    pan = .zero
                                }
                            } else {
                                withAnimation {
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
                                    // Keep the content under the fingers stationary.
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
                                    withAnimation { pan = .zero }
                                }
                            }
                    )
                    .accessibilityAction(
                        named: Text(showDetails ? "Hide photo information" : "Show photo information")
                    ) { toggleDetails() }
                Capsule().fill(.white).frame(width: 36, height: 5)
                    .opacity(0.55 * max(0, 1 - reveal * 2)).padding(.bottom, 10)
                    .allowsHitTesting(false).accessibilityHidden(true)
                if reveal > 0 || showDetails {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 0) {
                            Spacer()
                            Capsule().fill(.secondary).frame(width: 36, height: 5)
                            Spacer()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shot.date.formatted()).font(.subheadline.weight(.semibold))
                            Text(
                                original
                                    ? shot.capture.profile.family + " · " + shot.capture.profile.name
                                    : shot.edit.profile.family + " · " + shot.edit.profile.name)
                            if shot.capture.profile.id != shot.edit.profile.id {
                                Text(
                                    "Captured · " + shot.capture.profile.family + " · "
                                        + shot.capture.profile.name
                                ).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Text("Edit strength").foregroundStyle(.secondary)
                            Spacer()
                            Text(shot.edit.strength, format: .percent).foregroundStyle(Color.signal)
                                .monospacedDigit()
                        }
                        if !details.isEmpty {
                            Text(details).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        }
                        if let lat = shot.latitude, let lon = shot.longitude {
                            Label(
                                String(format: "%.5f, %.5f", lat, lon),
                                systemImage: "mappin.and.ellipse"
                            ).font(.caption2).foregroundStyle(.secondary)
                        }
                        HStack {
                            Icon("Favourite", shot.favourite ? "heart.fill" : "heart") {
                                toggleFavourite()
                            }.foregroundStyle(shot.favourite ? Color.signal : Color.white)
                            Button(original ? "Show edit" : "Original") { original.toggle() }
                            Spacer()
                            ShareLink(item: url)
                            Menu {
                                Button("Save to Photos") { export(url) }
                                if shot.raw {
                                    Button("Save DNG to Photos") { export(shot.negative) }
                                    ShareLink("Share DNG", item: shot.negative)
                                }
                            } label: {
                                Image(systemName: "square.and.arrow.down").frame(width: 44, height: 44)
                            }
                            Icon("Delete", "trash") { confirm = true }
                        }.padding(.horizontal)
                    }.padding(12).frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .padding(8).offset(y: (1 - reveal) * 240).opacity(reveal)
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
                            let base = showDetails ? 1.0 : 0.0
                            reveal = min(1, max(0, base - Double(value.translation.height) / 180))
                        }
                    }.onEnded { value in
                        panBase = nil
                        guard zoom <= 1.01 else { return }
                        let base = showDetails ? 1.0 : 0.0
                        let projected = base - Double(value.predictedEndTranslation.height) / 180
                        let open = projected > 0.5
                        withAnimation(.snappy(duration: 0.3)) {
                            showDetails = open
                            reveal = open ? 1 : 0
                        }
                    }
            )
            .overlay(alignment: .top) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold)).padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.75), in: Capsule()).padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }.font(.caption)
            .navigationTitle(
                showDetails
                    ? (original ? "Original" : shot.edit.profile.family + " · " + shot.edit.profile.name)
                    : ""
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showDetails { Button("Edit") { editing = true } }
                Button("Save") { export(url) }.accessibilityLabel("Save to Photos")
                Menu {
                    Button {
                        toggleFavourite()
                    } label: {
                        Label(
                            shot.favourite ? "Remove Favourite" : "Favourite",
                            systemImage: shot.favourite ? "heart.slash" : "heart.fill")
                    }
                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        editing = true
                    } label: {
                        Label("Edit", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.accessibilityLabel("More actions")
            }
            .fullScreenCover(isPresented: $editing) { Editor(studio: studio, shot: shot) }
            .task { details = await PhotoLibrary.shared.details(shot) }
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
            }.alert("Roll", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }))
        {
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
