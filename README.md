# 📸 SnapShot Pro

Professional Beauty Camera App with AR Stickers and Multi-language Support.

## Features
- 📷 Front & Back Camera
- 🎨 11 Professional Filters
- 💄 Beauty Effects
- 🌍 6 Languages (AR, EN, FR, DE, ES, PT)

## Android platform support
- Minimum Android version: Android 9 (API 28).
- Android 15 (API 35) and newer versions supported.
- ABI: ARM64 only (`arm64-v8a`).
- Android target SDK: 35.

## iOS platform support
- Planned for a later development phase.
- Intended deployment range: iOS 13 through iOS 18.
- The current repository does not yet contain the iOS/Xcode project or a configured iOS build workflow. Do not treat iOS as currently buildable.

## Installation
```bash
flutter pub get
flutter run
```

## Build Android ARM64
```bash
flutter build apk --release --target-platform android-arm64
```

## License
MIT License - see LICENSE file
