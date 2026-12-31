import CoreImage
import ImageIO
import Photos
import UniformTypeIdentifiers

struct ShotMetadata: Sendable, Equatable {
    var iso: String?
    var shutter: String?
    var aperture: String?
    var focal: String?
    var dimensions: String?
}

struct Shot: Identifiable, Codable, Hashable {
    let id: UUID
    let date: Date
    let originalName: String
    let capture: ColourGradeConfiguration
    var edit: ColourGradeConfiguration
    var favourite = false
    var revision = UUID()
    var raw = false
    var latitude: Double?
    var longitude: Double?
    var folder: URL { PhotoLibrary.root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    var original: URL { folder.appending(path: originalName) }
    var developed: URL { folder.appending(path: revision.uuidString + ".jpg") }
    var negative: URL { folder.appending(path: "negative.dng") }
    var manifest: URL { folder.appending(path: "shot.json") }
}
enum LibraryFailure: LocalizedError {
    case unreadable, export, permission, conflict
    var errorDescription: String? {
        switch self {
        case .unreadable: "Unable to decode this photograph."
        case .export: "Unable to encode the processed photograph. Check available storage."
        case .permission: "Allow Photos add access in Settings to save a copy."
        case .conflict: "This photograph changed. Reopen it before saving."
        }
    }
}

/// The manifest is the commit point. Readers never see a partially encoded edit.
actor PhotoLibrary {
    static let shared = PhotoLibrary()
    static let root = URL.applicationSupportDirectory.appending(path: "Roll", directoryHint: .isDirectory)
    private func read(_ url: URL) throws -> Shot {
        try JSONDecoder().decode(Shot.self, from: Data(contentsOf: url))
    }
    func movieFiles() throws -> [URL] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: .documentsDirectory, includingPropertiesForKeys: [.creationDateKey])
        return urls.filter { $0.pathExtension == "mov" }.sorted {
            ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
                > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
    }
    func list() throws -> [Shot] {
        let files = FileManager.default
        try files.createDirectory(at: Self.root, withIntermediateDirectories: true)
        return try files.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil).compactMap {
            folder in
            let url = folder.appending(path: "shot.json")
            guard files.fileExists(atPath: url.path) else { return nil }
            return try read(url)
        }.sorted { $0.date > $1.date }
    }
    func capture(
        _ data: Data, recipe: ColourGradeConfiguration, raw: Data? = nil, latitude: Double? = nil,
        longitude: Double? = nil
    ) throws -> Shot {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw LibraryFailure.unreadable
        }
        let heic = CGImageSourceGetType(source) == UTType.heic.identifier as CFString
        let shot = Shot(
            id: UUID(), date: Date(), originalName: heic ? "original.heic" : "original.jpg", capture: recipe,
            edit: recipe, raw: raw != nil, latitude: latitude, longitude: longitude)
        try FileManager.default.createDirectory(at: shot.folder, withIntermediateDirectories: true)
        try data.write(to: shot.original, options: .atomic)
        try raw?.write(to: shot.negative, options: .atomic)
        try persist(shot)
        return shot
    }
    private func persist(_ shot: Shot) throws {
        try JSONEncoder().encode(shot).write(to: shot.manifest, options: .atomic)
    }
    func commit(_ shot: Shot, recipe: ColourGradeConfiguration) throws -> Shot {
        var current = try read(shot.manifest)
        guard current.revision == shot.revision else { throw LibraryFailure.conflict }
        current.revision = UUID()
        current.edit = recipe
        try develop(current)
        try persist(current)
        try? FileManager.default.removeItem(at: shot.developed)
        return current
    }
    func favourite(_ shot: Shot) throws -> Shot {
        var current = try read(shot.manifest)
        current.favourite.toggle()
        try persist(current)
        return current
    }
    func delete(_ shot: Shot) throws { try FileManager.default.removeItem(at: shot.folder) }
    private var thumbnails = [String: CGImage]()
    func thumbnail(_ url: URL, pixels: Int) throws -> CGImage {
        try Task.checkCancellation()
        let key = url.path + "#" + String(pixels)
        if let cached = thumbnails[key] { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixels,
                ] as CFDictionary)
        else { throw LibraryFailure.unreadable }
        if thumbnails.count > 300 { thumbnails.removeAll() }
        thumbnails[key] = image
        return image
    }
    func develop(_ shot: Shot) throws {
        if FileManager.default.fileExists(atPath: shot.developed.path) { return }
        guard let source = CIImage(contentsOf: shot.original, options: [.applyOrientationProperty: true])
        else { throw LibraryFailure.unreadable }
        var base = source
        if shot.edit.portrait,
            let mask = CIImage(
                contentsOf: shot.original,
                options: [.auxiliaryPortraitEffectsMatte: true, .applyOrientationProperty: true])
        {
            let aligned = mask.transformed(
                by: .init(
                    scaleX: source.extent.width / mask.extent.width,
                    y: source.extent.height / mask.extent.height))
            let blur = source.clampedToExtent().applyingGaussianBlur(sigma: source.extent.width / 250)
            base = source.applyingFilter(
                "CIBlendWithMask",
                parameters: [kCIInputMaskImageKey: aligned, kCIInputBackgroundImageKey: blur]
            ).cropped(to: source.extent)
        }
        guard let output = Engine.render(base, shot.edit) else { throw LibraryFailure.export }
        guard
            let bitmap = Engine.context.createCGImage(
                output, from: output.extent, format: .RGBA8, colorSpace: Engine.space)
        else { throw LibraryFailure.export }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw LibraryFailure.export }
        var properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.97, kCGImagePropertyOrientation: 1,
        ]
        if let latitude = shot.latitude, let longitude = shot.longitude {
            properties[kCGImagePropertyGPSDictionary] = Camera.gps(latitude, longitude)
        }
        if let exif = source.properties[kCGImagePropertyExifDictionary as String] {
            properties[kCGImagePropertyExifDictionary] = exif
        }
        CGImageDestinationAddImage(destination, bitmap, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw LibraryFailure.export }
        try (data as Data).write(to: shot.developed, options: .atomic)
    }
    func metadata(_ shot: Shot) -> ShotMetadata {
        guard let source = CGImageSourceCreateWithURL(shot.original as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return ShotMetadata() }
        var meta = ShotMetadata()
        if let width = props[kCGImagePropertyPixelWidth as String] as? Int,
            let height = props[kCGImagePropertyPixelHeight as String] as? Int
        {
            meta.dimensions = "\(width) × \(height)"
        }
        if let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            if let iso = (exif["ISOSpeedRatings"] as? [NSNumber])?.first { meta.iso = "\(iso)" }
            if let duration = exif["ExposureTime"] as? Double, duration > 0 {
                meta.shutter =
                    duration < 1
                    ? String(format: "1/%.0f s", 1 / duration)
                    : String(format: "%.1f s", duration)
            }
            if let fNumber = exif["FNumber"] as? Double, fNumber > 0 {
                meta.aperture = String(format: "ƒ/%.1f", fNumber)
            }
            if let focal = exif["FocalLength"] as? Double, focal > 0 {
                meta.focal = String(format: "%.0f mm", focal)
            }
        }
        return meta
    }
    func details(_ shot: Shot) -> String {
        guard let source = CGImageSourceCreateWithURL(shot.original as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        else { return "" }
        var fields = [String]()
        if let iso = (exif["ISOSpeedRatings"] as? [NSNumber])?.first { fields.append("ISO \(iso)") }
        if let duration = exif["ExposureTime"] as? Double, duration > 0 {
            fields.append(String(format: "1/%.0f s", 1 / duration))
        }
        if let focal = exif["FocalLength"] as? Double { fields.append(String(format: "%.1f mm", focal)) }
        return fields.joined(separator: "    ")
    }
    func export(_ urls: [URL]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw LibraryFailure.permission }
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(
                    with: url.pathExtension == "mov" ? .video : .photo, fileURL: url, options: nil)
            }
        }
    }
}
