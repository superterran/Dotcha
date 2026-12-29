#!/bin/bash
# Fetch only this lab's bounded snapshot over the existing Xcode pairing.
set -euo pipefail
: "${DEVICE_ID:?Set DEVICE_ID to the paired iPhone UDID}"
: "${LAB_BUNDLE_ID:?Set LAB_BUNDLE_ID to the installed lab identifier}"
umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun devicectl device copy from --device "$DEVICE_ID" --timeout 12 --quiet \
    --domain-type appDataContainer --domain-identifier "$LAB_BUNDLE_ID" \
    --source Library/Caches/ControlLab-events.log --destination "$work/events"
grep -q '^Dotcha control lab / build ' "$work/events"
cat "$work/events"
printf '\n'
