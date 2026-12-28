# Mobile Pull Request Eagle

A Flutter app for convenient reviewing of pull requests on a phone, supporting multiple git cloud providers. For now - Bitbucket Cloud and GitHub are supported with later ones to be added when a need arises.

The motivation for this project comes from the fact that currently there are many projects, where AI writes code and creates a lot of pull requests, which (still) sometimes need human attention, but the common approach is that you need a laptop to see PR code properly. However, I find myself many times in situations, where I do not have PC by my side, but I have free time for review. Since I have not found any convenient apps for PR reviewing and git-provider websites are mostly unsuitable for mobile-reviewing, I wanted to create an app where it could be as convenient as it is possible on small screen - therefore this project was born.

The project is fully AI-coded, with the approach that each requirement and its implementation is documented in `docs/features` folders.

## Screenshots

These show the app with its made-up demo data.

| Pull requests | Overview | Changed files | Diff with comments |
|---|---|---|---|
| <img src="docs/screenshots/list.png" width="200" alt="List of pull requests with filters and their status"> | <img src="docs/screenshots/overview.png" width="200" alt="Description, reviewers and checks of a pull request, with buttons to decline, approve and merge"> | <img src="docs/screenshots/files.png" width="200" alt="Tree of changed files with checkboxes for reviewed ones"> | <img src="docs/screenshots/diff.png" width="200" alt="Diff of a file with a comment below a line"> |

| Merge conflict | Image comparison | Dark theme |
|---|---|---|
| <img src="docs/screenshots/conflict.png" width="200" alt="Diff with yellow line numbers at a conflict, and the lines of the other branch"> | <img src="docs/screenshots/image.png" width="200" alt="Old image above the new one, with their sizes"> | <img src="docs/screenshots/dark.png" width="200" alt="Diff and an open comment thread in the dark theme"> |

Side by side, with the phone held sideways:

<img src="docs/screenshots/side-by-side.png" width="700" alt="Old code on the left and new code on the right">

Preview of a Markdown file, before and after the change:

<img src="docs/screenshots/markdown.png" width="700" alt="Old document on the left and new document on the right, with the changed parts coloured">

## Features

The whole review happens on the phone: find a pull request, read its changes, discuss them, and then approve, decline or merge it. Code can be zoomed with two fingers, selected and copied. Each feature has a document with its requirements and its implementation:

| Feature | Covers |
|---|---|
| [Authentication](docs/features/authentication/authentication.md) | Signing in to Bitbucket and GitHub, several accounts, workspace and repository choice |
| [Pull request list](docs/features/pull-request-list/pull-request-list.md) | Reviewing, Mine, Drafts and All open filters, search |
| [Pull request overview](docs/features/pull-request-overview/pull-request-overview.md) | Description, reviewers, build status, merge conflicts |
| [File tree](docs/features/file-tree/file-tree.md) | Changed files as a dense tree, search |
| [Code viewer](docs/features/code-viewer/code-viewer.md) | Diff, side by side, full file, highlighting, zoom, selection, wrapping, merge conflicts, images, Markdown and binary files |
| [Reviewed files](docs/features/reviewed-files/reviewed-files.md) | Marking files and folders as reviewed |
| [Comments](docs/features/comments/comments.md) | View, add, edit, delete, reply and resolve |
| [Review actions](docs/features/review-actions/review-actions.md) | Approve, decline, merge, convert to draft and mark as ready |
| [Edit pull request](docs/features/edit-pull-request/edit-pull-request.md) | Edit title and description |
| [Settings](docs/features/settings/settings.md) | Light and dark theme |
| [Demo provider](docs/features/demo-provider/demo-provider.md) | Made-up pull requests for development and tests |

## Documentation

- [Architecture](docs/architecture.md): how the app is built
- [Decisions](docs/decisions.md): what was chosen, and why
- [Release guide](docs/release.md): how to build and sign a release for Android

## Run it

Needs Flutter 3.44 and an Android phone or emulator.

```
flutter pub get
flutter run
```

To try it without an account, tap "Use demo data" on the sign-in screen. Release builds do not have this button.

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
