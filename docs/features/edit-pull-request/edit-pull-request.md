# Edit pull request

## Requirements

- Edit a pull request's title and description.

## Implementation

Built. Saving is not yet checked with a real token.

- The pencil button in the toolbar of a pull request opens one screen with a title field, a Markdown description field and Save. The button is there only while the pull request is open.
- Save is off until something has changed, and while the title is empty.
- Before saving, the app loads the latest version. If someone else changed the other field meanwhile, both changes are kept. If they changed the same field, the user chooses which version to keep.
- Leaving with unsaved changes asks for confirmation. If saving fails, the text stays. It also stays when the token has expired: after signing in again as the same user, the screen opens with it. It is kept while the app runs.
- On GitHub, saving changes only the title and the description (`PATCH /pulls/{number}`).
- On Bitbucket, saving uses `PUT /pullrequests/{id}`. It also sends the reviewers, the draft state and the option to delete the source branch as they are at that moment, so that Bitbucket does not change them.
