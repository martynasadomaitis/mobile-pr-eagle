# Authentication

## Requirements

- The first provider is Bitbucket, so the app needs to authenticate with it.
- The user adds a Bitbucket API token to the app. There is no "Log in with Bitbucket" page, because that would need a server.
- Only Bitbucket Cloud is needed.

## Implementation

Built. Checked against made-up answers and public repositories, but not yet with a real token.

**Signing in**

- The user signs in with their Atlassian email and a Bitbucket API token. The screen lists the steps and the permissions to select, and opens the page where tokens are created.
- Token permissions: `read:user:bitbucket`, `read:workspace:bitbucket`, `read:repository:bitbucket`, `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`. When one is missing, the error names it if Bitbucket does.
- The app checks the token with `GET /2.0/user` and stores nothing when Bitbucket does not accept it.
- App passwords are not offered because Bitbucket has retired them.

**Choosing repositories**

- After signing in, the user picks a workspace (`GET /2.0/user/workspaces`) and the repositories to follow (`GET /2.0/repositories/{workspace}`). Followed ones come first, then the ones that changed last. All followed repositories are in one workspace.
- Both can be changed from the account screen, which opens from the header of the pull request list. It also has Sign out.

**Keeping the token**

- The account is stored encrypted by `flutter_secure_storage`, under one key: email, token, name, user ID and followed repositories. It stays on this phone: Android makes no backup of the app, and on iOS the entry is for this device only.
- `BitbucketApi` sends the token only to `api.bitbucket.org`, only over HTTPS, and never writes it to logs. When Bitbucket redirects to another site, as for large files, the request goes there without it.
- When Bitbucket answers 401, the app deletes the token and returns to signing in with a message. The email and the followed repositories stay for the same user, and so do unsent comments while the app runs. Another user finds none of them. However, unsaved changes to a title or description are lost.
- Signing out asks first, and then deletes the account and unsent texts.

**How it works**

- `sessionProvider` says who is signed in, and the router opens the sign-in or repository screen when one is needed. `gitProviderProvider` follows it, so changing the account or the repositories loads everything again.
