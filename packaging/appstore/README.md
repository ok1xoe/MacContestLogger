# Mac App Store build

The store build compiles the same sources as the Developer ID build: `project.yml` (XcodeGen) makes an app target of
`Sources/MacContestLogger` over the libraries of the Swift package. The app detects the sandbox at run time
(`PlatformFeatures`), so there is no compile flag.

| File | Purpose |
|---|---|
| `project.yml` | the Xcode project (the generated `.xcodeproj` is not committed) |
| `MacContestLogger.entitlements` | the sandbox and what the app needs from it |
| `Info.plist` | store keys, category, export compliance, usage descriptions (`*.lproj` translates them) |
| `PrivacyInfo.xcprivacy` | no tracking, no collected data, the required-reason APIs |
| `Assets.xcassets` | the app icon (the images of `../AppIcon.icns`) |
| `ReferenceData` | country data and map outlines (see `THIRD_PARTY_NOTICES.md`) |

Entitlements: `network.client` and `network.server` (DX cluster, rigctld, UDP and TCP receivers, web services),
`device.serial` (keying, footswitch, SO2R controller, TNC), `device.audio-input` (voice messages, recording, CW reader,
waterfall), `device.usb` (two-keyboard SO2R reads the keyboards), `files.user-selected.read-write` and
`files.bookmarks.app-scope` (folders and files the user picks stay usable), `print`.

## Build

Needs full Xcode and XcodeGen (`brew install xcodegen`).

    scripts/appstore.sh app                                   # ad-hoc signed sandboxed .app for a local check
    python3 scripts/smoke-run.py --sandbox --app build/appstore/MacContestLogger.app
    scripts/appstore.sh pkg --profile FILE --build N          # signed installer package for App Store Connect

`pkg` needs a „Mac App Store Connect" provisioning profile for the bundle identifier and the „Apple Distribution" and
„3rd Party Mac Developer Installer" identities in the keychain. Nothing is uploaded; upload the package with
Transporter. Never commit the profile. A distribution-signed app does not start outside the App Store or TestFlight.

The sandboxed build has the real bundle identifier: start only the copy `smoke-run.py` makes.
