# Comments

## Requirements

- See, add, delete and edit comments, and reply to them.
- Comments must be compact and not take too much space.

## Implementation

Planned, not built yet.

- Comments appear inline in the code and together in the Comments tab, grouped by file and line. General comments have their own group.
- Tapping a line number adds a comment on that line. "Comment" in the text selection menu covers the selected lines.
- Name, age and actions share one line above the text, with no separate button row. Each thread has one Reply button. Edit and Delete appear only on the user's own comments.
- Deleting shows an Undo option for a few seconds before the request is sent.
- A new comment appears at once. If sending fails, it stays with a Retry option. Unsent text is kept when the user leaves the screen.
- Bitbucket uses `/pullrequests/{id}/comments`. `inline.path` with `inline.to` marks a new line and `inline.from` an old one. Replies set `parent.id`.
- Comments whose line is no longer in the diff are listed as outdated in the Comments tab.
