# File tree

## Requirements

- Show the changed files as a tree.
- The tree must be dense, without wide gaps.

## Implementation

Built on demo data. Opening a file comes with the code viewer in step 4 of the plan.

- Folders can be collapsed. A chain of folders with only one child is shown as a single row, such as `test/webhooks`.
- Folders come before files, both in alphabetical order.
- Rows are 28 px high with 14 px of indent per level, up to 8 levels. They grow with the phone's text size. If mis-taps are a problem on a real phone, the first change to try is 32 px.
- Each file row shows change type, name, comment count, lines added and removed, and a reviewed checkbox.
- The header shows a file search and the reviewed count. While searching, matches appear as a flat list with their folders.
- Data comes from the pull request's `diffstat`. Renamed files show their old name too.
- Next and previous file in the code viewer follow the order of this tree.
