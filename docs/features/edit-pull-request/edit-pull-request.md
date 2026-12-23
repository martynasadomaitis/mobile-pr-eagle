# Edit pull request

## Requirements

- Edit a pull request's title and description.

## Implementation

Planned, not built yet.

- One screen with a title field, a Markdown description field, Save and Cancel.
- Only open pull requests can be edited, so the pencil button is hidden for others.
- Saving uses `PUT /pullrequests/{id}`. Plan step 2 confirms which fields must be sent so that reviewers and other settings are not lost.
- Before saving, the app loads the latest version. If someone else changed the title or description meanwhile, the user chooses which version to keep.
- Leaving with unsaved changes asks for confirmation.
