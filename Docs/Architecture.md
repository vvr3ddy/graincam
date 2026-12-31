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
| DraftRenderer and SwatchRenderer | Swift actors | Cancellable drafts and a shared static reference cache for visible profile cells |

Camera and LiveRenderer have unchecked Sendable conformance for AVFoundation delegate interoperability. Keep mutable state on the indicated queue. Delegate callbacks extract file data and enqueue updates by settings ID. UI mutations cross to the main actor. SwiftUI owns the MTKView and its size. Only the render queue obtains drawables. Camera permission or interruptions can stop delivery at any point.

## Frame path

1. AVCaptureVideoDataOutput delivers rotated native bi-planar YUV buffers where supported, with a BGRA fallback. Core Image wraps each buffer as a CIImage. The renderer scales for the drawable and the selected center crop. AVFoundation discards late frames and a nonblocking semaphore limits outstanding GPU work to two frames.
2. A value change in Studio.recipe submits a ColourGradeConfiguration snapshot. The renderer repacks CIVectors only when the profile changes. The capture session remains configured during grading.
3. Engine.render builds a lazy Core Image graph. The renderer normalizes negative quarter turns, clamps crop to 1–4 and sanitizes strength to 0–1. Crop and optional night noise reduction precede the creative look. A cached 17³ family cube models shadow and highlight colour splits plus foliage saturation. The LUT slider mixes this stage independently.
4. Grade.metal receives fifteen float4 values. The mixer, display-referred exposure, creative warmth and tint precede six smoothly interpolated HSL bands, luminance-weighted wheels and recovery. RGB and master curves each compose two local half-range bends with a global bend using f(x) = x + b·x·(1−x). With zero local bends the earlier midpoint curve is preserved. The RGB row w values and high.w carry the low handles. The red, green, blue and magenta HSL vector w values carry high handles.
5. Contrast pivots at 0.42. Gamma acts on the normalized display interval. Values above white bypass gamma and enter shoulder compression. Black affects the toe below 0.45 and white affects the top above 0.55. Fade uses high.z to lift the lower range separately. This is a creative display-referred transform. Hardware white balance and raw sensor development have different semantics.
6. Sharpening, bloom, vignette and seeded grain follow. The grain kernel hashes crop-relative cell coordinates at a scale proportional to output size. Strength blends the finished look with the source. Dedicated monochrome mode removes colour after blending, including at zero strength. Peaking and zebras run only on the finder. The optional histogram samples 64 × 48 graded pixels before guides. Low power or thermal pressure lowers preview processing resolution while retaining the same drawable bounds.
7. The renderer encodes directly into a CAMetalDrawable texture, presents it, and returns its slot on GPU completion.

## Landscape display and capture

Finder sizes the left display and right control deck from the safe area. Drawers overlay the left display. Only scene activity and the Roll affect session lifetime. The MTKView stays mounted during profile changes. AVFoundation’s rotation coordinator supplies the sensor correction for both connections. Only the displayed front image is mirrored. Metering inverts the mirror and the rotation after mapping the centre crop.

The browser uses a single generated street photograph in Resources/Reference.jpg. Only requested profiles enter the shared NSCache, bounded at 96 images and 12 MiB of decoded cost. The key serializes the complete profile. Memory warnings clear the cache. Editor source photographs bypass it. The video delegate never supplies thumbnail frames.

Movie uses the graded video buffer before finder guides or mirroring. AVAssetWriter receives timestamped H.264 frames and optional AAC samples on the render queue. Movie dimensions come from the first video frame. Stops are serialized behind capture configuration. Camera input and aspect changes are disabled during recording. Stills are captured separately. The app uses [AVCaptureEventInteraction](https://developer.apple.com/videos/play/wwdc2025/253/) instead of treating audio-level changes as shutter presses. Device sensor rotation can differ by model as illustrated in [Apple’s rotation discussion](https://developer.apple.com/forums/thread/813548).

## Add a look

In Processing/Catalog.swift select a family and append a unique name using the existing add function. Arguments after the name are contrast, saturation, warmth, green curve, shadows, grain and roll-off, all in hundredths. The optional dictionary accepts every Parameter. A value of 25 becomes 0.25. A saturation of −100 produces monochrome. Use a unique family/name pair and keep values within Parameter.range. The enum in FilmCube.swift supplies the family transform. An existing family needs no shader changes.

For a new grading dimension, update Parameter, its range, the control section, Engine.uniforms and the corresponding Metal argument together. Missing keys read as zero. Keep raw parameter names stable because they are persisted. Add a test that isolates the new dimension on a non-neutral colour patch.

## Capture and recovery

CaptureRequest freezes the grade, mode and optional coordinates at shutter time. RAW and companion callbacks can arrive in either order. The final callback hands off the completed request. AVFoundation provides full-resolution data independently of the preview drawable. ImageIO honours source orientation before applying the edit and writes an upright JPEG with EXIF and optional GPS.

Each Application Support/Roll/<UUID> directory contains original.jpg or original.heic, optional negative.dng, shot.json and a revision-named JPEG. The manifest embeds the capture and current configurations, metadata and favourite flag. Editing starts from the original. The actor checks the revision, writes a new JPEG, atomically swaps the manifest and then retires the old render. A missing render is regenerated during loading. The app does not erase orphan files automatically if interrupted between writes.

ProfileStore persists named profiles separately under profiles.v1 in UserDefaults. Saved looks keep their cube provenance and parameter values. Changing a preset cannot mutate stored shots. Keep recipe schema changes backwards compatible or migrate existing manifests before release.
