# Architecture

A native Swift app (Swift 6, SwiftUI, SwiftData, async/await) for iPhone and iPad, also built for the Mac
with Mac Catalyst. No third-party packages and no server. The Xcode project is made from `project.yml`
with XcodeGen.

## The main flow
1. **Filming** (`Capture/`): `CameraRecorder` films at up to 240 frames a second and keeps the last few
   seconds in memory (`DashcamBuffer`). `ImpactDetector` (`Sync/`) listens for the strike; `SessionFlow`
   decides when a swing is saved, and `ClipWriter` writes it to a movie file. `FramingReader` and
   `FramingVoice` check the golfer is in the picture and say so out loud. `SessionModel` runs one session;
   `SessionCoordinator` keeps it in step with a linked device.
2. **Linking** (`Link/`): `NetworkLink` finds the other device with Bonjour and connects over TCP
   (TLS with a pre-shared key once paired). `PairingSession` does the first pairing and its 6-digit check;
   `KeychainPairStore` remembers it. `SharedSession` keeps the shared settings (filming, club, camera) the
   same on both devices; `ClockSync` measures the gap between their clocks; `ClipExchange` copies each
   saved clip to the other device in resumable pieces.
3. **Storing** (`Storage/`): `SwingLibrary` keeps a SwiftData record of every saved swing in step with the
   clip files (`SwingSchema` holds the versioned records). `AnalysisStore` keeps analysis results apart, so
   they can be thrown away and made again when the analysis improves.
4. **Lining up and replay** (`Sync/`, `Playback/`): `ClipAligner` lines two clips up on the impact sound,
   or the swing itself if the sound is missing. `PlaybackModel` plays both in step at full, quarter or
   eighth speed, frame by frame.
5. **Analysis** (`Analysis/`): `BodyMeasures` runs Apple's Vision body tracking on each clip around impact,
   `SwingPhaseFinder` finds address, top, impact and finish from the hands, and `SwingMeasureMaths` works
   out tempo, sway, head movement and body angles that each camera view can show honestly. `AnalysisQueue`
   runs this one swing at a time, off the main thread, and pauses while the app is off screen.
6. **Sharing** (`Sharing/`): `SwingShare` makes the swing report (photos and a PDF) for the share sheet.

Screens are in `Views/`; they hold no logic of their own beyond layout.

## Testing
Unit tests (Swift Testing) in `WatchMySwingTests/` cover the rules and calculations: strike detection, swing
saving, lining up, the link protocol and pairing, clip exchange, the swing library, analysis measures and
framing. They use recorded real samples in `WatchMySwingTests/TestData/` (sound clips and body-joint
positions, no video), and fakes for the camera, network, clock and storage.

## Devices and roles
The iPad, or a Mac, starts the link (the host) and films face-on by default; the iPhone joins and films
down-the-line by default. Either view can be changed on the filming screen.
