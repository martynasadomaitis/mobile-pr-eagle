# Pull request list

## Requirements

- See a list of pull requests.
- Fully adapted to mobile.
- The app reopens with the filter that was selected last.
- There is a filter for draft pull requests.

## Implementation

Built.

- Four tabs: Reviewing, Mine, Drafts and All open. Where they do not fit, they scroll sideways, and the chosen one is brought into sight. The workspace name, search, [settings](../settings/settings.md) and the [account](../authentication/authentication.md) are in the header. Search looks at the title, repository, number and author of the pull requests in the current tab.
- The chosen tab is kept on the phone (`pullRequestTabProvider`). Before anyone chooses, it is Reviewing. The search is not kept.
- Each row shows title, repository, number, age, status, lines added and removed, and comment count.
- The app asks each followed repository for its open pull requests, once for all tabs. **Reviewing** has those where the user is a reviewer, and on GitHub also those that a team of the user has to review, **Mine** those that the user wrote, and **Drafts** those that are a draft, whoever wrote them. Drafts are also in the other tabs.
- If a followed repository can no longer be seen, the list says which one, instead of leaving out its pull requests without a word.
- GitHub forgets that somebody was asked as soon as they have reviewed. The app therefore also reads who was ever asked, so that a pull request stays in Reviewing after the user approved it or commented on it.
- Requests name the fields they need, because a full answer is many times larger.
- Row status comes from reviewer states and build results. The most urgent one is shown, such as "Build failed" or "Needs your review". "Ready to merge" appears only when the builds have passed, there are enough approvals, there are no merge conflicts and no other rule of the site stands in the way. If one does, such as open tasks, it says "Merge blocked". Drafts say "Draft". Approvals needed and conflicts are one more request, sent only when nothing more urgent is known.
- Line counts and build results need extra requests, so they load only for visible rows and are cached by commit.
- Pull down to refresh. The old list stays while fresh data loads, and also when loading fails, with a message at the bottom.
- On a phone held sideways, the header shrinks to one row.
