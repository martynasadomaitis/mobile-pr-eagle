# Authentication

## Requirements

- The first provider is Bitbucket, so the app needs to authenticate with it.
- The user adds a Bitbucket API token to the app. There is no "Log in with Bitbucket" page, because that would need a server.
- Only Bitbucket Cloud is needed.

## Implementation

Planned, not built yet.

- The user signs in with their Atlassian email and a Bitbucket API token. A link opens the page where tokens are created, and the screen lists the permissions to select.
- Token permissions: `read:user:bitbucket`, `read:workspace:bitbucket`, `read:repository:bitbucket`, `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`.
- The app checks the token with `GET /2.0/user`, then keeps the email and token in the phone's secure storage. They are sent only to `api.bitbucket.org` and never written to logs.
- After sign-in, the user picks a workspace (`GET /2.0/user/workspaces`) and the repositories to follow. Both can be changed later from the account screen.
- A 401 response returns the user to sign-in with a message that the token has expired or been revoked. Signing out deletes the stored token.
- App passwords are not offered because Bitbucket has retired them.
