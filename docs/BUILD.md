# Build and test PaperDeck

Run commands from the repository root. Test builds can share application identifiers and storage with the official release. Use a separate user profile or a simulator with fictional records. Do not put credentials, backups, signing files or generated installers in Git.

## Website and legacy backup recovery

Use Python 3.9+ and a recent Node.js runtime for tests. No npm installation is needed.

```sh
python3 -B tools/prepare-web.py
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

Open the [Chinese demo](http://127.0.0.1:8000/zh/), [English demo](http://127.0.0.1:8000/en/) or [poster](http://127.0.0.1:8000/poster/). The demo uses fictional data. The /app/ route only recovers existing local backups. The video player streams from the official website.

Edit the Chinese template in `site/index.html` and `site/app.js`, translations in `locales/`, and the portable interface in `clients/shared/`. Regenerate after edits. The demo links to official downloads. The local feedback form is disabled until the operator configures a public form ID in `site/feedback/form.js`.

## Linux preview

Build the architecture-independent Debian package and tarball on Linux or macOS.

```sh
python3 -B clients/linux/build.py "$PWD/build/linux"
python3 -B clients/linux/tests/test_core.py
```

The tests require Python's cryptography package. For desktop dependencies, see the [Linux guide](../clients/linux/README.md). Run GUI tests only in an isolated session.

## macOS

Install Xcode Command Line Tools with the macOS 15 SDK or newer. The script compiles both Apple silicon and Intel and uses ad hoc signing by default.

```sh
mkdir -p build/mac
zsh -f tools/build-app.zsh "$PWD/build/mac"
codesign --verify --deep --strict build/mac/PaperDeck.app
```

For signed local builds, export `PAPERDECK_IDENTITY` with the 40-character uppercase fingerprint of your own code-signing identity. The first build caches the signed DeviceKey XPC service and its checksum under `~/Library/Application Support/PaperDeck Local Builds/<fingerprint>/`. Keep that folder and signing identity across upgrades. Changes to the service require a migration. Run `zsh -f tools/test-mac-login.sh --upgrade` in an unlocked test session to check access across builds with temporary credentials. Ad hoc builds use the direct Keychain implementation.

The app is at `build/mac/PaperDeck.app`. The build does not replace an installed copy. The Swift sources and portal readers live in `source/`. Follow the [Mac guide](../source/README.md) to set up a test profile.

## Windows and Android

These cross-build scripts target an Apple silicon Mac. They use Python 3, OpenSSL, curl, zip, unzip and tar. The bootstrap step downloads the pinned .NET SDK, reference assemblies, WebView2, JDK 17 and Android tools, and checks their SHA-256 digests.

```sh
stage="$(mktemp -d)"
python3 -B clients/tools/bootstrap.py "$stage"
bash clients/tools/windows.sh "$stage"
bash clients/tools/android.sh "$stage"
```

Outputs are in `clients/dist/`. Windows requires the full ZIP contents. Android produces a debug-signed APK. Reuse the same stage directory to retain that local debug identity. An official APK and a debug APK have different signatures. Use an isolated emulator for development. The repository includes public verification keys only.

## Experimental native iOS project

```sh
python3 -B clients/ios/prepare.py
open clients/ios/PaperDeck.xcodeproj
```

Use full Xcode and the iOS SDK. Select your own development team and bundle identifier before running on a device. Use the same App Group across all three targets. The build preparation step generates Vault.swift and the Safari reader and icon from shared sources. For the simulator run `zsh clients/ios/simulator.zsh` with iOS 17+ installed. It creates or reuses a dedicated iPhone and launches the app. Test with an isolated account, check verification and rate limits, and verify that switching accounts clears the previous session.

On medium and large widgets, tap a status or author role to open its list. Tapping the widget background restores the overview. If a paper editor is open, the latest requested filter waits until the editor closes. The links carry no manuscript or author information.

On iOS, search Elsevier by manuscript number and corresponding author. Complete any verification on the official page. Enable automatic rechecks to reuse valid result pages while the app is active. Check that cancellation can be resumed and expired links require a fresh lookup. Use the simulated Elsevier fixtures when testing alerts and verification flows.

For isolated offline WebKit tests, run these commands on macOS after generating the iOS assets. They use synthetic pages with network requests blocked. On an unattended display, add `--fixture-foreground` to the final command to simulate a visible test document. This does not verify device visibility or real account sign-in.

```sh
stage="$(mktemp -d)"
swiftc clients/ios/{Automation,Vault,Shared/Shared,Tests/WebKitFlow}.swift -o "$stage/flow"
"$stage/flow" "$PWD/clients/ios/DeckAssets" "$stage"
swiftc clients/ios/{Shared/Shared,Tests/WidgetLinks}.swift -o "$stage/links"
"$stage/links" "$PWD/clients/ios/DeckAssets"
```

## WeChat Mini Program and sync experiment

Import [clients/wechat](../clients/wechat) in WeChat DevTools in guest mode. The mini program works with local JSON snapshots. [Sync lab](../clients/sync-lab) runs offline and has no production service.

## Tests

```sh
bash tools/check.sh
# On macOS, compile the Mac exporter and compare it with all four client models.
zsh -f tools/test-export.zsh
```

The offline checks cover portal fixtures, saved records, author roles, resubmissions, time zones, update timing, languages and platform selection. On a Mac with a graphical login, the following scripts also test the view models and interface with disposable data.

```sh
zsh -f tools/test-roles.sh
zsh -f tools/test-preferences.sh
zsh -f clients/tests/author-filter.sh
```

To exercise the website, start the local server above, then run these commands in another terminal.

```sh
mkdir -p build
swiftc clients/tests/Preview.swift -o build/preview
build/preview http://127.0.0.1:8000
build/preview http://127.0.0.1:8000 --languages
```

The remaining platform update tests are release fixtures. They expect version-specific signed packages, historical downloads and manifests, which are not part of a source checkout. The live Windows test uses the official update feed. Independent distributions need their own feeds, identifiers, signing keys and version numbers.
