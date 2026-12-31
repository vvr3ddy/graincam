# Architecture and colour pipeline

## Ownership

| Owner | Context | Responsibility |
| --- | --- | --- |
| Studio | Main actor | Observable UI state, launch defaults, countdown, burst and shutter snapshot |
| Camera | grain.camera serial queue | One capture session, permissions, inputs, configuration, device locks, metering and pending request |
| LiveRenderer | grain.frames serial queue | Latest configuration, sample buffers, reusable Metal command queue and drawable presentation |
| Engine | Shared immutable resources | Metal-backed Core Image context, kernel loading, uniform packing and common render graph |
| ProfileStore | Main actor | Built-ins, named copies, favourites and 12 recent selections |
| PhotoLibrary | Swift actor | Local file operations, full-size development, metadata and Photos export |
| DraftRenderer and SwatchRenderer | Swift actors | Cancellable lower-resolution previews for editing and visible profile cells |

Camera and LiveRenderer have unchecked Sendable conformance for AVFoundation delegate interoperability. Keep mutable state on the indicated queue. Delegate callbacks extract file data and enqueue updates by settings ID. UI mutations cross to the main actor. SwiftUI owns the MTKView and its size. Only the render queue obtains drawables. Camera permission or interruptions can stop delivery at any point.

## Frame path

1. AVCaptureVideoDataOutput delivers rotated native bi-planar YUV buffers where supported, with a BGRA fallback. Core Image wraps each buffer as a CIImage. The renderer scales for the drawable and the selected center crop. AVFoundation discards late frames and a nonblocking semaphore limits outstanding GPU work to two frames.
2. A value change in Studio.recipe submits a ColourGradeConfiguration snapshot. The renderer repacks CIVectors only when the profile changes. The capture session remains configured during grading.
3. Engine.render builds a lazy Core Image graph. Crop, mode-specific noise reduction and monochrome precede the creative look. A cached 17³ family cube models shadow and highlight colour splits plus foliage saturation. The LUT slider mixes this stage independently.
4. Grade.metal applies the RGB matrix, exposure in stops, temperature and tint, a six-band HSL mix with interpolated boundaries, three tonal wheels, contrast, gamma, shadow and highlight adjustments, channel and master curves, shoulder compression and output endpoints. The curve is f(x) = x + b·x·(1−x). Parameter b in [−1,1] gives a monotone curve with fixed black and white endpoints. The midpoint sits at 0.5 + b/4. Neutral wheel coordinates are zero.
5. Sharpening, bloom, vignette and monochromatic grain follow. Overall strength dissolves between the mode image and the look. Zero strength bypasses creative processing. The same sRGB CIContext and the same graph run for the finder, thumbnails, draft and full-resolution output.
6. The finder alone may apply zebras at 98.5% of channel range and edge-based focus peaking. The histogram samples graded luminance before guides. Every sixth frame can supply a small ungraded thumbnail source and a 64 × 48 diagnostic sample. The main preview never goes through UIImage or CGImage.
7. The renderer encodes directly into a CAMetalDrawable texture, presents it, and returns its slot on GPU completion.

## Add a look

In Processing/Catalog.swift select a family and append a unique name using the existing add function. Arguments after the name are contrast, saturation, warmth, green curve, shadows, grain and roll-off, all in hundredths. The optional dictionary accepts every Parameter. A value of 25 becomes 0.25. A saturation of −100 produces monochrome. Use a unique family/name pair and keep values within Parameter.range. The enum in FilmCube.swift supplies the family transform. An existing family needs no shader changes.

For a new grading dimension, update Parameter, its range, the control section, Engine.uniforms and the corresponding Metal argument together. Missing keys read as zero. Keep raw parameter names stable because they are persisted. Add a test that isolates the new dimension on a non-neutral colour patch.

## Capture and recovery

CaptureRequest freezes the grade, mode and optional coordinates at shutter time. RAW and companion callbacks can arrive in either order. The final callback hands off the completed request. AVFoundation provides full-resolution data independently of the preview drawable. ImageIO honours source orientation before applying the edit and writes an upright JPEG with EXIF and optional GPS.

Each Application Support/Roll/<UUID> directory contains original.jpg or original.heic, optional negative.dng, shot.json and a revision-named JPEG. The manifest embeds the capture and current configurations, metadata and favourite flag. Editing starts from the original. The actor checks the revision, writes a new JPEG, atomically swaps the manifest and then retires the old render. A missing render is regenerated during loading. The app does not erase orphan files automatically if interrupted between writes.

ProfileStore persists named profiles separately under profiles.v1 in UserDefaults. Saved looks keep their cube provenance and parameter values. Changing a preset cannot mutate stored shots. Keep recipe schema changes backwards compatible or migrate existing manifests before release.
