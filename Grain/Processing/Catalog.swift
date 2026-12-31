import Foundation

extension FilterProfile {
    // Percent units. Channel bends act on midtones while preserving endpoints.
    static let builtins: [Self] = {
        var profiles = [Self]()
        var family = "Ricoh"
        
        func add(
            _ name: String,
            _ contrast: Double,
            _ saturation: Double,
            _ warmth: Double,
            _ green: Double,
            _ shadows: Double,
            _ grain: Double,
            _ roll: Double,
            cubeStrength: Double? = nil,
            _ extra: [Parameter: Double] = [:]
        ) {
            var p = FilterProfile(
                id: family + "/" + name,
                family: family,
                name: name,
                values: [:]
            )

            p.cube = FilmCube(rawValue: family)

            let defaultCubeStrength =
                name == "Neutral" ? 0.0 : 0.65

            p[.lut] = min(
                1,
                max(0, cubeStrength ?? defaultCubeStrength)
            )

            p[.contrast] = contrast / 100
            p[.saturation] = saturation / 100
            p[.temperature] = warmth / 100
            p[.green] = green / 100
            p[.shadows] = shadows / 100
            p[.grain] = grain / 100
            p[.rolloff] = roll / 100

            for (key, value) in extra {
                p[key] = value / 100
            }

            profiles.append(p)
        }

        add("Positive Film", 22, 14, 12, 9, -9, 12, 25, [.red: 8, .hue: -4])
        add("Negative Film", 11, -17, 18, -7, 16, 23, 49, [.fade: 19, .blue: 12])
        add("Bleach Bypass", 42, -66, -9, 3, -6, 29, 11, [.vignette: 27])
        add("Retro", 8, -21, 31, 7, 11, 34, 42, [.fade: 34])
        add("Standard", 6, 3, 2, 3, 2, 0, 8)
        add("Monochrome", 16, -100, 0, 0, 5, 19, 20)
        add("High Contrast B&W", 70, -100, 0, 0, -24, 42, 3)
        add("Soft Monotone", -8, -100, 3, 0, 17, 18, 47, [.fade: 13])
        add("Cross Process", 29, 26, -6, 25, -12, 18, 12, [.hue: 24, .red: 18])
        add("Cinema Green", 17, -22, -11, 21, 3, 24, 39, [.black: 9])
        family = "Pentax"
        add("Natural", 6, 5, 12, 8, 6, 4, 27)
        add("Reversal Film", 27, 29, 9, 12, -9, 9, 22)
        add("Vintage Warm", 6, -9, 34, 4, 14, 25, 56, [.fade: 18])
        add("Landscape", 18, 26, 12, 18, 6, 7, 24, [.sharpness: 23])
        add("Muted Nature", 3, -24, 10, 14, 12, 11, 41)
        add("Rich Contrast", 34, 14, 15, 8, -11, 14, 27)
        add("Nostalgic Film", 9, -12, 25, 1, 17, 29, 59, [.bloom: 12])
        add("Classic Monochrome", 25, -100, 2, 0, -2, 27, 36)
        family = "Leica"
        add("Leica Natural", 9, -3, 5, 0, 4, 3, 26)
        add("Leica Classic", 16, -10, 10, -2, 4, 12, 38, [.red: 6])
        add("Leica Vivid", 22, 19, 4, 1, -3, 7, 19)
        add("Leica Monochrome", 24, -100, 0, 0, 4, 14, 23, [.sharpness: 24])
        add("Leica High Contrast", 41, -12, 0, 0, -13, 16, 17)
        add("Leica Soft Contrast", -7, -9, 7, -1, 12, 9, 42)
        add("Leica Warm", 11, 1, 23, 0, 6, 11, 33)
        add("Leica Editorial", 14, -23, 6, -3, 7, 16, 38, [.black: 8])
        family = "Nikon"
        add("Standard", 7, 5, 0, 2, 2, 0, 12)
        add("Neutral", 0, 0, 0, 0, 0, 0, 0)
        add("Vivid", 18, 24, -4, 6, -4, 0, 14)
        add("Portrait", 1, 3, 9, -2, 7, 0, 32, [.red: 5])
        add("Landscape", 15, 18, -6, 12, 3, 0, 16, [.blue: 8])
        add("Flat", -18, -15, 0, 0, 17, 0, 41)
        add("Deep Contrast", 31, 3, -3, 2, -14, 0, 19)
        add("Documentary", 13, -13, -3, 3, 7, 10, 29)
        family = "Fujifilm"
        add("Provia", 12, 9, 3, 5, 1, 8, 19)
        add("Velvia", 32, 42, 4, 14, -12, 14, 18, [.blue: 9])
        add("Astia", 4, 8, 11, -3, 10, 9, 36)
        add("Classic Chrome", 19, -29, -4, 3, 8, 19, 35, [.red: 14, .fade: 12])
        add("Classic Negative", 28, -18, 8, 9, -13, 28, 34, [.hue: -11, .black: 13])
        add("Nostalgic Negative", 12, -12, 29, 2, 12, 24, 54, [.fade: 23])
        add("Acros", 31, -100, 0, 0, 5, 36, 29)
        add("Eterna", -13, -34, -3, 7, 17, 17, 63)
        add("Monochrome", 12, -100, 0, 0, 7, 22, 26)
        family = "Kodak"
        add("Portra 160", 1, -12, 16, -3, 13, 14, 52, [.red: 8])
        add("Portra 400", 9, -6, 21, 1, 12, 26, 48, [.fade: 12])
        add("Portra 800", 17, -9, 25, 0, 9, 44, 42, [.tint: 8])
        add("Gold 200", 16, 15, 35, 8, 4, 28, 36)
        add("Ektar 100", 27, 34, 9, 1, -7, 9, 21, [.red: 13])
        add("Ultramax", 19, 23, 14, 5, 0, 35, 28, [.blue: 11])
        add("Tri-X", 38, -100, 0, 0, -8, 51, 23)
        add("T-Max", 21, -100, 0, 0, 9, 21, 31)
        family = "Canon"
        add("Portrait", 5, 4, 11, -2, 8, 0, 32, [.red: 9])
        add("Faithful", 8, 2, 4, 0, 1, 0, 18)
        family = "Sony"
        add("Clear", 9, 1, -4, 1, 12, 0, 16, [.sharpness: 24])
        add("Deep", 20, 7, -7, 0, 6, 0, 24)
        family = "Creative"
        add("Warm Vintage", 5, -14, 41, 5, 9, 36, 47, [.fade: 28])
        add("Cool Shadows", 15, -8, -21, 1, 14, 13, 21, [.blue: 14])
        add("Golden Hour", 9, 18, 45, 2, 6, 16, 49, [.bloom: 18])
        add("Soft Pastel", -15, -18, 14, -4, 18, 11, 55, [.fade: 22])
        add("Faded Film", -7, -28, 6, 4, 11, 39, 45, [.fade: 53])
        add("Moody Street", 37, -38, -7, 8, -19, 34, 29, [.vignette: 41])
        add("Cinematic Teal", 24, -14, -24, 15, -5, 24, 39, [.hue: 13])
        add("Muted Editorial", 7, -37, 8, -4, 13, 16, 39)
        add("Flash Photography", 21, 8, -8, 0, -12, 20, 6, [.exposure: 24])
        add("Night City", 26, 26, -18, -12, 13, 32, 37, [.bloom: 28])
        add("Dusty Summer", 4, -15, 27, 11, 12, 42, 39, [.fade: 33])
        add("90s Disposable Camera", 32, 21, 22, 13, -9, 63, 12, [.vignette: 51, .bloom: 15])
        assert(
            Set(profiles.map(\.id)).count == profiles.count
                && Set(profiles.map(\.values)).count == profiles.count)
        return profiles
    }()
}
