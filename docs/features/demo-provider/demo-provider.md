# Demo provider

## Requirements

- For testing, create a bogus pull request Git provider to test the screens.

## Implementation

Built for reading pull requests. Actions such as comments and approvals are planned.

- `DemoGitProvider` implements the same `GitProvider` interface as Bitbucket, so screens run unchanged. It keeps everything in memory and never uses the network.
- The app always uses it until Bitbucket is added. After that, "Use demo data" on the sign-in screen opens it, in development builds only.
- Planned: actions work, so comments, approvals, edits and merges change the data. Restarting the app resets it.
- The pull requests from the design are included, such as `billing-api #482`. Others cover difficult cases:
  - no reviewers, no description, no builds and no changed files
  - failed build, merge conflict, changes requested
  - added, deleted, renamed and binary files, and a pull request with 308 files
  - very long titles, names and paths, and non-Latin text
  - a file of 5,000 lines, one that is too large to show, long lines, Windows line breaks, and a file without a line break at its end
  - planned with comments: long threads and outdated comments
- `billing-api #482` has files written by hand. The others are generated from their number of added and removed lines (`demo_files.dart`). Each file is stored once, as lines with a space, plus or minus, so its diff, content and counts always agree.
- The bug button above the list opens the demo options: slow responses, no pull requests, or making the next request fail as offline, signed out, no permission, not found, conflict or rate limited.
- Automated screen tests use the same data with no delay. The tests in `test/git_providers/git_provider_tests.dart` will also run against the Bitbucket client, so the two behave alike.
