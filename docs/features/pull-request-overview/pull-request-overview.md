# Pull request overview

## Requirements

- See a pull request's title, description and state.
- Reach approve, decline and merge from here.
- The same narrow toolbar as in the code viewer, also without the phone's status bar in landscape.

## Implementation

Built.

- Three tabs: Overview, Files and [Comments](../comments/comments.md). The toolbar has two rows of 40 px in portrait and one in landscape. In the overview it shows the repository and number, because the full title and the branches are at the top of the page. In the other tabs it shows one line of the title.
- The toolbar hides while scrolling down. It returns on scrolling up and at both ends of the page. Small movements change nothing, as in the [code viewer](../code-viewer/code-viewer.md). In the Files tab, the file search moves with it.
- A pencil button in the toolbar opens [title and description editing](../edit-pull-request/edit-pull-request.md).
- Beside the author and age, or below them when there is no room, is the button that makes it a draft or marks it as ready. See [review actions](../review-actions/review-actions.md).
- Overview shows author, age, branches, description, reviewers with their status, builds and, while it is open, merge conflicts with the number of files that have them.
- The description is drawn from its Markdown source. Links open in the browser, and only web links do. Images show their description only, because images on a Git site can need the user's sign-in. Blocks of HTML show as they were typed, and HTML comments stay hidden.
- Details, builds and conflicts load separately, so a slow build request does not hold up the page. Each can be tried again on its own, and an old result is not shown as current when that fails. When the details fail to load again, the page keeps the old ones and says so at the top.
- Decline, Approve and Merge stay fixed at the bottom of the Overview tab, within thumb reach. See [review actions](../review-actions/review-actions.md).
