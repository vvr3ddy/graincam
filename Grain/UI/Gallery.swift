import AVKit
import SwiftUI

struct PhotoImage: View {
    let url: URL
    let pixels: Int
    @State private var image: CGImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable()
            } else if failed {
                Image(systemName: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }.task(id: url) {
            failed = false
            do {
                let result = try await PhotoLibrary.shared.thumbnail(url, pixels: pixels)
                if !Task.isCancelled { image = result }
            } catch { failed = true }
        }
    }
}
struct Gallery: View {
    let studio: Studio
    @State private var favourites = false
    @State private var path: [UUID]
    init(studio: Studio, opening: UUID? = nil) {
        self.studio = studio
        _path = State(initialValue: opening.map { [$0] } ?? [])
    }
    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2)
                {
                    ForEach(studio.shots.filter { !favourites || $0.favourite }) { shot in
                        NavigationLink(value: shot.id) {
                            Color.black.aspectRatio(1, contentMode: .fit).overlay {
                                PhotoImage(url: shot.developed, pixels: 420).scaledToFill()
                            }.clipped().overlay(alignment: .bottomLeading) {
                                if shot.favourite { Image(systemName: "heart.fill").padding(6) }
                            }
                        }.accessibilityLabel(shot.date.formatted())
                    }
                }
            }.overlay {
                if studio.shots.isEmpty {
                    ContentUnavailableView(
                        "No photographs", systemImage: "camera",
                        description: Text("Your local captures appear here."))
                }
            }.navigationTitle("Roll").toolbar {
                if !studio.movies.isEmpty { NavigationLink("Movies") { MovieList(studio: studio) } }
                Icon("Favourites", favourites ? "heart.fill" : "heart") { favourites.toggle() }
            }.navigationDestination(for: UUID.self) { id in
                if let shot = studio.shots.first(where: { $0.id == id }) {
                    Viewer(studio: studio, shot: shot)
                }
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
    @State private var original = false
    @State private var confirm = false
    @State private var showDetails = false
    // 0 = full preview, 1 = details open. Driven continuously by the swipe drag.
    @State private var reveal = 0.0
    @State private var details = ""
    @State private var message: String?
    private var url: URL { original ? shot.original : shot.developed }
    var body: some View {
        ZStack(alignment: .bottom) {
            PhotoImage(url: url, pixels: 2560).scaledToFit()
                .scaleEffect(zoom * (1 - 0.28 * reveal)).offset(y: -20 * reveal)
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                .onTapGesture(count: 2) { withAnimation { zoom = zoom == 1 ? 2 : 1 } }
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchBase == nil { pinchBase = zoom }
                            zoom = min(
                                4, max(1, (pinchBase ?? zoom) * Double(value.magnification)))
                        }.onEnded { _ in pinchBase = nil }
                )
                .accessibilityAction(
                    named: Text(showDetails ? "Hide photo information" : "Show photo information")
                ) {
                    withAnimation {
                        showDetails.toggle()
                        reveal = showDetails ? 1 : 0
                    }
                }
            if reveal > 0 || showDetails {
                VStack(spacing: 6) {
                    Text(shot.date.formatted())
                    Text(details).monospacedDigit()
                    Text(shot.edit.strength, format: .percent).foregroundStyle(Color.signal)
                    Text(
                        "Captured · " + shot.capture.profile.family + " · " + shot.capture.profile.name)
                    if let lat = shot.latitude, let lon = shot.longitude {
                        Text(String(format: "%.5f, %.5f", lat, lon))
                    }
                    HStack {
                        Icon("Favourite", shot.favourite ? "heart.fill" : "heart") {
                            Task {
                                do { studio.replace(try await PhotoLibrary.shared.favourite(shot)) } catch {
                                    message = error.localizedDescription
                                }
                            }
                        }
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
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        let base = showDetails ? 1.0 : 0.0
                        reveal = min(1, max(0, base - Double(value.translation.height) / 180))
                    }.onEnded { value in
                        let base = showDetails ? 1.0 : 0.0
                        let projected = base - Double(value.predictedEndTranslation.height) / 180
                        let open = projected > 0.5
                        withAnimation(.snappy(duration: 0.3)) {
                            showDetails = open
                            reveal = open ? 1 : 0
                        }
                    }
            )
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
                message = "Saved a copy to Photos."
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
                Label(
                    (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)?.formatted()
                        ?? "Movie", systemImage: "film")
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
