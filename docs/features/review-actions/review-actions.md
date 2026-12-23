# Review actions

## Requirements

- Approve, decline and merge a pull request.

## Implementation

Planned, not built yet.

- **Approve** toggles on and off (`POST` and `DELETE .../approve`). The button changes at once and reverts if the request fails.
- **Decline** asks for confirmation, because a declined pull request can't be reopened in Bitbucket Cloud. Bitbucket documents no reason field, so an optional reason is posted as a comment first. If the comment fails, nothing is declined.
- **Merge** opens a screen with the strategy, commit message and an option to delete the source branch. Only strategies allowed by the destination branch are shown, with its default selected.
- Merge shows approvals, build status and conflicts, but Bitbucket makes the final decision. If it refuses, the app shows its reason.
- Some merges finish later or join a merge queue (response 202). The app then shows "Merging" and checks the status address that Bitbucket returned.
- Decline and merge are never retried automatically. After a timeout, the app reloads the pull request to see what happened.
