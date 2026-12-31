import Foundation

extension FilterProfile {

    // MARK: - Built-in Profile Catalog

    // All numerical recipe values use percentage units.
    // Values are divided by 100 before being stored.
    //
    // These profiles are photographic interpretations of the
    // referenced camera rendering and film-stock characteristics.

    static let builtins: [Self] = {

        var profiles = [Self]()
        var family = "Ricoh"

        // MARK: Profile Builder

        func add(
            _ name: String,
            _ contrast: Double,
            _ saturation: Double,
            _ warmth: Double,
            _ green: Double,
            _ shadows: Double,
            _ grain: Double,
            _ roll: Double,
            extra: [Parameter: Double] = [:],
            cubeStrength: Double? = nil
        ) {

            var profile = FilterProfile(
                id: family + "/" + name,
                family: family,
                name: name,
                values: [:]
            )

            profile.cube = FilmCube(rawValue: family)

            let defaultCubeStrength =
                name == "Neutral" ? 0.0 : 0.15

            profile[.lut] = min(
                1,
                max(0, cubeStrength ?? defaultCubeStrength)
            )

            profile[.contrast] = contrast / 100
            profile[.saturation] = saturation / 100
            profile[.temperature] = warmth / 100
            profile[.green] = green / 100
            profile[.shadows] = shadows / 100
            profile[.grain] = grain / 100
            profile[.rolloff] = roll / 100

            for (parameter, value) in extra {
                profile[parameter] = value / 100
            }

            profiles.append(profile)
        }

        // =====================================================
        // RICOH
        // GR-inspired Image Control
        // =====================================================

        family = "Ricoh"

        add(
            "Positive Film",
            24, 19, 5, 5, -8, 5, 24,
            extra: [.red: 5, .hue: -3],
            cubeStrength: 0.30
        )

        add(
            "Negative Film",
            9, -13, 9, -3, 12, 15, 42,
            extra: [.fade: 12, .blue: 5],
            cubeStrength: 0.25
        )

        add(
            "Bleach Bypass",
            43, -55, -5, 1, -10, 12, 13,
            extra: [.vignette: 12],
            cubeStrength: 0.20
        )

        add(
            "Retro",
            12, -18, 16, 4, 10, 19, 39,
            extra: [.fade: 22],
            cubeStrength: 0.20
        )

        add(
            "Standard",
            5, 2, 0, 0, 2, 0, 10,
            cubeStrength: 0.15
        )

        add(
            "Black & White",
            17, -100, 0, 0, 4, 10, 22,
            cubeStrength: 0
        )

        add(
            "Hi-Contrast B&W",
            48, -100, 0, 0, -15, 28, 8,
            cubeStrength: 0
        )

        add(
            "Soft Monotone",
            -8, -100, 0, 0, 15, 12, 43,
            extra: [.fade: 10],
            cubeStrength: 0
        )

        add(
            "Cross Process",
            29, 20, -4, 12, -8, 12, 18,
            extra: [.hue: 14, .red: 10],
            cubeStrength: 0.15
        )

        add(
            "Cinema Green",
            17, -20, -8, 15, 4, 14, 35,
            extra: [.black: 5],
            cubeStrength: 0.15
        )

        // =====================================================
        // PENTAX
        // Custom Image-inspired Rendering
        // =====================================================

        family = "Pentax"

        add(
            "Natural",
            5, 1, 1, 0, 4, 0, 15,
            cubeStrength: 0.15
        )

        add(
            "Reversal Film",
            30, 16, 0, 1, -13, 3, 15,
            cubeStrength: 0.20
        )

        add(
            "Bleach Bypass",
            39, -48, -3, 7, -15, 12, 12,
            cubeStrength: 0.20
        )

        add(
            "Bright",
            13, 10, 2, 1, 2, 0, 15,
            cubeStrength: 0.15
        )

        add(
            "Muted",
            0, -18, 0, 0, 10, 3, 35,
            cubeStrength: 0.15
        )

        add(
            "Landscape",
            16, 18, 1, 5, 2, 2, 17,
            extra: [.sharpness: 15],
            cubeStrength: 0.15
        )

        add(
            "Portrait",
            2, -4, 5, -2, 9, 2, 32,
            extra: [.red: 3],
            cubeStrength: 0.10
        )

        add(
            "Monochrome",
            20, -100, 0, 0, 2, 13, 25,
            cubeStrength: 0
        )

        add(
            "Nostalgic",
            8, -12, 17, 1, 12, 18, 45,
            extra: [.fade: 12],
            cubeStrength: 0.15
        )

        // =====================================================
        // LEICA
        // Natural, Vivid and Monochrome-inspired Rendering
        // =====================================================

        family = "Leica"

        add(
            "Standard",
            7, 0, 0, 0, 3, 0, 15,
            cubeStrength: 0.10
        )

        add(
            "Natural",
            3, -8, 1, 0, 6, 0, 28,
            cubeStrength: 0.10
        )

        add(
            "Vivid",
            19, 17, 1, 0, -3, 0, 15,
            cubeStrength: 0.15
        )

        add(
            "Classic",
            16, -8, 5, -1, 5, 7, 32,
            extra: [.red: 3],
            cubeStrength: 0.10
        )

        add(
            "Editorial",
            14, -18, 2, -2, 8, 8, 35,
            extra: [.black: 5],
            cubeStrength: 0.10
        )

        add(
            "Warm",
            10, -1, 15, 0, 5, 5, 30,
            cubeStrength: 0.10
        )

        add(
            "Soft Contrast",
            -7, -8, 3, 0, 12, 5, 42,
            cubeStrength: 0.10
        )

        add(
            "High Contrast",
            34, -8, 0, 0, -12, 7, 16,
            cubeStrength: 0.10
        )

        add(
            "Monochrome Natural",
            12, -100, 0, 0, 8, 4, 30,
            cubeStrength: 0
        )

        add(
            "Monochrome High Contrast",
            42, -100, 0, 0, -15, 7, 10,
            cubeStrength: 0
        )

        // =====================================================
        // NIKON
        // Picture Control-inspired Rendering
        // =====================================================

        family = "Nikon"

        add(
            "Standard",
            8, 5, 0, 0, 1, 0, 12,
            cubeStrength: 0.10
        )

        add(
            "Neutral",
            0, -2, 0, 0, 3, 0, 35,
            cubeStrength: 0
        )

        add(
            "Vivid",
            18, 23, 0, 1, -4, 0, 13,
            cubeStrength: 0.10
        )

        add(
            "Portrait",
            0, -3, 3, 0, 8, 0, 30,
            extra: [.red: 3],
            cubeStrength: 0.05
        )

        add(
            "Landscape",
            16, 17, 0, 4, -2, 0, 15,
            extra: [.blue: 4],
            cubeStrength: 0.10
        )

        add(
            "Flat",
            -15, -12, 0, 0, 14, 0, 45,
            cubeStrength: 0
        )

        add(
            "Deep Tone Monochrome",
            25, -100, 0, 0, -12, 3, 15,
            cubeStrength: 0
        )

        add(
            "Documentary",
            12, -8, -1, 1, 7, 3, 28,
            cubeStrength: 0.10
        )

        add(
            "Rich Contrast",
            25, 8, -1, 1, -10, 0, 17,
            cubeStrength: 0.10
        )

        // =====================================================
        // FUJIFILM
        // Film Simulation-inspired Rendering
        // =====================================================

        family = "Fujifilm"

        add(
            "Provia",
            10, 8, 0, 0, 1, 2, 17,
            cubeStrength: 0.10
        )

        add(
            "Velvia",
            28, 38, 0, 3, -9, 3, 14,
            extra: [.blue: 5],
            cubeStrength: 0.15
        )

        add(
            "Astia",
            2, 7, 2, -1, 8, 2, 30,
            cubeStrength: 0.10
        )

        add(
            "Classic Chrome",
            18, -24, -1, 0, 9, 3, 35,
            extra: [.red: -5, .fade: 8],
            cubeStrength: 0.15
        )

        add(
            "Classic Negative",
            25, -12, 5, 5, -10, 8, 32,
            extra: [.hue: -8, .black: 8],
            cubeStrength: 0.15
        )

        add(
            "Nostalgic Negative",
            10, -9, 18, 1, 12, 7, 45,
            extra: [.fade: 13],
            cubeStrength: 0.15
        )

        add(
            "Pro Neg Hi",
            13, -5, 0, 0, 3, 0, 25,
            cubeStrength: 0.10
        )

        add(
            "Pro Neg Std",
            -3, -13, 1, 0, 10, 0, 39,
            cubeStrength: 0.05
        )

        add(
            "Eterna",
            -12, -28, -1, 1, 16, 4, 57,
            cubeStrength: 0.10
        )

        add(
            "Eterna Bleach Bypass",
            35, -53, -3, 0, -8, 5, 15,
            cubeStrength: 0.10
        )

        add(
            "Acros",
            24, -100, 0, 0, 3, 17, 25,
            cubeStrength: 0
        )

        add(
            "Acros + Yellow",
            25, -100, 2, 0, 3, 17, 24,
            extra: [.red: 3],
            cubeStrength: 0
        )

        add(
            "Acros + Red",
            31, -100, 0, 0, -3, 18, 18,
            extra: [.red: 8],
            cubeStrength: 0
        )

        add(
            "Monochrome",
            13, -100, 0, 0, 6, 10, 27,
            cubeStrength: 0
        )

        // =====================================================
        // KODAK
        // Film Stock-inspired Rendering
        // =====================================================

        family = "Kodak"

        add(
            "Portra 160",
            0, -9, 5, -1, 10, 5, 43,
            extra: [.red: 3],
            cubeStrength: 0.10
        )

        add(
            "Portra 400",
            5, -5, 7, 0, 9, 9, 40,
            extra: [.fade: 5],
            cubeStrength: 0.10
        )

        add(
            "Portra 800",
            8, -4, 8, 0, 7, 15, 36,
            extra: [.tint: 2],
            cubeStrength: 0.10
        )

        add(
            "Gold 200",
            13, 12, 15, 3, 3, 10, 28,
            cubeStrength: 0.15
        )

        add(
            "Ektar 100",
            23, 29, 2, 0, -6, 2, 15,
            extra: [.red: 6],
            cubeStrength: 0.10
        )

        add(
            "Ultramax 400",
            14, 17, 6, 2, 0, 13, 23,
            extra: [.blue: 3],
            cubeStrength: 0.10
        )

        add(
            "Tri-X 400",
            34, -100, 0, 0, -7, 24, 18,
            cubeStrength: 0
        )

        add(
            "T-Max 400",
            20, -100, 0, 0, 5, 8, 27,
            cubeStrength: 0
        )

        // =====================================================
        // CANON
        // Picture Style-inspired Rendering
        // =====================================================

        family = "Canon"

        add(
            "Standard",
            8, 5, 0, 0, 2, 0, 15,
            cubeStrength: 0.10
        )

        add(
            "Portrait",
            3, -3, 4, -1, 8, 0, 30,
            extra: [.red: 4],
            cubeStrength: 0.05
        )

        add(
            "Landscape",
            18, 17, 0, 3, -3, 0, 16,
            extra: [.blue: 3],
            cubeStrength: 0.10
        )

        add(
            "Faithful",
            5, -2, 1, 0, 3, 0, 22,
            cubeStrength: 0.05
        )

        add(
            "Neutral",
            -2, -5, 0, 0, 5, 0, 35,
            cubeStrength: 0
        )

        add(
            "Monochrome",
            17, -100, 0, 0, 4, 9, 23,
            cubeStrength: 0
        )

        // =====================================================
        // SONY
        // Creative Look-inspired Rendering
        // =====================================================

        family = "Sony"

        add(
            "Standard",
            8, 3, 0, 0, 3, 0, 17,
            cubeStrength: 0.10
        )

        add(
            "Neutral",
            -2, -5, 0, 0, 7, 0, 35,
            cubeStrength: 0
        )

        add(
            "Vivid",
            19, 20, 0, 2, -4, 0, 15,
            cubeStrength: 0.10
        )

        add(
            "Clear",
            12, 2, -2, 0, 10, 0, 16,
            extra: [.sharpness: 12],
            cubeStrength: 0.10
        )

        add(
            "Deep",
            20, 7, -3, 0, 6, 0, 24,
            cubeStrength: 0.10
        )

        add(
            "Light",
            -7, -5, 2, 0, 13, 0, 42,
            cubeStrength: 0.05
        )

        add(
            "Portrait",
            2, -5, 4, 0, 8, 0, 30,
            extra: [.red: 3],
            cubeStrength: 0.05
        )

        add(
            "Monochrome",
            17, -100, 0, 0, 5, 8, 24,
            cubeStrength: 0
        )

        // =====================================================
        // CREATIVE
        // Original photographic recipes
        // =====================================================

        family = "Creative"

        add(
            "Warm Vintage",
            5, -14, 22, 3, 10, 22, 43,
            extra: [.fade: 22],
            cubeStrength: 0.15
        )

        add(
            "Cool Shadows",
            15, -8, -12, 1, 14, 8, 23,
            extra: [.blue: 9],
            cubeStrength: 0.15
        )

        add(
            "Golden Hour",
            9, 15, 30, 2, 6, 9, 43,
            extra: [.bloom: 10],
            cubeStrength: 0.15
        )

        add(
            "Soft Pastel",
            -15, -18, 10, -3, 18, 6, 53,
            extra: [.fade: 18],
            cubeStrength: 0.10
        )

        add(
            "Faded Film",
            -7, -28, 4, 2, 11, 25, 45,
            extra: [.fade: 38],
            cubeStrength: 0.10
        )

        add(
            "Moody Street",
            32, -30, -4, 5, -16, 20, 25,
            extra: [.vignette: 25],
            cubeStrength: 0.15
        )

        add(
            "Cinematic Teal",
            20, -12, -15, 8, -5, 15, 35,
            extra: [.hue: 10],
            cubeStrength: 0.15
        )

        add(
            "Muted Editorial",
            7, -30, 4, -3, 13, 9, 38,
            cubeStrength: 0.10
        )

        add(
            "Flash Photography",
            18, 5, -3, 0, -8, 10, 10,
            extra: [.exposure: 12],
            cubeStrength: 0.05
        )

        add(
            "Night City",
            24, 19, -12, -8, 12, 18, 33,
            extra: [.bloom: 15],
            cubeStrength: 0.15
        )

        add(
            "Dusty Summer",
            4, -15, 19, 7, 12, 25, 39,
            extra: [.fade: 25],
            cubeStrength: 0.10
        )

        add(
            "90s Disposable Camera",
            25, 14, 16, 8, -7, 42, 15,
            extra: [.vignette: 35, .bloom: 10],
            cubeStrength: 0.15
        )

        add(
            "Clean Digital",
            3, 2, 0, 0, 2, 0, 10,
            cubeStrength: 0
        )

        add(
            "Urban Neutral",
            12, -12, -2, 1, 5, 3, 23,
            cubeStrength: 0.05
        )

        add(
            "Soft Cinema",
            -8, -20, -3, 2, 17, 8, 55,
            extra: [.fade: 12],
            cubeStrength: 0.10
        )

        // =====================================================
        // VALIDATION
        // =====================================================

        assert(
            Set(profiles.map(\.id)).count == profiles.count,
            "Duplicate FilterProfile IDs detected."
        )

        assert(
            profiles.allSatisfy {
                $0.values.values.allSatisfy { $0.isFinite }
            },
            "Non-finite filter parameter detected."
        )

        return profiles
    }()
}
