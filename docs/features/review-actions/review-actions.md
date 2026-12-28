# Review actions

## Requirements

- Approve, decline and merge a pull request.
- The merge button is not active while there are merge conflicts.
- A button turns a pull request into a draft, or marks a draft as ready.

## Implementation

Built. The requests are not yet checked with a real token.

- Decline, Approve and Merge are at the bottom of the Overview tab while the pull request is open.
- **Approve** toggles on and off (`POST` and `DELETE .../approve`). GitHub cannot delete an approval, so taking it back dismisses it, which needs write access. GitHub also does not let authors approve their own pull requests, so the button is inactive there. The button and the reviewers change at once, and change back with a message if the request fails, also when the user has left the screen. It also works for someone who was not asked to review.
- **Decline** asks for confirmation, because a declined pull request can't be reopened in Bitbucket Cloud. On GitHub it closes the pull request, which can be opened again there, but not in the app. Bitbucket documents no reason field, so an optional reason is posted as a comment first. If the comment fails, nothing is declined. If declining fails after it, the next try does not post the same reason again. Closing the question, or leaving the pull request, keeps the reason.
- **Merge** opens a screen with the strategy, commit message and an option to delete the source branch. Only strategies allowed by the destination branch are shown, with its default selected. Strategies that make no commit have no message. The suggested message names who approved, as the Git site knows it.
- **Convert to draft** and **Mark as ready** are one button near the top of the Overview tab, while the pull request is open. Anyone can tap it, and the app shows the reason when the Git site refuses. The button waits until the pull request has loaded with the change. Bitbucket sends the reviewers an email when a draft is marked as ready.
- On Bitbucket, changing the draft state, the title or the description is a `PUT` of the pull request. The app first asks for its title, description, reviewers, draft state and whether the source branch gets deleted, and sends all of them with the change, because Bitbucket would remove reviewers that are not sent. GitHub has its own requests for each of these.
- Both merge buttons are inactive for a draft, which Bitbucket does not merge, and while the Git site reports conflicts. While the site has not answered about conflicts, or does not know, they stay active. Pulling down the overview checks again.
- The merge screen also shows approvals, build status and whether another rule blocks merging, but does not stop a merge because of them. The Git site decides, and the app shows its reason when it refuses.
- Decline and merge are never sent again automatically, and the user cannot leave while one is on its way. After an error, also of an approval or a change of the draft state, the app loads the pull request to see whether it was done anyway.
- Before approving or merging, the app checks that there are no newer commits than the user has seen. If there are, it loads them and asks to look at the changes first. When it cannot check, it does nothing. Seen are the commits from when the pull request opened, or from when the user last pulled down to refresh. When the app loads the pull request again by itself, that does not count.
- Merging waits for an approval that is still being sent.
- A pull request can join a merge queue instead of merging at once. The app then says so, and the pull request stays open until the site has merged it.
- GitHub merges with `PUT /pulls/{number}/merge`, where "Rebase, fast-forward" is GitHub's "Rebase and merge". The first line of the message is the title of the commit. When the branch has a merge queue, the pull request joins it, and the queue decides how it merges.
- GitHub has no option to delete the branch with the merge, so the app deletes it afterwards. If that fails, the pull request is still merged, and the branch stays. When the repository is set to delete branches, GitHub does it whatever the user wants. The option is then ticked and cannot be changed. This does not apply to branches of forks.
- On Bitbucket, response 202 means that a merge finishes later or is in a queue. The app then asks at the address that Bitbucket returned, every 2 seconds and up to 5 times, and after that reports the merge as queued.
- The number of approvals needed and merge conflicts come from `/pullrequests/{id}/mergeability/checks`. On GitHub they come from `mergeable`, `mergeStateStatus` and the rules of the branch. GitHub looks for conflicts only when somebody asks, so the app asks again up to three times. They load on their own, so the pull request shows without waiting for them.
