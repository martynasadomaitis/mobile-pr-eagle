# Decisions

What was chosen for PR Eagle, and why. How the parts fit together is in [Architecture](architecture.md).

## Product

| Decision | Choice | Why |
|---|---|---|
| Platform | Android first, iOS kept in the project | iOS builds need a Mac or a paid build service. |
| Git sites | Bitbucket Cloud first, then github.com | Self-hosted Bitbucket has a different API. GitHub Enterprise Server is not supported either. |
| Signing in | The user adds their own API token | Bitbucket's OAuth needs a client secret to get and refresh tokens. A secret inside a mobile app can be extracted, so doing OAuth safely needs a server that we host. |
| Signing in to GitHub | Also a token of the user | GitHub's device flow would work without a server or a secret, but the app must be registered at GitHub first. It can be added later. |
| Kind of GitHub token | A classic one is recommended | Fine-grained tokens cannot read the results of checks, and each is for one owner. A classic one gives access to everything the user can reach, so it is the wider permission. |
| Several accounts | One is in use at a time | Lists, approvals and comments always belong to one account, so it is clear who acts. |
| Reviewed marks | Stored on the phone only | We found no Bitbucket API for them. They do not sync with the website or another phone. |
| Finding pull requests to review | The user picks the repositories to follow | Bitbucket can list the pull requests that a user *wrote* across a workspace, but we found no equivalent for ones they *review*. The app has to ask each repository separately. |
| Drafts | A filter of their own, and also in the other filters | Nothing disappears from Reviewing or Mine when it becomes a draft. |
| Reason for declining | Posted as a comment, before declining | Bitbucket documents no field for a reason. |
| Merge strategies | Only the ones that the destination branch allows | Bitbucket has six, and would refuse the others. |

## Technology

| Decision | Choice | Why |
|---|---|---|
| Drawing code | The app draws the code and handles selection itself | A prototype showed that Flutter's `SelectionArea` joins copied lines without line breaks. It also does not report which lines are selected, which commenting needs. |
| Syntax highlighting | A [patched copy](../third_party/re_highlight/README.md) of `re_highlight` | The published version is very slow for long files. `syntax_highlight` has only 15 languages and does not build in this project. |
| Markdown | `flutter_markdown_plus` | `flutter_markdown` is discontinued. |
| GitHub's two APIs | GraphQL where it has what the app needs, otherwise REST | Only GraphQL has threads that can be resolved, drafts and the state of reviews. Only REST has diffs and merges with GitHub's own reasons for refusing. |
| Files with merge conflicts on GitHub | The app compares the changes of both branches | GitHub tells only that there are conflicts. |
| Places of merge conflicts | The app works them out from the changes of both branches | Bitbucket tells which files conflict, but not where. |
| Failed requests | Not repeated automatically | That would hide errors and use up the request limit. The user decides when to try again. |
| Request limit | Load little, and keep it | Bitbucket allows API tokens about 1,000 repository requests per hour. The app loads line counts and builds only for visible rows, keeps results by commit, and refreshes only on request or when a screen opens. |
| Use without a connection | Not supported | Only settings, the accounts and reviewed marks are stored. |

## Design

| Decision | Choice | Why |
|---|---|---|
| Size of buttons | At least 28 px high and wide | Android recommends 48, but dense screens were requested. A test checks the size and the name of every button. Screens also fit text at twice the size. |
| Dark theme | Own colours for the app and the code | The first design was light only. |

## Still open

- The GitHub client reads the files of public pull requests correctly, and its queries fit GitHub's published schema. The answers to these queries, signing in, private repositories and everything that writes to GitHub are not checked with a real token yet.
- The Bitbucket client reads public repositories correctly. Signing in with a real token, private repositories and everything that writes to Bitbucket are not checked yet.
- The speed of the code viewer is measured on the emulator only, where a 5,000-line file needs about 1–2 ms per frame. It still has to be measured on a real phone.

## Not planned yet

More Git sites, OAuth sign-in, notifications, creating pull requests, tasks, and requesting changes. The app still shows when another reviewer has requested changes.
