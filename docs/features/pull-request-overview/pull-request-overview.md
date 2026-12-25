# Pull request overview

## Requirements

- See a pull request's title, description and state.
- Reach approve, decline and merge from here.
- The same narrow toolbar as in the code viewer, also without the phone's status bar in landscape.

## Implementation

Built for reading, on demo data. The Comments tab, the pencil button and the Decline, Approve and Merge buttons come in step 5 of the plan.

- Three tabs: Overview, Files and Comments. The toolbar has two rows of 40 px in portrait and one in landscape. In the overview it shows the repository and number, because the full title and the branches are at the top of the page. In the other tabs it shows one line of the title.
- The toolbar hides while scrolling down. It returns on scrolling up and at both ends of the page. In the Files tab, the file search moves with it.
- Planned: a pencil button in the toolbar opens title and description editing.
- Overview shows author, age, branches, description, reviewers with their status, builds and merge conflicts.
- The description is drawn from its Markdown source. Links open in the browser, and only web links do. Images show their description only, because images on Bitbucket need the user's sign-in. Blocks of HTML show as they were typed, and HTML comments stay hidden.
- Details, builds and conflicts load separately, so a slow build request does not hold up the page. Each can be tried again on its own, and an old result is not shown as current when that fails.
- Planned: Decline, Approve and Merge stay fixed at the bottom, within thumb reach. See [review actions](../review-actions/review-actions.md).
