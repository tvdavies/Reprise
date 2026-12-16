# Reprise

A macOS 14+ menu bar camera utility. Choose a camera in Reprise and select **Reprise Camera** in your video app. Keep your usual microphone selected. Reprise never requests microphone access.

## Try it locally

Run `./preview.sh` and open `build/Reprise Preview.app`. This locally signed build works without an Apple Developer account. It excludes the system extension. Its camera controls remain idle unless an installed Reprise Camera is being used. The camera icon appears in the menu bar. Allow macOS camera access when prompted.

## Install the virtual camera

The project uses Xcode, XcodeGen, and automatic signing. The configured Apple development team needs access to create a Mac app profile with the System Extension capability. To change teams or identifiers, update `project.yml` and the extension identifier in `App/Reprise.swift`.

1. Run `./install.sh`. This allows Xcode to provision the development build, verifies the signatures, then copies the app to Applications and requests camera extension activation. An existing installation is preserved.
2. Open the menu bar camera icon. Choose **Enable virtual camera** and approve Reprise in System Settings if prompted. On recent macOS versions, look under General → Login Items & Extensions → Camera Extensions.
3. Choose **Reprise Camera** in the calling app. Reopen its camera picker or restart the calling app if its device list is cached.

## Use

- **Record loop** starts holding frames in memory while continuing to send live video. **Start loop** reverses from the last recorded frame. It switches automatically at 30 seconds. A 256 MiB memory limit can end recording earlier for unusually detailed scenes.
- The recording plays backward and forward until **Return to live**. The preview is mirrored and overlays the current camera at 38% opacity during playback. Only the loop goes to the virtual camera. Align the two images before returning. The transition mixes in the current camera over 100 ms.
- The webcam opens only when another app reads Reprise Camera. Opening the menu or choosing an input while idle leaves it off. Closing the last reader stops capture and clears the loop. Camera previews in meeting settings also count as readers. No recording is written to disk. Disconnecting or changing cameras clears the loop. Playback uses the input camera clock and pauses if the camera stalls.

## Timing and checks

Output targets 1280 × 720 at 30 fps. Other aspect ratios are center-cropped. The capture delegate drops late frames. The live path reuses compatible pixel buffers and offers the frame to a single-slot sink before JPEG compression. The extension requests input every 4 ms with at most one read outstanding. This interval is a scheduling target, not a latency guarantee. Playback follows captured timestamps, with fresh output timestamps in both directions.

Run `./test.sh` for timestamp, frame-order, transition, format, and synthetic performance checks. Run `./build.sh CODE_SIGNING_ALLOWED=NO` to compile the entire bundle without provisioning. Neither check measures call latency.

For a signed end-to-end check, open Reprise Camera in QuickTime Player’s New Movie Recording window. Record a moving hand, start looping, then move out of frame. Verify that only Reprise shows the live ghost, that QuickTime reverses without holding either endpoint, and that returning to live neither blanks nor restarts the stream. Compare a clap against your usual microphone with the physical camera and with Reprise to measure added sync error.

To check the installed extension from an independent AVFoundation client, compile and run the following from a terminal with camera permission. The client reads only Reprise Camera, checks 60 frames, and saves no video.

```sh
swiftc Shared/Video.swift Tests/Receive.swift -o build/receive
build/receive
```
