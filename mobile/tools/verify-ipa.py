"""Verify the phone, WidgetKit extension, and paired watchOS device app."""
import argparse
from datetime import datetime, timezone
import plistlib
import struct
import zipfile

GROUPS = "com.apple.security.application-groups"
DEFAULT_GROUP = "group.app.asechka.shared"


def profile_entitlements(archive, folder):
    """Inspect the profile's plist for diagnostics. The device validates the CMS."""
    path = folder + "embedded.mobileprovision"
    if path not in archive.namelist():
        raise ValueError(f"{folder} has no provisioning profile. Check the export after Apple signing.")
    data = archive.read(path)
    start = data.find(b"<plist")
    end = data.find(b"</plist>", start)
    if start >= 0 and end >= 0:
        data = data[start:end + 8]
    profile = plistlib.loads(data)
    expires = profile.get("ExpirationDate")
    if not expires or expires.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc):
        raise ValueError(f"{folder} needs an unexpired provisioning profile")
    return profile["Entitlements"]


def signed_group(targets):
    """Match both actual claims against their respective profile allowlists."""
    teams = set()
    groups = set()
    for bundle, signed, allowed in targets:
        team = signed.get("com.apple.developer.team-identifier")
        if not team or team != allowed.get("com.apple.developer.team-identifier"):
            raise ValueError(f"{bundle} has a missing or mismatched signing team")
        teams.add(team)
        identity = signed.get("application-identifier", "")
        if identity.partition(".")[2] != bundle or identity != allowed.get("application-identifier"):
            raise ValueError(f"{bundle} needs its own matching App ID and profile")
        claimed = signed.get(GROUPS, [])
        if not isinstance(claimed, list) or len(claimed) != 1:
            raise ValueError(f"{bundle} must be signed with one shared Asechka App Group")
        group = claimed[0]
        if group not in allowed.get(GROUPS, []):
            raise ValueError(f"{bundle} profile does not allow its signed App Group")
        if not group.startswith("group.") or "*" in group or (
            ".app.asechka." not in group and group != "group." + targets[0][0]
        ):
            raise ValueError(f"{bundle} uses an unrecognized widget group")
        groups.add(group)
    if len(teams) != 1 or len(groups) != 1:
        raise ValueError("Sign Asechka and AsechkaWidgets with the same team and App Group")
    return groups.pop()

def entitlements(executable):
    """Read the XML entitlement slot from a prepared Mach-O code signature."""
    offset = 32
    for _ in range(struct.unpack_from("<I", executable, 16)[0]):
        command, size = struct.unpack_from("<II", executable, offset)
        if command == 0x1D:
            start, length = struct.unpack_from("<II", executable, offset + 8)
            signature = executable[start:start + length]
            magic, _, count = struct.unpack_from(">III", signature)
            assert magic == 0xFADE0CC0, "Invalid code signature"
            for i in range(count):
                slot, position = struct.unpack_from(">II", signature, 12 + i * 8)
                if slot == 5:
                    blob_magic, blob_length = struct.unpack_from(">II", signature, position)
                    assert blob_magic == 0xFADE7171
                    return plistlib.loads(signature[position + 8:position + blob_length])
        offset += size
    raise AssertionError("IPA lost its requested signing entitlements")

def check_watch_binary(binary):
    # watchOS may include multiple ARM slices. Check the build platform in each
    # slice, since an iPhone arm64 executable can have the same CPU type.
    magic, count = struct.unpack_from(">II", binary)
    if magic in (0xCAFEBABE, 0xCAFEBABF):
        assert 0 < count <= 16, "Invalid universal Watch executable"
        for i in range(count):
            if magic == 0xCAFEBABE:
                offset, size = struct.unpack_from(">II", binary, 16 + 20 * i)
            else:
                offset, size = struct.unpack_from(">QQ", binary, 16 + 32 * i)
            assert 0 < offset < offset + size <= len(binary)
            check_watch_binary(binary[offset:offset + size])
        return
    magic, cpu, _, kind, commands = struct.unpack_from("<5I", binary)
    assert magic in (0xFEEDFACE, 0xFEEDFACF) and kind == 2, "Expected a Watch executable"
    assert cpu in (12, 0x100000C, 0x200000C), "Expected a Watch device architecture"
    offset = 32 if magic == 0xFEEDFACF else 28
    for _ in range(commands):
        command, size = struct.unpack_from("<II", binary, offset)
        if command == 0x32:  # LC_BUILD_VERSION
            assert struct.unpack_from("<I", binary, offset + 8)[0] == 4, "Wrong Watch binary platform"
            return
        if command == 0x30:  # LC_VERSION_MIN_WATCHOS on older ARM slices
            return
        offset += size
    raise AssertionError("Missing watchOS device platform in executable")


parser = argparse.ArgumentParser()
parser.add_argument("ipa")
parser.add_argument("--signed", action="store_true", help="Require embedded Apple profiles for the phone and widget")
args = parser.parse_args()
if not __debug__:
    parser.error("Run Python without -O so all archive checks are enabled")
with zipfile.ZipFile(args.ipa) as archive:
    assert archive.testzip() is None, "Damaged IPA archive"
    app = "Payload/Asechka.app/"
    extension = app + "PlugIns/AsechkaWidgets.appex/"
    if extension + "Info.plist" not in archive.namelist():
        parser.error("Missing AsechkaWidgets.appex. Keep app extensions when signing.")
    parent = plistlib.loads(archive.read(app + "Info.plist"))
    widget = plistlib.loads(archive.read(extension + "Info.plist"))
    companion = app + "Watch/AsechkaWatch.app/"
    watch = plistlib.loads(archive.read(companion + "Info.plist"))
    assert watch.get("DTPlatformName") == "watchos", "Watch app must be built with the watchOS device SDK"
    assert watch["UIDeviceFamily"] == [4] and watch["WKApplication"] is True
    assert watch["WKCompanionAppBundleIdentifier"] == parent["CFBundleIdentifier"]
    assert watch["CFBundleIdentifier"] == parent["CFBundleIdentifier"] + ".watchkitapp"
    check_watch_binary(archive.read(companion + watch["CFBundleExecutable"]))
    assert widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    assert widget["CFBundleIdentifier"].startswith(parent["CFBundleIdentifier"] + ".")
    assert widget["CFBundlePackageType"] == "XPC!"
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        assert widget[key] == parent[key], "App/extension versions must match"
        assert watch[key] == parent[key], "Watch and iPhone versions must match"
    targets = []
    for folder, info in ((app, parent), (extension, widget)):
        assert info.get("CFBundleName") and info.get("CFBundleExecutable")
        executable = archive.read(folder + info["CFBundleExecutable"])
        magic, cpu, _, kind = struct.unpack_from("<4I", executable)
        assert magic == 0xFEEDFACF and cpu == 0x100000C and kind == 2, "Expected a real arm64 device executable"
        assert len(executable) > 16384, "Empty extension executable"
        signed = entitlements(executable)
        if args.signed:
            try:
                targets.append((info["CFBundleIdentifier"], signed, profile_entitlements(archive, folder)))
            except (ValueError, KeyError, plistlib.InvalidFileException) as error:
                parser.error(str(error))
        elif signed.get(GROUPS) != [DEFAULT_GROUP]:
            parser.error(f"{folder} must request {DEFAULT_GROUP} for packaging. For a re-signed export use --signed.")
    if args.signed:
        try:
            group = signed_group(targets)
        except ValueError as error:
            parser.error(str(error))
        print(f"Both signatures and profile allowlists agree on {group}. Device validation still required.")
    else:
        print(f"Both targets request {DEFAULT_GROUP}. Run --signed on the final export to check provisioning.")
    assert b"WidgetKit.framework" in archive.read(extension + widget["CFBundleExecutable"])
    print("Verified iPhone, WidgetKit and watchOS device binaries, matching versions and bundle IDs.")
