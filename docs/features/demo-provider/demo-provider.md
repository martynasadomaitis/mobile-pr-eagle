# Demo provider

## Requirements

- For testing, create a bogus pull request Git provider to test the screens.

## Implementation

Planned, not built yet.

- `DemoGitProvider` implements the same `GitProvider` interface as Bitbucket, so screens run unchanged. It keeps everything in memory and never uses the network.
- "Use demo data" on the sign-in screen opens it. It exists only in development builds.
- Actions work: comments, approvals, edits and merges change the data. Restarting the app resets it.
- The main pull request matches the design (`billing-api #482`). Others cover difficult cases:
  - no pull requests, no comments, and a thread of 100 comments
  - failed build, merge conflict, changes requested
  - added, deleted, renamed and binary files
  - a 5,000-line file, very long lines, and non-Latin text
  - outdated comments, and very long titles and names
- A developer menu can slow down responses or make the next request fail: offline, signed out, no permission, conflict or rate limited.
- Automated screen tests use the same data with no delay. The shared provider tests keep its behaviour in line with the Bitbucket client.
