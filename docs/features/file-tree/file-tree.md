# File tree

## Requirements

- Show the changed files as a tree.
- The tree must be dense, without wide gaps.
- When some names do not fit, the whole tree scrolls sideways.

## Implementation

Built.

- Folders can be collapsed. A chain of folders with only one child is shown as a single row, such as `test/webhooks`.
- Folders come before files, both in alphabetical order.
- Rows are 28 px high with 14 px of indent per level, up to 8 levels. They grow with the phone's text size. If mis-taps are a problem on a real phone, the first change to try is 32 px.
- Folders and names move together when the tree scrolls sideways. The comment counts, line counts and checkboxes stay in view at the right. A scrollbar at the bottom shows when there is more to see. Each row tells how much of it does not fit once it is laid out (`SidewaysPart`), so a long name further down counts only after scrolling to it. `StickyLeft` keeps the list itself in place. Changing the search goes back to the start of the names.
- Tapping a file opens it in the [code viewer](../code-viewer/code-viewer.md).
- Each file row shows change type, name, comment count, lines added and removed, and a reviewed checkbox.
- The header shows a file search and the reviewed count. While searching, matches appear as a flat list with their folders. The header hides with the toolbar while scrolling down, and changing the search goes back to the top. On a phone held sideways, the toolbar is not there while the keyboard is open.
- Data comes from the pull request's `diffstat`, for the commit that the overview shows. If there is a newer one, the app asks to load again. Renamed files show their old name too.
- Pulling down loads the pull request and its files again, so the list and the code viewer always belong to the same commit.
- Next and previous file in the code viewer follow the order of this tree.
