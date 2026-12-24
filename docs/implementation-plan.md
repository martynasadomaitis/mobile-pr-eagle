# PR Eagle implementation plan

PR Eagle is a Flutter app for reviewing pull requests on a phone. Bitbucket Cloud is the first Git provider. A demo provider with made-up data drives the screens during development and tests.

Design: [PR Eagle mobile app draft](https://claude.ai/artifact/6oKunsyps1JjuFLjKzrzka)

Status: steps 1 and 3 are built. In step 2, the code viewer prototype was tried on a real phone. Its measured speed there and the Bitbucket API check are still open.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Bitbucket sign-in | The user adds their own API token | Bitbucket's OAuth needs a client secret to get and refresh tokens. A secret inside a mobile app can be extracted, so doing OAuth safely needs a server that we host. |
| Platform | Android first, iOS kept in the project | iOS builds need a Mac or a paid build service. |
| Reviewed status | Stored on the phone only | It won't sync with the Bitbucket website or another phone. |
| Bitbucket version | Bitbucket Cloud only | Self-hosted Bitbucket has a different API. |

## Features

Each feature has a document at `docs/features/<feature>/<feature>.md` with two sections:

- **Requirements**: what was requested.
- **Implementation**: how it works, with minor technical details.

Until a feature is built, its Implementation section starts with "Planned". The change that builds a feature also updates its document.

| Feature | Covers |
|---|---|
| [authentication](features/authentication/authentication.md) | Bitbucket sign-in, workspace and repository choice |
| [pull-request-list](features/pull-request-list/pull-request-list.md) | Reviewing, Mine and All open tabs |
| [pull-request-overview](features/pull-request-overview/pull-request-overview.md) | Description, reviewers, build status |
| [file-tree](features/file-tree/file-tree.md) | Changed files as a dense tree |
| [code-viewer](features/code-viewer/code-viewer.md) | Diff, full file, highlighting, zoom, selection, landscape |
| [reviewed-files](features/reviewed-files/reviewed-files.md) | Reviewed/unreviewed toggle |
| [comments](features/comments/comments.md) | View, add, edit, delete and reply |
| [review-actions](features/review-actions/review-actions.md) | Approve, decline, merge |
| [edit-pull-request](features/edit-pull-request/edit-pull-request.md) | Edit title and description |
| [demo-provider](features/demo-provider/demo-provider.md) | Made-up pull requests for testing |

## Architecture

```
lib/
  app/             start-up, routes, theme
  core/            models, diff parser, syntax highlighting
  git_providers/   GitProvider interface
    bitbucket/     Bitbucket Cloud client
    demo/          in-memory demo provider
  features/        one folder per feature, named as in docs/features
```

- Screens depend only on the `GitProvider` interface, never on Bitbucket types. Adding another provider later means adding a folder under `git_providers/`.
- `GitProvider` covers workspaces, repositories, pull requests, changed files, diffs, file content, comments and review actions.
- Failed requests are not repeated automatically, because that would hide errors and use up the request limit. The user decides when to try again.
- Each provider turns its own errors into a shared set: signed out, no permission, not found, conflict, rate limited, offline.

| Need | Choice |
|---|---|
| State | `flutter_riverpod` |
| Navigation | `go_router` |
| HTTP | `dio` |
| Token storage | `flutter_secure_storage` |
| Settings and reviewed status | `shared_preferences` |
| Markdown | `flutter_markdown_plus` (`flutter_markdown` is discontinued) |
| Opening links | `url_launcher` |
| Syntax highlighting | `re_highlight`: 194 languages. `syntax_highlight` has 15 and does not build in this project |

## Main risks

**Code viewer.** Text must be selectable across lines while the screen also supports pinch zoom, inline comments and large files. The prototype showed that Flutter's `SelectionArea` joins copied lines without line breaks and does not report which lines are selected, which commenting needs. The app therefore draws the code and handles selection itself. On the emulator, the app needs about 1–2 ms per frame for a 5,000-line file. Drawing speed and the feel of pinching and handles still need a real phone.

**Finding pull requests to review.** Bitbucket can list the pull requests a user *wrote* across a workspace, but we found no equivalent for ones they *review*. The app has to ask each repository separately, so the user picks which repositories to follow.

**Request limit.** Bitbucket allows API tokens about 1,000 repository requests per hour. The app loads line counts and build status only for visible rows, caches results by commit, and refreshes only on request or when a screen opens.

## Steps

Each step ends with something you can run.

1. **Project setup.** Create the Flutter project with the theme and fonts from the design. Run analysis and tests on GitHub for every push.
2. **Two early checks.**
   - Code viewer prototype on a real phone: a 5,000-line file scrolls and zooms smoothly, and a selection of 200 lines copies with correct line breaks and no line numbers.
   - Bitbucket API check against a test repository: the reviewer filter, editing a title without losing other fields, line numbers for inline comments, and merge responses.
3. **Read-only app on demo data.** Demo provider, list, overview and file tree, with reviewed checkboxes.
4. **Code viewer.** Faster highlighting of long files, unified diff, side by side, full file, landscape and the reviewed toggle.
   Also fix the smaller problems that code reviews left open:
   - The change track does not redraw when a comment changes height by itself.
   - A long press on the right half of a tab selects the word after it.
   - In files with Windows line breaks, a long press past the end of a line selects only the invisible line break.
   - The viewer fails if it gets a comment for a line that is not in the file.
   - The keyboard stays open when changing from Files to Overview while searching.
   - HTML in a description loses its line breaks, and HTML comments show when they are inside a line of text.
5. **Writing on demo data.** Comments, approve, decline, merge, and title and description editing.
6. **Bitbucket.** Sign-in, repository choice and the real client. The app is usable for daily work after this step.
7. **Release preparation.** Error and offline states, accessibility, app icon and signed Android build.

## Testing

- **Unit tests:** diff parser, Bitbucket response mapping, tree building, reviewed-status rules.
- **Shared provider tests:** one test suite runs against both the demo provider and the Bitbucket client with recorded responses, so the two behave alike.
- **Screen tests:** every screen runs on demo data, with image comparisons in portrait and landscape.
- **Manual check:** each step is tried on a real phone. Pinch zoom and text selection need this most.

## Differences from the design

- **Screens still to draw:** sign-in, repository choice and account, plus empty, loading and error states.
- **Decline reason:** Bitbucket documents no reason field for declining. The app posts the reason as a comment, then declines.
- **Merge strategies:** the design shows three, but Bitbucket has six. The app shows only the ones the destination branch allows.

## Not planned yet

Other Git providers, OAuth sign-in, notifications, a dark theme, creating pull requests, tasks, and requesting changes. The app still shows when another reviewer has requested changes.

## Bitbucket references

- [REST API](https://developer.atlassian.com/cloud/bitbucket/rest/intro/) and its [authentication rules](https://developer.atlassian.com/cloud/bitbucket/rest/intro/#authentication)
- [API schema](https://api.bitbucket.org/swagger.json)
- [Request limits](https://support.atlassian.com/bitbucket-cloud/docs/api-request-limits/)
