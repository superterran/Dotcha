# Control Lab security review

This review covers the source at [incago/Dotcha build 54](https://github.com/incago/Dotcha/tree/ba54d03) and the isolated Control Lab target. It is a source and build review. It does not certify vendor binaries, analyze network traffic from physical glasses, or establish how a service handles data after upload.

## Findings

| Area | Observed behavior | Decision for the lab |
| --- | --- | --- |
| Account access | [DotBrowser](../Dotcha/Voice/DotBrowser.swift) keeps an app-specific WebKit store. [Signal.js](../Dotcha/Voice/Signal.js) and [Visual.js](../Dotcha/Vision/Visual.js) use the signed-in ChatGPT session to access unofficial calling and messaging interfaces. A future change to that code could act with the user's account privileges. | Exclude the web view, both scripts, account state, shortcuts, WebRTC, and all Dot requests. No sign-in is required. |
| Network boundaries | The reviewed scripts check the top-level ChatGPT origin, use same-origin requests, and reject redirects. Main-frame navigation accepts several sign-in domains. These checks do not restrict every subresource or verify the behavior of future website content. | No web content or application-defined server endpoints. Meta registration can communicate through the SDK and Meta AI. |
| Unintended actions | Ordinary next-track events can trigger upstream dialing. Optional hands-free features can send photos without a review step. A media command alone does not identify the physical source. | Smart taps defaults off. When enabled with the lab active, a selected track command during the 30-second melody can start a local CallKit test. Play, Pause, Play/pause or touchpad Select can request local mute during the test call. Other sources including phone controls may trigger the same actions. The lab logs requests and waits for CallKit confirmation. No peer, microphone samples, images, speech recognition, or upload. The glasses can still perform native actions. |
| Local data | The main app stores web sign-in state and identifiers for the selected Dot and pending cleanup. | Lab events are limited to 400 in memory. System names are visible in the UI. The report uses numbered ports and elapsed times. Sharing is manual. Avoid screenshots with device names. |
| Supply chain | The original project pins Meta DAT 1.2.0 and a third-party WebRTC 159.0.0 binary. The checked-out revisions matched the lock file. No custom Xcode shell build phase was found in the original project. | The lab pins only the [Meta SDK revision](https://github.com/meta/meta-wearables-dat-ios/tree/e632f79513909cfd4e250f050fbccf0bf6392ea1), links only Core and Inputs, and sets the SDK analytics opt-out. Its implementation remains third-party binary code. |
| Language | Both original Xcode test schemes set Korean. The original app ships multiple localizations, including Simplified Chinese. | The independent project, tests, instructions and app strings use English. Localized system and SDK messages may still follow the phone. |

The first mixed-target candidate failed strict verification of its asset catalog after switching build destinations. It was rejected. Control Lab uses separate simulator and device build directories and a clean device build. A successful compiler exit alone is insufficient. The build script checks the signed bundle, hardware profile, app identifier, permissions and embedded frameworks before reporting success.

## Boundaries for future changes

Keep the signing configuration, profiles, signed products and logs out of version control. Do not run unreviewed public pull requests on a personal signing host. Review pinned dependency updates before building. Treat any introduction of account access, photo capture, a live microphone stream, automatic dialing or external telemetry as a separate change requiring review and explicit tests. A local mute event alone cannot establish whether a future voice service stopped receiving speech.
