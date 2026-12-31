# Grain

A SwiftUI camera for iPhones running iOS 18 or later. Choose a look, adjust the live feed, and shoot. The built-in looks are independent creative interpretations. Manufacturer and film names describe visual references. Grain has no affiliation with those companies.

## Run

1. Open **Grain.xcodeproj** in Xcode with the iOS SDK, Swift 6 and Metal compiler installed. This project was built with Xcode 27.3. If Metal is missing, run `xcodebuild -downloadComponent MetalToolchain`.
2. Select Grain, an iPhone, and your own development team under Signing & Capabilities. Use a bundle ID available to that team. Automatic signing needs a development certificate and a provisioning profile covering the device.
3. Run and grant camera access. The simulator supports the interface and synthetic rendering checks. It cannot validate the sensor path. On a development phone, enable Developer Mode and verify your own profile if iOS requests it.
4. Hold the phone in Landscape Right with its charging port on the right. Tap the current look at the bottom left to browse cached previews. The active grade stays live on the finder. Drag the drawer handle up to expand or down to dismiss.
5. Pick Light, Colour, RGB, Colour mixer, Colour wheels, Curves or Finishing. Drag any curve handle vertically. Finishing → Grain controls amount, size and colour. Texture controls the repeatable seed and vignette. Detail includes the family LUT. Bookmark saves the current look and intensity.

## Shooting controls

| Control | Action |
| --- | --- |
| P / M | Automatic or manual exposure |
| Mode and aspect menus | Photo, square, landscape, mono, night and supported capture formats |
| Lens menu, presets and pinch | Switch camera input or adjust zoom. A crop symbol indicates digital cropping on fixed-range devices. |
| Tap finder | Meter at the selected point, then drag the sun to adjust EV. Reset returns to zero. |
| Double tap | Toggle supported joint AE/AF lock. AF-ON requests centre autofocus. AEL holds exposure separately. |
| Shutter speed | Slide left for faster or right for slower in thirds of a stop. The arrows move one step. Tap the value to switch between automatic and manual exposure. |
| White centre button | Capture a still with the current grade. The left wheel control offers timer and three-shot options. |
| Bottom of wheel | Open the latest photo. Long press for the Roll, including Movies. |
| Lower-right red button | Start or stop a graded movie. Enable Movie audio in Settings to include microphone sound. |
| Settings | Toggle haptics and each finder indicator independently. The histogram is also visible in advanced controls. |

The hardware shutter uses [Apple capture-event routing](https://developer.apple.com/videos/play/wwdc2025/253/). The secondary release invokes the still shutter. The primary event takes no photo. While enabled, iOS may consume the volume buttons. Grain never writes system volume. See the device verification notes for test coverage.

## Data and permissions

Camera access is requested when the finder becomes active. Movie audio defaults off. Microphone permission is requested only when starting a sound recording. Movies are stored locally in Documents as H.264 MOV files. Geotagging defaults off and uses a recent location fix only while shooting. A location can be missing after launch or if access is restricted. Check location before sharing. Apple Photos access is add-only, requested on export or when automatic copies are enabled.

The Roll is in the app sandbox. Settings → Save original and Save graded JPEG control additional copies to Apple Photos. Removing a Roll entry deletes that local original, DNG and edits. Apple Photos copies remain separate. Deleting the app removes its local library. Export important photographs first. There is no app-operated network service, analytics or account.

## Engineering

See [Architecture and colour pipeline](Docs/Architecture.md) for execution queues, the colour model, recipe authoring and persistence. See [Verification](Docs/Verification.md) for the simulator harness, physical comparison and release checklist.

## Limits

- Landscape Right only. The selfie finder is mirrored. Saved files are unmirrored. Landscape offers wide framing through the aspect menu. The editor rotates in quarter turns and uses a centered zoom crop.
- RAW mode requests a DNG and a processed companion. It prefers Apple ProRAW where offered. Grades use the companion to stay close to the viewfinder. The DNG remains untouched. There is no separate RAW developer.
- Portrait background separation runs after capture when a portrait effects matte exists. A missing matte leaves a normally graded photo. Night uses quality-prioritised capture and noise reduction. The three-shot option is a sequential series whose speed depends on development and storage.
- The working and JPEG delivery space is SDR sRGB. The app retains source files. The ISP can change exposure, white balance, local tone mapping, crop, noise and detail between video and stills. Grain texture and resolution-dependent effects can also differ.
- The finder exposes controls by device capability. Under thermal pressure or changing light, availability can change. System shutter-sound rules still apply.
- Before distribution, complete physical testing, supply production app icon artwork, configure distribution signing and validate the archive. The verification guide reports short diagnostic runs. Sustained frame pacing and colour fidelity need controlled tests.
