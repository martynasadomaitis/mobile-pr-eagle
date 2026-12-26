# Comments

## Requirements

- See, add, delete and edit comments, and reply to them.
- Comments must be compact and not take too much space.

## Implementation

Built. Sending comments to Bitbucket is not yet checked with a real token.

**Where they show**

- In the code viewer, a thread is below its line in every layout. It shows the first comment, and "2 replies" opens the rest. When its line is hidden, the thread follows the "Show unchanged lines" row and names the line.
- The Comments tab has all threads, by file and line, with the line of code they are about if it is in the diff. Tapping the file name opens the file at the thread. Comments on the whole pull request come last, beside the field for a new one.
- Outdated comments, whose lines have changed since, are only in the Comments tab.
- Name, age and actions share one line above the text, with no separate button row. Each thread has one Reply button. The icons to edit and delete are only on the user's own comments.
- Text is Markdown, drawn like the description but smaller. Wide tables and code scroll sideways on their own.
- The file tree and the tab count comments from the same data, so they agree.

**Writing**

- Tapping a line number comments on that line. "Comment" in the text selection menu covers all selected lines. When these are from the old and the new file, the last one decides which.
- The text field is above the keyboard. The code scrolls so that the marked lines, or the comment being answered or changed, stay in sight. Comments that arrive later than the code do not move it. On a phone held sideways, the toolbar makes room.
- A new or changed comment shows at once. If sending fails, it stays with the reason and Try again, Edit and Discard. It also stays after leaving the pull request.
- When a new comment could not be sent, it can be there anyway because only the answer got lost. Try again therefore first loads the comments and looks for it: written by the user, in the same file or thread, with a text that was tried, and not there before the first try. If it is found, it is not posted again, only changed if the text is different now. Only when the comments had not loaded before the first try does the app go by their time.
- Deleting hides the comment and shows Undo for 5 seconds, or 20 with a screen reader. The request is sent when that message goes away, or when the user leaves the app. A deleted comment with replies stays as "This comment was deleted."
- While a comment is being changed, its other buttons are hidden. If it is deleted elsewhere, the text field closes unless the text was already changed.
- Before a comment on a line is sent, the app checks that there are no newer commits, because it could end up at other code. If there are, it loads them and asks to look again before trying once more.
- Unsent text and comments that failed are kept while the app runs. Cancel discards the text.

**How it works**

- `commentsProvider` holds what the Git site has, and `pendingCommentsProvider` what the user is doing. `buildThreads` puts them together, so a failed change never damages loaded data.
- Bitbucket uses `/pullrequests/{id}/comments`. `inline.path` with `inline.to` marks a new line and `inline.from` an old one, and `start_to` or `start_from` the first of several. Replies set `parent.id`, and are shown at the place of the comment they answer.
- Bitbucket says which comments are outdated. Deleted comments without replies are left out, and so are the user's own ones that are not published yet.
- Bitbucket writes mentions as codes, such as `@{557057:…}`. The app shows the names, and puts the codes back when a comment or description is sent. Emoji codes are shown as emoji.
