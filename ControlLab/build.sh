#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate --no-env
args=(-project ControlLab.xcodeproj -scheme ControlLab)
case "${1:-}" in
test)
    : "${SIMULATOR_ID:?Choose an iPhone with xcrun simctl list devices available}"
    xcodebuild "${args[@]}" -derivedDataPath ../.build/LabSim \
        -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO test
    ;;
device)
    : "${DEVICE_ID:?Specify the paired iPhone UDID}"
    if [[ ! -f Signing.local.xcconfig ]]; then
        echo "Create Signing.local.xcconfig as described in README.md." >&2
        exit 2
    fi
    # Isolate device products from generic builds and simulator bundles.
    out=../.build/LabDevice
    xcodebuild "${args[@]}" -configuration Release -derivedDataPath "$out" \
        -xcconfig Signing.local.xcconfig -destination "platform=iOS,id=$DEVICE_ID" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration clean build
    app="$out/Build/Products/Release-iphoneos/ControlLab.app"
    codesign --verify --deep --strict "$app"
    python3 verify.py "$app"
    ;;
*) echo "Usage: $0 test | device" >&2; exit 2 ;;
esac
