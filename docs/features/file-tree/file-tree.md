# File tree

## Requirements

- Show the changed files as a tree.
- The tree must be dense, without wide gaps.

## Implementation

Built on demo data.

- Folders can be collapsed. A chain of folders with only one child is shown as a single row, such as `test/webhooks`.
- Folders come before files, both in alphabetical order.
- Rows are 28 px high with 14 px of indent per level, up to 8 levels. They grow with the phone's text size. If mis-taps are a problem on a real phone, the first change to try is 32 px.
- Tapping a file opens it in the [code viewer](../code-viewer/code-viewer.md).
- Each file row shows change type, name, comment count, lines added and removed, and a reviewed checkbox.
- The header shows a file search and the reviewed count. While searching, matches appear as a flat list with their folders. The header hides with the toolbar while scrolling down, and changing the search goes back to the top. On a phone held sideways, the toolbar is not there while the keyboard is open.
- Data comes from the pull request's `diffstat`. Renamed files show their old name too.
- Pulling down loads the pull request and its files again, so the list and the code viewer always belong to the same commit.
- Next and previous file in the code viewer follow the order of this tree.
