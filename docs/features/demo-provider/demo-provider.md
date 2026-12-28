# Demo provider

## Requirements

- For testing, create a bogus pull request Git provider to test the screens.

## Implementation

Built.

- `DemoGitProvider` implements the same `GitProvider` interface as Bitbucket and GitHub, so screens run unchanged. It keeps everything in memory and never uses the network.
- "Use demo data" on the sign-in screen opens it, in development builds only. The account screen has "Leave the demo", and so does restarting the app.
- Actions work: comments, approvals, edits, drafts, declining and merging change the data. Restarting the app resets it. Like Bitbucket can, it refuses to merge a draft, and when approvals are missing or there are conflicts.
- The pull requests from the design are included, such as `billing-api #482`. Others cover difficult cases:
  - no reviewers, no description, no builds and no changed files
  - failed build, merge conflict, changes requested, and drafts
  - added, deleted, renamed and binary files, and a pull request with 310 files
  - very long titles, names and paths, and non-Latin text
  - images, an SVG file and a font that changed, and a file with everything in one line
  - a file of 5,000 lines, one that is too large to show, long lines, Windows line breaks, and a file without a line break at its end
  - 100 comments with a long thread, comments with wide tables and code, and outdated and deleted comments, comments on removed lines and on a whole file
- `billing-api #482` has files written by hand. The others are generated from their number of added and removed lines (`demo_files.dart`). Each file is stored once, as lines with a space, plus or minus, so its diff, content and counts always agree.
- The bug button above the list opens the demo options: slow responses, no pull requests, or making the next request fail as offline, signed out, no permission, not found, conflict or rate limited. With "Merge queue" on, merging takes 5 seconds, as in a queue.
- Automated screen tests use the same data with no delay. The tests in `test/git_providers/git_provider_tests.dart` also run against the Bitbucket and GitHub clients, so that all behave alike. For that, `FakeBitbucket` and `FakeGitHub` answer requests like these sites do, with the data of the demo.
