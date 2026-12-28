# Authentication

## Requirements

- The first provider is Bitbucket, so the app needs to authenticate with it. GitHub is the second.
- The user adds a Bitbucket API token to the app. There is no "Log in with Bitbucket" page, because that would need a server.
- Of Bitbucket, only Cloud is needed.
- Several accounts can be added, of one site or of both, and the user can switch between them.

## Implementation

Built. Checked against made-up answers and public repositories, but not yet with a real token of either site.

**Signing in**

- The user first chooses Bitbucket or GitHub. The screen lists the steps and the permissions to select, and opens the page where tokens are created. Changing the site clears the token, so that it is never sent to the other one.
- **Bitbucket** needs the user's Atlassian email and an API token. Token permissions: `read:user:bitbucket`, `read:workspace:bitbucket`, `read:repository:bitbucket`, `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`. When one is missing, the error names it if Bitbucket does.
- **GitHub** needs only a personal access token. The app recommends a classic one with `repo` and `read:org`, and the page opens with both selected. Without `read:org`, GitHub does not give the names of teams that were asked for a review. Fine-grained tokens can also be used, with read and write access to pull requests and contents (not checked), but GitHub does not let them read the results of checks, and each is for one owner. GitHub Enterprise Server is not supported.
- When GitHub refuses to merge a change of its own workflow files, a classic token can need the `workflow` permission too. The app does not ask for it, and this is not checked.
- The app checks the token with `GET /2.0/user` on Bitbucket and `GET /user` on GitHub, and stores nothing when the site does not accept it, or when the user has left the screen or chosen another account meanwhile.
- App passwords are not offered because Bitbucket has retired them.

**Choosing repositories**

- After signing in, the user picks a workspace and the repositories to follow. Bitbucket lists them at `GET /2.0/user/workspaces` and `GET /2.0/repositories/{workspace}`. GitHub has owners instead of workspaces, which are people and organizations. The app takes them from the list of all repositories that the user can see (`GET /user/repos`). Followed ones come first, then the ones that changed last. All followed repositories are in one workspace.
- Both can be changed from the account screen, which opens from the header of the pull request list. It also has Sign out.

**Several accounts**

- "Add an account" on the account screen opens the sign-in screen for one more. The other accounts are listed there too. Tapping one switches to it and opens its pull requests. The button beside it signs it out.
- One account is in use at a time, and the app opens with it after a restart. Each has its own token, workspace and followed repositories.
- With more than one account, the button in the header of the list shows the initials of the one in use. Holding it, or a screen reader, tells the email or user name too.
- Each user of a site can be there once. Adding one again gives it the new token and keeps its repositories.
- What an account has sent stays with it, also when the user switches before it is done: an approval, a comment, or a comment whose deletion waits for Undo.
- Comments that were not sent, unsaved changes to a title or description, and reasons for declining are kept for each account while the app runs. They are there again after switching back.
- The theme, the last filter, the settings of the code viewer and the [reviewed marks](../reviewed-files/reviewed-files.md) are shared by all accounts, because they belong to the phone.
- After signing out the account in use, the list of another one opens, if there is one.
- Nothing that one account has loaded shows for another, not even while that one is still loading.

**Keeping the token**

- The accounts are stored encrypted by `flutter_secure_storage`, together under one key: site, email or user name, token, name, user ID and followed repositories of each. What version 0.1.0 stored, a single Bitbucket account, is still read. They stay on this phone: Android makes no backup of the app, and on iOS the entry is for this device only.
- `SiteApi` sends a token only to the API of its own site, `api.bitbucket.org` or `api.github.com`, only over HTTPS, and never writes it to logs. When the site redirects to another one, as for large files, the request goes there without it.
- When the site answers 401, the app deletes that token. If the account is in use, the app returns to signing in with a message, and offers the other accounts there. The email or user name, the followed repositories and unsent texts stay for the same user.
- Signing out asks first, and then deletes the account and its unsent texts.

**How it works**

- `Accounts` holds all accounts and which one is in use. `SessionNotifier` changes and stores them one after another.
- `unsentProvider` holds the unsent texts of the current user. Each feature keeps its own part there.
- An action takes the `GitProvider` when it starts and uses that one until it is done, because `gitProviderProvider` gives another one after switching.
- `siteConnectionProvider` gives the `SiteConnection` of the account in use. It knows whose token it is, lists the repositories and makes the `GitProvider`. There is one for each site.
- `sessionProvider` says who is signed in, and the router opens the sign-in or repository screen when one is needed. `gitProviderProvider` follows it, so changing the account or the repositories loads everything again.
