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

## Check it

```
flutter analyze
flutter test
```

## Measure code viewer speed

On a connected phone:

```
flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/code_viewer_speed_test.dart
```
