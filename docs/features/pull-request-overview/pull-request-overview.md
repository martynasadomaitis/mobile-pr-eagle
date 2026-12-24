# Pull request overview

## Requirements

- See a pull request's title, description and state.
- Reach approve, decline and merge from here.

## Implementation

Built for reading, on demo data. The Comments tab, the pencil button and the Decline, Approve and Merge buttons come in step 5 of the plan.

- Three tabs: Overview, Files and Comments. The full title shows in Overview, and one line of it in the other tabs. On a phone held sideways, the header is one line, and the full title scrolls with the Overview. A pencil button opens title and description editing.
- Overview shows author, age, branches, description, reviewers with their status, builds and merge conflicts.
- The description is drawn from its Markdown source. Links open in the browser, and only web links do. Images show their description only, because images on Bitbucket need the user's sign-in. Blocks of HTML show as they were typed, and HTML comments stay hidden.
- Details, builds and conflicts load separately, so a slow build request does not hold up the page. Each can be tried again on its own, and an old result is not shown as current when that fails.
- Planned: Decline, Approve and Merge stay fixed at the bottom, within thumb reach. See [review actions](../review-actions/review-actions.md).
