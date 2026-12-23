# File tree

## Requirements

- Show the changed files as a tree.
- The tree must be dense, without wide gaps.

## Implementation

Planned, not built yet.

- Folders can be collapsed. A chain of folders with only one child is shown as a single row, such as `test/webhooks`.
- Rows are 28 px high with 14 px of indent per level. If mis-taps are a problem on a real phone, the first change to try is 32 px.
- Each file row shows change type, name, comment count, lines added and removed, and a reviewed checkbox.
- The header shows a file search and the reviewed count. While searching, matches appear as a flat list.
- Data comes from the pull request's `diffstat`. Renamed files show their old name too.
- Next and previous file in the code viewer follow the order of this tree.
