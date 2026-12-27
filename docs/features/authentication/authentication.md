# Authentication

## Requirements

- The first provider is Bitbucket, so the app needs to authenticate with it.
- The user adds a Bitbucket API token to the app. There is no "Log in with Bitbucket" page, because that would need a server.
- Only Bitbucket Cloud is needed.
- Several accounts can be added, and the user can switch between them.

## Implementation

Built. Checked against made-up answers and public repositories, but not yet with a real token.

**Signing in**

- The user signs in with their Atlassian email and a Bitbucket API token. The screen lists the steps and the permissions to select, and opens the page where tokens are created.
- Token permissions: `read:user:bitbucket`, `read:workspace:bitbucket`, `read:repository:bitbucket`, `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`. When one is missing, the error names it if Bitbucket does.
- The app checks the token with `GET /2.0/user` and stores nothing when Bitbucket does not accept it, or when the user has left the screen or chosen another account meanwhile.
- App passwords are not offered because Bitbucket has retired them.

**Choosing repositories**

- After signing in, the user picks a workspace (`GET /2.0/user/workspaces`) and the repositories to follow (`GET /2.0/repositories/{workspace}`). Followed ones come first, then the ones that changed last. All followed repositories are in one workspace.
- Both can be changed from the account screen, which opens from the header of the pull request list. It also has Sign out.

**Several accounts**

- "Add an account" on the account screen opens the sign-in screen for one more. The other accounts are listed there too. Tapping one switches to it and opens its pull requests. The button beside it signs it out.
- One account is in use at a time, and the app opens with it after a restart. Each has its own token, workspace and followed repositories.
- With more than one account, the button in the header of the list shows the initials of the one in use. Holding it, or a screen reader, tells the email too.
- Each Bitbucket user can be there once. Adding one again gives it the new token and keeps its repositories.
- What an account has sent stays with it, also when the user switches before it is done: an approval, a comment, or a comment whose deletion waits for Undo.
- Comments that were not sent, unsaved changes to a title or description, and reasons for declining are kept for each account while the app runs. They are there again after switching back.
- The theme, the last filter, the settings of the code viewer and the [reviewed marks](../reviewed-files/reviewed-files.md) are shared by all accounts, because they belong to the phone.
- After signing out the account in use, the list of another one opens, if there is one.
- Nothing that one account has loaded shows for another, not even while that one is still loading.

**Keeping the token**

- The accounts are stored encrypted by `flutter_secure_storage`, together under one key: email, token, name, user ID and followed repositories of each. The single account that version 0.1.0 stored is still read. They stay on this phone: Android makes no backup of the app, and on iOS the entry is for this device only.
- `BitbucketApi` sends the token only to `api.bitbucket.org`, only over HTTPS, and never writes it to logs. When Bitbucket redirects to another site, as for large files, the request goes there without it.
- When Bitbucket answers 401, the app deletes that token. If the account is in use, the app returns to signing in with a message, and offers the other accounts there. The email, the followed repositories and unsent texts stay for the same user.
- Signing out asks first, and then deletes the account and its unsent texts.

**How it works**

- `Accounts` holds all accounts and which one is in use. `SessionNotifier` changes and stores them one after another.
- `unsentProvider` holds the unsent texts of the current user. Each feature keeps its own part there.
- An action takes the `GitProvider` when it starts and uses that one until it is done, because `gitProviderProvider` gives another one after switching.
- `sessionProvider` says who is signed in, and the router opens the sign-in or repository screen when one is needed. `gitProviderProvider` follows it, so changing the account or the repositories loads everything again.
