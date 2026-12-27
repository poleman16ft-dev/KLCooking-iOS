# KL Cooking (iOS)

Your own recipes with photos, step-by-step cook mode with timers, Google Drive backup, sharing, and import from pasted text, web links and Google Sheets. A cookbook file imports or exports your whole cookbook at once.

- Flutter (Dart) app for iPhone. Current version: see `CHANGELOG.md`. Matches Android v1.11.1.
- The Android version lives in a separate repo: [KLCooking-Android](https://github.com/poleman16ft-dev/KLCooking-Android). **Every change made to one app is made to the other.**
- Same recipe file format as Android, so recipes sync between phones through Google Drive (folder "KL Cooking").

## Get the app on an iPhone
The build runs on Codemagic (same method as KL Goals) and makes an unsigned `.ipa` for sideloading:
1. In Codemagic, add this repo and run the `ios-test-build` workflow (`codemagic.yaml`).
2. The `.ipa` is emailed and also saved on the `ipa-builds` branch of this repo.
3. Install it with AltStore / Sideloadly like KL Goals.

## Google Drive sign-in (optional)
See `docs/IOS-SETUP.md`. Everything else (recipes, photos, cook mode, text/link/public-sheet import, cookbook files) works without it.

## Develop
```
flutter pub get
flutter analyze
flutter test        # 60 tests: parser, sheets, cookbook, sync, storage, timers, screens
```
iOS itself can only be compiled on a Mac (Codemagic does this).

## Android parity
Everything in Android v1.11 is here except: the "setup sheet" auto-creation and reading (Android-only helper for entering the API key and web address), the crash-report screen, and receiving shared text/links from other apps (Android share target). Paste, link and sheet import work from inside the app on both.
