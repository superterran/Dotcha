# Dotcha Lab

A standalone English-language iPhone diagnostic for comparing glasses controls in media standby and during a local CallKit session. The normal Dotcha project and its translations remain unchanged. The lab reuses its icon and ready sound. It has no ChatGPT sign-in or Dot connection. See the [security review](REVIEW.md) for scope and limits.

## First run

1. Keep the glasses paired with Meta AI and choose them as the iPhone audio output. Pause music. Open **Dotcha Lab** and pick the trial label. A label annotates the report and never changes a connection.
2. Tap **Test media controls**. Listen for the cue. Select a gesture and tap **Mark attempt** immediately before trying it. Try single, double and triple taps, long touch and volume swipes a few seconds apart. Check **Events**. Mark the lock screen, lock the phone, repeat the sequence, then unlock. Stop the test.
3. Tap **Start local call** and allow call audio if prompted. No one is dialed and no microphone samples are recorded or transmitted. Try **Play output cue** and the on-screen mute button as controls. Repeat the gestures, saving double tap for last in case it ends the call. CallKit mute indicates a system action. This does not measure a remote listener's audio.
4. Repeat for the other pair. For a handoff, select **Switch pairs**, start a local call and mark the change before folding one pair and putting on the other. Wait a few seconds, then tap **Refresh routes**. If both appear as call inputs, try each, check the result, then play the cue. Return to **Use system routing**. iOS controls which paired devices are available.
5. For the Adventurer only, choose **Connect through Meta AI** with developer mode enabled in Meta AI. After registration, try one source at a time. Start with the capture button, then try touchpad and action button if present. **Release inputs** between trials. Unsupported sources may report an error. The lab never requests a photo. The glasses may still take a picture or video themselves, so aim at a neutral surface.
6. Tap **Stop all tests**. Use **Events → Share report** to save an English text report before quitting. Share only with people you choose. Device names appear on screen, so review screenshots separately.

Ray-Ban Meta Audio uses ordinary Bluetooth tests. Skip developer registration for that pair. Meta device status describes the device chosen by the SDK, which can differ from the audio output. A missing event can mean the OS, another app, firmware, a suspended app or an unsupported source consumed the gesture. A volume change or media command can also originate on the phone. The two-minute timers can finish late if iOS suspends the app.

## Build on macOS

Requires Xcode 27.3, XcodeGen 2.46, Python 3 and an iOS 26.5 or newer device. Run from the repository root. The script generates an ignored Xcode project with its own English test scheme. Do not open the main Dotcha scheme for this test.

```sh
xcrun simctl list devices available
SIMULATOR_ID="<simulator UDID>" ControlLab/build.sh test
```

Create an ignored `ControlLab/Signing.local.xcconfig` with a team available in Xcode and a dedicated lab identifier.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM
LAB_BUNDLE_ID = com.example.yourname.control-lab
```

Pair the iPhone with Device Hub. The device command allows automatic provisioning and device registration. It builds and checks a signed app locally. Installation is a separate step.

```sh
xcrun devicectl list devices
export DEVICE_ID="<paired iPhone UDID>"
ControlLab/build.sh device &&
  xcrun devicectl device install app --device "$DEVICE_ID" .build/LabDevice/Build/Products/Release-iphoneos/ControlLab.app
```

The simulator covers the interface, event formatting, aliasing and history. Verify actual gestures, locked-screen delivery and routing on physical hardware. Keep recorded results and local signing settings out of commits.
