# Dotcha Lab

A standalone English-language iPhone diagnostic for comparing glasses controls during active playback and during a local CallKit session. The normal Dotcha project and its translations remain unchanged. The lab reuses its icon and ready sound. It has no ChatGPT sign-in or Dot connection. See the [security review](REVIEW.md) for scope and limits.

## First run

1. Keep the glasses paired with Meta AI and choose them as the iPhone audio output. Pause music. Open **Dotcha Lab** and pick the glasses profile. This changes the instructions and gesture labels without switching the actual connection. For Dash, follow its controls below.
2. End other calls, start **Test media controls** and confirm you hear the melody through the glasses. Double-tap the right temple while it plays. Look for **Media · Next** and a change in pitch. Try a single tap to pause and again to resume. Avoid a long hold, which can invoke Meta AI. The test ends after 30 seconds. Use **Mark attempt** only for annotations.
3. Tap **Start local call** and allow call audio if prompted. No one is dialed and no microphone samples are recorded or transmitted. Try **Play output cue** and the on-screen mute button as controls. Repeat the gestures, saving double tap for last in case it ends the call. CallKit mute indicates a system action. This does not measure a remote listener's audio.
4. Repeat for the other pair. For a handoff, select **Switch pairs**, start a local call and mark the change before folding one pair and putting on the other. Wait a few seconds, then tap **Refresh routes**. If both appear as call inputs, try each, check the result, then play the cue. Return to **Use system routing**. iOS controls which paired devices are available.
5. For the Adventurer only, choose **Connect through Meta AI** with developer mode enabled in Meta AI. After registration, try one source at a time. Start with the capture button, then try touchpad and action button if present. **Release inputs** between trials. Unsupported sources may report an error. The lab never requests a photo. The glasses may still take a picture or video themselves, so aim at a neutral surface.
6. Tap **Stop all tests**. Use **Events → Share report** to save an English text report before quitting. Share only with people you choose. Device names appear on screen, so review screenshots separately.

Ray-Ban Meta Audio uses ordinary Bluetooth tests. Skip developer registration for that pair. Meta device status describes the device chosen by the SDK, which can differ from the audio output. A missing event can mean the OS, another app, firmware, a suspended app or an unsupported source consumed the gesture. A volume change or media command can also originate on the phone. The timers can finish late if iOS suspends the app.

## Phone, Watch and Action button

**Check current session** reads whether iOS reports a connected CallKit call or other audio. It cannot identify the app, inspect another app’s mute state or control another app’s microphone. Use ChatGPT’s own microphone control in a live Dot conversation. The optional launch argument `--check-session` takes the same one-time snapshot without requesting audio. A paired development Mac can request a background launch with `devicectl device process launch --no-activate`. File protection still applies.

- **iPhone** — During a local call, use the large **Mute** or **Unmute** button. Wait for confirmation from CallKit.
- **Action button** — In Settings → Action Button → Shortcut, select **Toggle Lab Mute**. The shortcut requires authentication. It controls only an existing lab call. To launch an actual Dot conversation instead, choose ChatGPT’s own Dot call action if available.
- **Apple Watch** — Install the bundled Dotcha Lab companion on a paired Watch running watchOS 11 or later. Open it during a local call. The large button sends a request for the displayed call state. Success feedback requires confirmation from the phone. An unreachable phone or a stale request cannot queue a change for another call.
- **Meta action button** — With the Adventurer profile and Smart taps enabled, start **Test action button** on supported frames. If an Action event reaches the visible lab during a local call, it requests a mute change. Firmware may handle the button itself.

## Reebok Dash

Select **Reebok Dash** and choose **Reebok Eyewear** in Bluetooth. The [manufacturer’s reference](https://resources.lucyd.co/training/quick-reference/) lists different controls on each side.

| Gesture | Left | Right |
| --- | --- | --- |
| Single | Volume down | Volume up |
| Double during playback | Play or pause | Phone assistant |
| Triple during playback | Previous | Next |
| Double during calls | Answer or hang up | Answer or hang up |

With Smart taps on, **Triple left** maps Previous to a local test call by default. **Triple right** maps Next instead. A phone command can also trigger the selected action. Dash needs no Meta account. In-call mute from its touchpads has not been established.

## Gesture guide and Smart taps

Open **Guide** for Call, Media, Buttons and Switch instructions. The guide updates when you change Smart taps. It shows the latest received command and lets you mark an attempt without incrementing the count. Use **Events** to see the sequence.

1. First run with **Smart taps** off. Check the ordinary gestures in **Media**. Leave single tap enabled. Choosing None in Meta AI does not grant the lab access to a gesture. [Ray-Ban’s controls](https://www.ray-ban.com/global/c/frequently-asked-questions-ray-ban-meta-smart-glasses) distinguish tap-and-hold from single tap.
2. Turn on **Smart taps** and keep Dotcha Lab in the foreground. During **Test media controls**, one tap still plays or pauses. By default, **Triple tap** uses Previous to start a two-minute local call. You can instead select **Double tap** for Next, or **Off** for manual call start. The other track command changes the pitch. This is a local rehearsal only. It cannot invoke Siri or call Dot.
3. Once **Local call** appears, try a single tap. If iOS delivers Play, Pause or Play/pause, or an active Adventurer touchpad test delivers Select, the lab requests a mute change. Wait for **Muted** and **CallKit · Mute**. Wait two seconds and repeat for **Unmuted**. Compare with **Mute in CallKit** on screen. If the system never confirms the request, the test stops. Double-tapping during a call can hang up.
4. A test can receive playback commands from the phone as well as from glasses. [Apple routes these commands to the Now Playing app](https://developer.apple.com/documentation/mediaplayer/handling-external-player-events-notifications). CallKit does not guarantee delivery of media commands during calls. Check the event history to distinguish a missing command from an unconfirmed mute request. No test mode listens for these actions when idle.

## Diagnosing a missed tap

During a local call with Smart taps enabled, select **Test tap with melody · 8s**. Tap the right temple once while the lab is visible. The player publishes Now Playing information during audible playback. iOS may still reserve the headset controls. The app displays the outcome even when no command arrives. Use **Mute in CallKit** separately to check whether a phone request works. The report identifies a screen request, a media command, a touchpad Select, a CallKit confirmation and an iOS app input mute notification separately.

## Reading Events on a paired development Mac

Enable **Events → Paired Mac log**. Alternatively, for a fresh launch from the mini, pass the flags below. They enable logging and Smart taps for this run. Neither starts a test. Use the lab bundle identifier and paired iPhone UDID from the build steps.

```sh
export LAB_BUNDLE_ID="com.example.yourname.control-lab"
xcrun devicectl device process launch --device "$DEVICE_ID" "$LAB_BUNDLE_ID" -- --paired-log --smart-taps
ControlLab/read-events.sh
```

Run the reader again to get the latest snapshot while the phone is unlocked. No report needs to be shared manually. The phone caches the last 400 events under file protection. The file can remain after termination until the next launch, cache eviction, or removal. Turning the switch off or clearing Events deletes the snapshot. A normal launch starts with logging off. The reader removes its temporary copy after printing. Treat terminal output as private and keep it out of commits.

## Interpreting a zero count

The counters reset on a new trial, pair change or manual reset. Only callbacks count. Notes, volume changes, route changes and the app’s playback buttons do not count. CallKit may acknowledge the on-screen mute button. These are system events, not proof of which device sent them.

| Observation | Next check |
| --- | --- |
| No melody, or it comes from the phone | End other calls, select the glasses as output and restart the test. |
| Melody plays but taps do nothing | Open Control Center during playback. Confirm the player says **Dotcha · Control test** and press Next there. |
| Control Center works but the same gesture does not | iOS is sending commands to the lab. Compare the gesture with ordinary music and check the glasses' configuration in Meta AI. |
| Neither control works | Check the player title, output and interruption events before drawing conclusions about the glasses. |
| Meta requests setup | The gesture may invoke the built-in assistant. Check normal pairing in Meta AI. Bluetooth testing does not replace the assistant. |

## Delivery outside the local network

For personal beta use, archive the iOS app with the Watch companion on the mini using the distribution team. Create the matching app record in App Store Connect, upload a reviewed build through Xcode Organizer and assign it to an [internal TestFlight group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/). Accept the invitation once on the phone and enable automatic updates in [TestFlight](https://developer.apple.com/testflight/). Use increasing build numbers. This is asynchronous delivery. It does not guarantee installation at a particular moment, foreground launch or remote access to diagnostics.

For already managed devices, [Apple’s managed app distribution](https://support.apple.com/guide/deployment/distribute-managed-apps-dep575bfed86/web) supports silent installation on supervised hardware. Keep developer pairing services off the public internet. The local script only signs and checks development builds. No upload, remote enrollment or public service is configured.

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
