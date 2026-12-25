# Review actions

## Requirements

- Approve, decline and merge a pull request.

## Implementation

Built on demo data. The Bitbucket requests below are planned.

- Decline, Approve and Merge are at the bottom of the Overview tab while the pull request is open.
- **Approve** toggles on and off (`POST` and `DELETE .../approve`). The button and the reviewers change at once, and change back with a message if the request fails, also when the user has left the screen. It also works for someone who was not asked to review.
- **Decline** asks for confirmation, because a declined pull request can't be reopened in Bitbucket Cloud. Bitbucket documents no reason field, so an optional reason is posted as a comment first. If the comment fails, nothing is declined. If declining fails after it, the next try does not post the same reason again. Closing the question, or leaving the pull request, keeps the reason.
- **Merge** opens a screen with the strategy, commit message and an option to delete the source branch. Only strategies allowed by the destination branch are shown, with its default selected. Strategies that make no commit have no message. The suggested message names who approved, as the Git site knows it.
- The merge screen shows approvals, build status and conflicts, but does not stop a merge because of them. The Git site decides, and the app shows its reason when it refuses.
- Decline and merge are never sent again automatically, and the user cannot leave while one is on its way. After an error, also of an approval, the app loads the pull request to see whether it was done anyway.
- Merging waits for an approval that is still being sent.
- A pull request can join a merge queue instead of merging at once. The app then says so, and the pull request stays open until the site has merged it.
- Planned for Bitbucket: response 202 means that a merge finishes later or is in a queue. The Bitbucket client checks the status address that Bitbucket returned for a short time, and then reports it as queued.
