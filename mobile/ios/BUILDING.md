# Sign and run on iPhone

From `mobile/ios`, run `xcodegen generate` and open `Asechka.xcodeproj`.
Select the same Apple team for Asechka, AsechkaWidgets and AsechkaWatch.
Under Signing & Capabilities, enable the same registered App Group on the phone and widget targets.
Both targets use `Asechka.entitlements` with `group.app.asechka.shared`.
If that identifier is unavailable, use a team-specific group such as `group.app.asechka.shared.YOURTEAM` in that file and update both profiles.
Keep the parent bundle ID in Watch/Info.plist in sync if you change it. Run the Asechka scheme on the phone.

## Prepare an IPA for a separate signer

Xcode and XcodeGen must already be installed. This packaging step uses no Apple credentials.

From `mobile/ios`, run:

```sh
xcodegen generate
xcodebuild -project Asechka.xcodeproj -scheme Asechka \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
mkdir -p package/Payload
cp -R build/Build/Products/Release-iphoneos/Asechka.app package/Payload/
codesign --force --sign - --entitlements Asechka.entitlements \
  package/Payload/Asechka.app/PlugIns/AsechkaWidgets.appex
codesign --force --sign - package/Payload/Asechka.app/Watch/AsechkaWatch.app
codesign --force --sign - --entitlements Asechka.entitlements \
  package/Payload/Asechka.app
codesign --verify --deep --strict package/Payload/Asechka.app
cd package
zip -qry Asechka-iPhone.ipa Payload
python3 ../../tools/verify-ipa.py Asechka-iPhone.ipa
shasum -a 256 Asechka-iPhone.ipa > Asechka-iPhone.ipa.sha256
```

Use a clean `package` folder for each build. Follow [the signing and device checks](INSTALL.txt). To inspect a signed export before installation, run `python3 ../../tools/verify-ipa.py --signed signed.ipa` in the package directory. This compares the phone and extension signatures against the embedded profile metadata. The device validates the signatures and profiles.

The optional simulator suite can be run in Xcode with **Product → Test**. The newest Home Screen registration wait change still needs a Mac test run; the Android checks and earlier iPhone unit/screen checks are documented in `../WIDGETS.md`.
