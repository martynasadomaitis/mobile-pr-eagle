# Edit pull request

## Requirements

- Edit a pull request's title and description.

## Implementation

Built on demo data. The Bitbucket request below is planned.

- The pencil button in the toolbar of a pull request opens one screen with a title field, a Markdown description field and Save. The button is there only while the pull request is open.
- Save is off until something has changed, and while the title is empty.
- Before saving, the app loads the latest version. If someone else changed the other field meanwhile, both changes are kept. If they changed the same field, the user chooses which version to keep.
- Leaving with unsaved changes asks for confirmation. If saving fails, the text stays.
- Saving uses `PUT /pullrequests/{id}`. Plan step 2 confirms which fields must be sent so that reviewers and other settings are not lost.
