"""Verify the phone, WidgetKit extension, and paired watchOS device app."""
import argparse
import plistlib
import struct
import zipfile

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
args = parser.parse_args()
with zipfile.ZipFile(args.ipa) as archive:
    assert archive.testzip() is None, "Damaged IPA archive"
    app = "Payload/Asechka.app/"
    extension = app + "PlugIns/AsechkaWidgets.appex/"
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
    for folder, info in ((app, parent), (extension, widget)):
        assert info.get("CFBundleName") and info.get("CFBundleExecutable")
        executable = archive.read(folder + info["CFBundleExecutable"])
        magic, cpu, _, kind = struct.unpack_from("<4I", executable)
        assert magic == 0xFEEDFACF and cpu == 0x100000C and kind == 2, "Expected a real arm64 device executable"
        assert len(executable) > 16384, "Empty extension executable"
        assert "group.app.asechka.shared" in entitlements(executable).get("com.apple.security.application-groups", []), "Shared-data permission missing from app or extension"
    assert b"WidgetKit.framework" in archive.read(extension + widget["CFBundleExecutable"])
    print("Verified iPhone, WidgetKit and watchOS device binaries, matching versions and bundle IDs.")
