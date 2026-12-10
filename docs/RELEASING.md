# Releasing Montr

Montr updates itself with [Sparkle](https://sparkle-project.org). The app reads its feed from

```
https://github.com/iamngoni/Montr-Control-Your-Displays/releases/latest/download/appcast.xml
```

That URL always points at the `appcast.xml` attached to the newest GitHub release. So every release must upload both the app zip and an updated `appcast.xml`. `script/release.sh` does both.

Until the first release exists, **Check for Updates…** reports that the feed couldn't be loaded. That's expected.

## One-time setup

1. **Developer ID certificate.** Install a "Developer ID Application" certificate for team `4973Y692JU` in your login keychain.
2. **Notarization profile.** Run this once:
   ```sh
   xcrun notarytool store-credentials montr-notary \
     --apple-id <apple-id> --team-id 4973Y692JU --password <app-specific-password>
   ```
3. **Sparkle signing key.** The public key is in `Info.plist` (`SUPublicEDKey`). The matching private key lives in your login keychain. Back it up somewhere safe:
   ```sh
   <DerivedData>/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle-private-key.txt
   ```
   If you lose this key, installed copies can't verify any future update.

## Cutting a release

```sh
script/release.sh 1.1.0 2
```

- The first argument is the version users see (`CFBundleShortVersionString`).
- The second is the build number (`CFBundleVersion`). Sparkle compares build numbers, so **every release must use a higher build number than the last**.

The script runs these steps:

1. Archives a Release build with those numbers.
2. Exports it with Developer ID signing.
3. Notarizes and staples it.
4. Zips the app.
5. Signs the zip and regenerates `appcast.xml`, keeping earlier entries.
6. Creates the GitHub release `v<version>` with both files attached.

## How the app checks

- The updater starts at launch, in `AppUpdater.shared`.
- It checks once a day (`SUScheduledCheckInterval`) and asks before installing anything.
- Users can turn automatic checks off in Settings → General → Updates.
- Users can check by hand from Settings or from the menu bar icon's right-click menu.
- The app isn't sandboxed (`ENABLE_APP_SANDBOX = NO`, `Montr.entitlements`), so Sparkle doesn't need its sandbox XPC services.
