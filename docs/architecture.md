# Architecture

PR Eagle is a Flutter app without a server of its own. It talks directly to the Git site, and keeps its settings, the accounts and the reviewed marks on the phone.

This page is the overview. How each feature works is in its own document, listed in [the readme](../README.md#features). Why things are the way they are is in [Decisions](decisions.md).

## Layers

```mermaid
flowchart TD
  features["features/<br>screens and their logic"]
  app["app/<br>theme, routes, shared widgets"]
  interface["git_providers/<br>GitProvider, Riverpod providers, session"]
  bitbucket["bitbucket/"]
  github["github/"]
  demo["demo/"]
  core["core/<br>models, diff, conflicts, Markdown, highlighting"]
  site[("Bitbucket Cloud")]
  githubSite[("GitHub")]

  features --> app
  features --> interface
  features --> core
  interface --> bitbucket --> site
  interface --> github --> githubSite
  interface --> demo
  interface --> core
```

```
lib/
  main.dart        start-up: reads the accounts and the settings, then shows the app
  app/             theme, routes and shared widgets
  core/            models, diff parser, merge conflicts, Markdown and syntax highlighting
  git_providers/   the GitProvider interface, the Riverpod providers and the session
    bitbucket/     Bitbucket Cloud client
    github/        GitHub client
    demo/          made-up pull requests in memory
  features/        one folder per feature, named as in docs/features
```

- `core/` depends on no other folder, and has no screens or requests.
- `git_providers/` depends only on `core/`.
- `app/` and `features/` use each other: the routes open the screens, and the screens use the theme, the paths and the shared widgets.

## Git providers

Screens use only the `GitProvider` interface and the models in `core/`, never the types of a Git site. The interface covers pull requests, changed files, diffs, file content, conflicts, builds, comments and review actions. The one exception is the menu with demo options, which needs the demo provider itself.

- **Bitbucket** (`BitbucketGitProvider`): `BitbucketApi` sends the requests and follows pages. `BitbucketMapping` turns the answers into models.
- **GitHub** (`GitHubGitProvider`): `GitHubApi` and `GitHubMapping` do the same. Lists, comments and some actions use GitHub's GraphQL API, with the queries in `github_queries.dart`. Files, diffs and the other actions use its REST API.
- **Demo** (`DemoGitProvider`): keeps everything in memory. It is for development and tests. See [demo provider](features/demo-provider/demo-provider.md).

`SiteApi` is what the clients share: sending the token only to its own site, redirects, time limits, how many requests run at once, and turning errors into a `GitException`. `OpenPullRequests` loads the list from all followed repositories and sorts it into tabs.

Around the pull requests, each site has a `SiteConnection`. It knows whose token it is, lists workspaces and repositories, and makes the `GitProvider`.

To add another Git site:

1. Add it to `GitSite`.
2. Add a folder under `git_providers/` that implements `GitProvider` and `SiteConnection`.
3. Run the shared provider tests against it.
4. Describe in `sign_in_screen.dart` how to get a token.

## State and data flow

Riverpod holds the state. A typical path, from the bottom up:

1. `sessionProvider` knows the accounts and which one is in use, or that the demo is on.
2. `gitProviderProvider` gives the `GitProvider` for that session. Changing the account or the repositories makes a new one, so everything loads again.
3. The providers in `git_providers/providers.dart` load data from it, such as `pullRequestsProvider`, `pullRequestProvider`, `changedFilesProvider` and `fileDiffProvider`.
4. Screens watch these and draw what has loaded.

Changes go the other way. An action takes the `GitProvider` when it starts and keeps it, so that it is done by the same account even when the user switches meanwhile. A notifier such as `ReviewActions` sends the change, and then makes the affected providers load again. After an error, it first checks whether the change was done anyway, because only the answer may have been lost. Approvals, comments and resolved threads show before the Git site has answered, and go back or show the reason when sending fails.

Diffs, file contents and line counts belong to one commit (`Revision`). They cannot change, so they are kept in memory. Builds, conflicts and comments can change, and load again when a pull request opens or is refreshed.

## Errors

- Every provider method throws a `GitException` with one shared kind: signed out, no permission, not found, conflict, rate limited, offline, too large, or refused. It can also have the reason in the words of the Git site.
- Failed requests are not repeated automatically.
- A screen that cannot load says why and offers "Try again". What was loaded before stays on screen when loading it again fails.
- When the site no longer accepts the token of the account in use, the app returns to signing in.

## Navigation

`go_router` holds the routes, in `app/router.dart`. Each screen has a path, such as `/pull-requests/acme-pay/billing-api/482/file?path=src/main.ts`. The router opens the sign-in or the repository screen when the session needs one.

## What the phone keeps

| What | Where |
|---|---|
| Accounts: site, email or user name, token and followed repositories of each | `flutter_secure_storage`, encrypted |
| Theme, last filter and code viewer settings | `shared_preferences` |
| Reviewed marks, until a pull request was not opened for 90 days | `shared_preferences` |

Pull requests and code are only in memory. Without a connection, the app cannot load anything new. Android makes no backup of the app's data.

## Code viewer

The [code viewer](features/code-viewer/code-viewer.md) is the largest part.

1. The Git provider gives the diff of a file and the whole file. `FileDiff` turns the diff into blocks and lines.
2. `file_page.dart` arranges the lines for the chosen layout: unified, side by side or full file.
3. `highlighter.dart` finds the colours of the whole file, in the background. Plain text shows until then.
4. `CodeView` draws the lines on a canvas, and handles zoom, scrolling and selection itself. All lines of text have the same height, so the place of each one is known, and only the visible ones are built.

Images, Markdown documents and other binary files have their own comparisons in the same folder.

## Packages

| Need | Package |
|---|---|
| State | `flutter_riverpod` |
| Navigation | `go_router` |
| HTTP | `http` |
| Token storage | `flutter_secure_storage` |
| Settings and reviewed marks | `shared_preferences` |
| Markdown | `markdown`, `flutter_markdown_plus` |
| SVG images | `flutter_svg` |
| Opening links | `url_launcher` |
| Syntax highlighting | `re_highlight`, as a [patched copy](../third_party/re_highlight/README.md) |

## Tests

| Kind | Where | What |
|---|---|---|
| Unit | `test/core/`, `test/app/`, `test/features/` | Diffs, conflicts, Markdown, file tree, reviewed marks and other logic |
| Shared provider tests | `test/git_providers/` | One suite runs against the demo and the clients of both sites, so that all behave alike. `FakeBitbucket` and `FakeGitHub` answer requests like these sites do |
| Screens | `test/screens/` | Every screen on demo data, also when requests fail |
| Images | `test/screens/images_test.dart` | Compares screens with stored images, in portrait and landscape |
| Accessibility | `test/screens/accessibility_test.dart` | Names and sizes of all buttons |
| Speed | `integration_test/` | Drawing speed of the code viewer, on a connected phone |

GitHub checks the format, the analysis and the tests on every push and pull request.

## Feature documents

Each feature has a document at `docs/features/<feature>/<feature>.md` with two sections:

- **Requirements**: what was requested.
- **Implementation**: how it works. Until a feature is built, it starts with "Planned".

The change that builds or changes a feature also updates its document.

## Bitbucket references

- [REST API](https://developer.atlassian.com/cloud/bitbucket/rest/intro/) and its [authentication rules](https://developer.atlassian.com/cloud/bitbucket/rest/intro/#authentication)
- [API schema](https://api.bitbucket.org/swagger.json)
- [Request limits](https://support.atlassian.com/bitbucket-cloud/docs/api-request-limits/)

## GitHub references

- [REST API](https://docs.github.com/en/rest) and [GraphQL API](https://docs.github.com/en/graphql)
- [GraphQL schema](https://docs.github.com/public/fpt/schema.docs.graphql), which the queries were checked against
- [Permissions of fine-grained tokens](https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens)
- [Request limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)
