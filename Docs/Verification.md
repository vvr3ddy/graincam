# Verification

## Automated checks

Run these from the repository root. Boot one iPhone simulator in Xcode first.

```sh
bash build.sh
bash check.sh
xcodebuild -project Grain.xcodeproj -scheme Grain -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/release \
  CODE_SIGNING_ALLOWED=NO clean build
```

The check script builds Debug, installs it into the booted simulator, obtains the identifier from Info.plist and runs the debug-only `--render-checks` entry point. Success requires the GRAIN_CHECKS_PASS marker. The harness renders a synthetic colour patch through the packaged shader. The patch never appears as camera content. Checks cover the following.

- Both Metal kernel entry points load. Every built-in has bounded parameters and produces opaque output.
- Neutral colour stays within one 8-bit code value. Strength zero bypasses grading.
- The configured preview and restored recipe agree. The JPEG sample is within six code values per channel on the test patch.
- An edit preserves original bytes and a stale revision fails. The harness deletes its test shot.
- A separate defaults suite checks custom profile creation, renaming, duplication, persisted favourites, recent selections and deletion.

These are functional smoke tests. The JPEG tolerance applies to the test patch only. It does not describe sensor accuracy.

## Physical comparison

Use a trusted development build. Run once normally, grant camera access and set a known profile, native aspect and Photo mode as defaults. Point the rear camera at a stationary colour chart in stable diffuse light. Keep identifying details out of the frame. Use a tripod if available.

In Xcode, add `--camera-check` under Scheme → Run → Arguments Passed On Launch for one Debug launch. Alternatively use the installed app identifier and device identifier.

```sh
xcrun devicectl list devices
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing \
  --console "$BUNDLE_ID" --camera-check
```

After 60 delivered frames the diagnostic samples the source and graded frame on a low-pass filtered 24 × 32 grid and triggers a still. It decodes and grades the full-resolution photograph, prints the source dimensions and mean absolute RGB differences in 8-bit units, including orientation comparisons, then exits. The diagnostic skips the library and Photos export. Remove the argument before normal use. The two frames are acquired at slightly different times. Repeat several times with a neutral look, strong channel mixing and a film look. Inspect the actual output visually as well. The grid metric can miss local clipping, texture differences and colour errors that cancel spatially.

## Release checklist

- Test camera grant, denial, restriction, regrant, phone interruption, backgrounding, memory pressure and repeated sheet transitions. Confirm one running session and no stuck shutter.
- Sweep every grading section during preview. Record Metal System Trace and Time Profiler on the oldest supported phone and a current Pro model. Measure frame intervals, GPU duration, dropped frames, memory and heating with thumbnails and guides both on and off.
- Check corner focus, drag compensation, zoom limits, AE/AF lock, manual ISO, duration, focus, temperature, tint and shutter sound availability on each exposed lens. Verify EXIF against applied controls.
- Inspect portrait orientation, crop edges and guide exclusion. Test missing portrait mattes, low light, DNG plus companion, HEIF, JPEG, self-timer and the three-shot sequence.
- Check original and edit exports separately, cancellation, Photos denial, storage exhaustion, app termination while developing and relaunch. Confirm GPS is absent with location disabled, and inspect GPS when a recent fix is available.
- Check the smallest supported display, Dynamic Type, VoiceOver, device rotation and contrast. Validate distribution assets, signing and privacy declarations before submission.

## Current verification boundary

The simulator harness, unsigned iOS Release build and signed Debug build passed. The Debug build ran on an iPhone SE (third generation). An earlier bundle ID was unavailable to the selected team. For the physical comparison, the build used the command-line override `PRODUCT_BUNDLE_IDENTIFIER=me.vvr3ddy.grain.dev` with automatic signing. The subsequent signed Debug build with the updated project ID `me.vvr3ddy.graincam` also compiled without overrides. Use an identifier available to your signing team.

The phone passed the 67-profile render harness. AVFoundation returned 750 × 1000 video and a 3024 × 4032 still. The initial point-sampled measurement was 38.23 levels. After changing the diagnostic to low-pass both inputs before sampling, the following separate runs were recorded. The scene and lighting were uncontrolled. These observations cannot establish the cause of the first result or a calibrated colour tolerance.

| Buffer | Submitted FPS over 50 intervals | Source mean absolute difference | Graded mean absolute difference |
| --- | ---: | ---: | ---: |
| BGRA | 27.37 | 11.24 | 12.88 |
| BGRA | 16.38 | 1.11 | 0.70 |
| BGRA | 26.48 | 4.12 | 4.40 |
| Native full-range YUV | 27.37 | 13.97 | 14.79 |

The low-difference BGRA run had nearly identical flipped and unflipped errors, so it carries little orientation information. In the YUV run a 180° rotation increased the error to 73.90 and mirroring increased it to 76.83. Submitted FPS measures command submission, not display presentation or sustained performance. The camera diagnostic compares the developed Core Image result before JPEG encoding. The separate synthetic check covers JPEG encoding. RAW, portrait mattes, geotags, Photos export, long-session performance and a controlled chart comparison remain unverified.
