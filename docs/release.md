# Release build for Android

## Once: make your key

Android only installs an update that is signed with the same key as the version before. Without this key you can never update the app, so keep a copy of the file and its password in a safe place, outside the project.

```
mkdir -p ~/keys
keytool -genkeypair -keystore ~/keys/pr-eagle.jks -alias pr-eagle -keyalg RSA -keysize 4096 -validity 10000
```

It asks for a password and a name. Then create `android/key.properties`, which Git ignores:

```
storeFile=/home/you/keys/pr-eagle.jks
storePassword=your password
keyAlias=pr-eagle
keyPassword=your password
```

Without this file, release builds are signed with the debug key, and nothing warns about it. Step 4 below checks this.

## For every release

1. Raise the version in `pubspec.yaml`, such as `0.2.0+2`. The number after `+` has to grow every time.
2. Run the checks from [the readme](../README.md#check-it).
3. Build:

   ```
   flutter build apk --release --split-per-abi
   ```

4. Check that it has your key. The first line has to show the name that you gave, not `CN=Android Debug`:

   ```
   ~/Android/Sdk/build-tools/36.0.0/apksigner verify --print-certs build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
   ```

5. Install it on a phone:

   ```
   adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
   ```

   A version with another key, such as one from `flutter run`, has to be uninstalled first. That also deletes the token, the settings and the reviewed marks from the phone.

For Google Play, build `flutter build appbundle --release` instead.

## iOS

The iOS project is only kept working. Before a release there, it needs signing, and an icon of 1024 px without transparency, which `make_icons.dart` cannot write.

## Icon

The icon is the eagle's face from the app's header. After changing it in `lib/app/widgets/eagle.dart`, run `flutter test tool/make_icons.dart`. That writes:

- the images for iOS, and for Android before version 8
- `ic_launcher_foreground.xml` for newer Android, and `ic_launcher_monochrome.xml` for icons in the colours of the wallpaper

Android 12 and later also show the icon while the app starts.
