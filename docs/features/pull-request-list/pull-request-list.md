# Pull request list

## Requirements

- See a list of pull requests.
- Fully adapted to mobile.

## Implementation

Built on demo data. The Bitbucket requests below are planned.

- Three tabs: Reviewing, Mine and All open. The workspace name and search are in the header. Search looks at the title, repository, number and author of the pull requests in the current tab.
- Each row shows title, repository, number, age, status, lines added and removed, and comment count.
- **Mine** uses `GET /workspaces/{workspace}/pullrequests/{user}`, which returns pull requests the user wrote.
- **Reviewing** and **All open** ask each followed repository for its open pull requests. Reviewing filters by the user's ID as reviewer; the exact filter is confirmed in step 2 of the plan.
- Row status comes from reviewer states and build results. The most urgent one is shown, such as "Build failed" or "Needs your review". "Ready to merge" appears only when the builds have passed, there are enough approvals and there are no merge conflicts. Conflicts are checked only for pull requests that are otherwise ready.
- Line counts and build results need extra requests, so they load only for visible rows and are cached by commit.
- Pull down to refresh. The old list stays while fresh data loads, and also when loading fails, with a message at the bottom.
- On a phone held sideways, the header shrinks to one row.
