# Building

## Requirements

- macOS 13 or newer
- Xcode 14 or newer (Xcode 15/16 recommended; the project uses the classic group format and
  objectVersion 56, readable by Xcode 14 through current releases)
- watchOS SDK (bundled with Xcode)
- Python 3 only if you want to regenerate the Xcode project

## 1. Open the project

```bash
open AidokuWatch.xcodeproj
```

Select the **AidokuWatch** scheme and an Apple Watch destination (simulator or paired device).

## 2. Signing

The project ships with `CODE_SIGN_STYLE = Automatic` and no team. Before running on hardware:

1. Select the project in the navigator → **AidokuWatch** target → **Signing & Capabilities**.
2. Choose your Apple ID team.
3. Change `PRODUCT_BUNDLE_IDENTIFIER` (default `app.aidoku.watch`) if it clashes with anything
   you already registered, or if you use a free account.

No entitlements or capabilities are required. WatchConnectivity and notifications work without
extra capability entries; local notifications ask for permission at runtime.

## 3. Build from the command line

Simulator (no signing needed):

```bash
xcodebuild -project AidokuWatch.xcodeproj -scheme AidokuWatch \
  -sdk watchsimulator -destination 'platform=watchOS Simulator,name=Apple Watch Series 6 (40mm)' \
  CODE_SIGNING_ALLOWED=NO build
```

Device build (requires a team):

```bash
xcodebuild -project AidokuWatch.xcodeproj -scheme AidokuWatch \
  -destination 'platform=watchOS,id=<WATCH_UDID>' build
```

List destinations with:

```bash
xcodebuild -project AidokuWatch.xcodeproj -scheme AidokuWatch -showdestinations
```

## 4. Regenerating the project

The `.xcodeproj` is generated from the files on disk. After adding/removing Swift files:

```bash
python3 Tools/generate_xcodeproj.py
```

The generator scans `AidokuWatch/`, rebuilds `project.pbxproj` with deterministic UUIDs and
patches the shared scheme. It needs no third-party Python packages.

## 5. Continuous integration (GitHub Actions)

`.github/workflows/build.yml` is the only place this project compiles without a local Mac:

- **validate** (ubuntu): `Tools/check_swift_syntax.py` (tree-sitter Swift grammar),
  `Tools/validate_inflate.py` (DEFLATE mirror) and a check that regenerating the Xcode
  project produces no diff.
- **watchos** (macos-15): `xcodebuild -sdk watchsimulator -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build`.

Push to GitHub and the workflow runs on every push to `main` and every pull request. To run
the same checks locally: `python Tools/check_swift_syntax.py` and
`python Tools/validate_inflate.py` (needs `pip install tree_sitter tree_sitter_swift` for the
first one).

## Build configuration notes

- `WATCHOS_DEPLOYMENT_TARGET = 8.0` (Series 3 support). Do not raise it without a fallback.
- `TARGETED_DEVICE_FAMILY = 4` (Apple Watch).
- `WKApplication = YES` and `WKWatchOnly = YES` in `Info.plist`: a single-target, watch-only
  app. No iPhone companion target is included.
- `SWIFT_VERSION = 5.0` source compatibility; the code avoids macros and watchOS 9+ APIs unless
  guarded with `#available`.
- Debug builds are `-Onone`; Release uses whole-module `-O`.

## Known build caveats

1. **App icon images are placeholders.** `Assets.xcassets/AppIcon.appiconset` declares the slots
   but contains no PNGs, so Xcode shows an icon warning. Installation for development works;
   App Store submission requires real artwork.
2. **No companion iPhone app.** The watch app is watch-only. WatchConnectivity features
   activate only if an iPhone app implementing the protocol is installed (see
   `docs/SYNC_PROTOCOL.md`).
3. **watchOS 8 simulator** availability depends on your Xcode version. Series 3 hardware runs
   watchOS 8.8.1; newer Xcodes may only offer newer watch simulators, which still validate the
   watchOS 8 deployment target at compile time but not the old runtime. Test on a Series 3 for
   real legacy validation.
