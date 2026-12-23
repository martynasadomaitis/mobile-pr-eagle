# Pull request list

## Requirements

- See a list of pull requests.
- Fully adapted to mobile.

## Implementation

Planned, not built yet.

- Three tabs: Reviewing, Mine and All open. The workspace name and search are in the header.
- Each row shows title, repository, number, age, status, lines added and removed, and comment count.
- **Mine** uses `GET /workspaces/{workspace}/pullrequests/{user}`, which returns pull requests the user wrote.
- **Reviewing** and **All open** ask each followed repository for its open pull requests. Reviewing filters by the user's ID as reviewer; the exact filter is confirmed in step 2 of the plan.
- Row status comes from reviewer states and build results. The most urgent one is shown, such as "Build failed" or "Needs your review".
- Line counts and build results need extra requests, so they load only for visible rows and are cached by commit.
- Pull down to refresh. The last loaded list appears first while fresh data loads.
