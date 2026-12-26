# PR Eagle

A Flutter app for reviewing pull requests on a phone. Bitbucket Cloud is the first Git provider.

- [Implementation plan](docs/implementation-plan.md)
- [Feature documents](docs/features/)

## Run it

Needs Flutter 3.44 and an Android phone or emulator.

```
flutter pub get
flutter run
```

## Release it

See [the release guide](docs/release.md).

## Check it

```
flutter analyze
flutter test
```

Some tests compare screens with the images in `test/screens/images/`. After an intended change, update them and look at the result:

```
flutter test --update-goldens test/screens/images_test.dart
```

## Measure code viewer speed

On a connected phone:

```
flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/code_viewer_speed_test.dart
```
