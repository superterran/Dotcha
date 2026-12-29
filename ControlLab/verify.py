"""Check the signed lab before a manual device install. Do not emit device IDs."""
import os
import plistlib
from pathlib import Path
import subprocess
import sys


def require(ok, message):
    if not ok:
        raise SystemExit(message)


app = Path(sys.argv[1])
info = plistlib.loads((app / "Info.plist").read_bytes())
profile = plistlib.loads(subprocess.check_output(
    ["security", "cms", "-D", "-i", app / "embedded.mobileprovision"]))
signed = plistlib.loads(subprocess.check_output(
    ["codesign", "-d", "--entitlements", ":-", app], stderr=subprocess.DEVNULL))
require(os.environ["DEVICE_ID"] in profile.get("ProvisionedDevices", []), "Device not provisioned")
require(info["CFBundleDisplayName"] == "Dotcha Lab", "Unexpected product")
require(info["CFBundleLocalizations"] == ["en"], "Unexpected localization")
require(info["MWDAT"]["Analytics"]["OptOut"] is True, "Meta analytics opt-out missing")
require(signed["application-identifier"] == profile["ApplicationIdentifierPrefix"][0] + "." +
        info["CFBundleIdentifier"], "Signing identity mismatch")
require(not any(k.startswith("com.apple.developer.networking") for k in signed),
        "Unexpected networking entitlement")
require({k for k in info if k.endswith("UsageDescription")} ==
        {"NSBluetoothAlwaysUsageDescription", "NSMicrophoneUsageDescription"},
        "Unexpected permission declaration")
expected = {"MWDATCore.framework", "MWDATInputs.framework"}
require({p.name for p in app.rglob("*.framework")} == expected, "Unexpected embedded frameworks")
require(not list(app.rglob("*.js")), "Unexpected JavaScript")
require((app / "RemoteReady.wav").is_file(), "Missing media cue")
watch = app / "Watch/LabWatch.app"
watch_info = plistlib.loads((watch / "Info.plist").read_bytes())
require(watch_info["WKApplication"] and
        watch_info["WKCompanionAppBundleIdentifier"] == info["CFBundleIdentifier"] and
        watch_info["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".watchkitapp" and
        watch_info["CFBundleVersion"] == info["CFBundleVersion"], "Watch identity mismatch")
watch_entitlements = plistlib.loads(subprocess.check_output(
    ["codesign", "-d", "--entitlements", ":-", watch], stderr=subprocess.DEVNULL))
require(watch_entitlements["application-identifier"] == signed["application-identifier"] + ".watchkitapp",
        "Watch signing team or identifier mismatch")
require(not any(key.endswith("UsageDescription") for key in watch_info), "Unexpected Watch permission")
require(b"ToggleLabMute" in (app / "Metadata.appintents/extract.actionsdata").read_bytes(), "Missing mute shortcut")
print("Verified Watch companion and mute shortcut.")
print("Verified device profile, app identity, permissions, SDKs, English locale and cue.")
