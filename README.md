# Grain

A SwiftUI camera for iPhones running iOS 18 or later. Choose a look, adjust the live feed, and shoot. All 67 looks are independent creative interpretations. Manufacturer and film names describe visual references. Grain has no affiliation with those companies.

## Run

1. Open **Grain.xcodeproj** in Xcode with the iOS SDK, Swift 6 and Metal compiler installed. This project was built with Xcode 27.3. If Metal is missing, run `xcodebuild -downloadComponent MetalToolchain`.
2. Select Grain, an iPhone, and your own development team under Signing & Capabilities. Use a bundle ID available to that team. Automatic signing needs a development certificate and a provisioning profile covering the device.
3. Run and grant camera access. The simulator supports the interface and synthetic rendering checks. It cannot validate the sensor path. On a development phone, enable Developer Mode and verify your own profile if iOS requests it.
4. Tap the look name at the top to open grading. Scroll across Looks, RGB, Curves, Colour Wheels, HSL, Tone and Film. Select a family, then a thumbnail. Drag the curve midpoint vertically or drag inside a wheel. Film → Detail controls the family LUT. Intensity mixes the entire look. Bookmark saves a named copy. The ellipsis menu edits, duplicates and deletes presets.
5. Tap to focus, drag vertically to bias exposure, or pinch to zoom. The zoom menu switches camera inputs. The sliders button opens hardware controls, clipping guides, focus peaking and histogram. Select a mode, then tap the shutter. The last thumbnail and grid button open the local Roll.

## Data and permissions

Camera access is requested when the finder becomes active. Geotagging defaults off and uses a recent location fix only while shooting. A location can be missing after launch or if access is restricted. Check location before sharing. Apple Photos access is add-only, requested on export or when automatic copies are enabled.

The Roll is in the app sandbox. Settings → Save original and Save graded JPEG control additional copies to Apple Photos. Removing a Roll entry deletes that local original, DNG and edits. Apple Photos copies remain separate. Deleting the app removes its local library. Export important photographs first. There is no app-operated network service, analytics or account.

## Engineering

See [Architecture and colour pipeline](Docs/Architecture.md) for execution queues, the colour model, recipe authoring and persistence. See [Verification](Docs/Verification.md) for the simulator harness, physical comparison and release checklist.

## Limits

- Portrait-oriented UI and centered aspect crops. Landscape offers wide framing through the aspect menu. The editor rotates in quarter turns and uses a centered zoom crop.
- RAW mode requests a DNG and a processed companion. It prefers Apple ProRAW where offered. Grades use the companion to stay close to the viewfinder. The DNG remains untouched. There is no separate RAW developer.
- Portrait background separation runs after capture when a portrait effects matte exists. A missing matte leaves a normally graded photo. Night uses quality-prioritised capture and noise reduction. The three-shot option is a sequential series whose speed depends on development and storage.
- The working and JPEG delivery space is SDR sRGB. The app retains source files. The ISP can change exposure, white balance, local tone mapping, crop, noise and detail between video and stills. Grain texture and resolution-dependent effects can also differ.
- The finder exposes controls by device capability. Under thermal pressure or changing light, availability can change. System shutter-sound rules still apply.
- Before distribution, complete physical testing, supply production app icon artwork, configure distribution signing and validate the archive. There is no measured frame-rate or sensor colour-matching guarantee.
