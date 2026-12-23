# Code viewer

## Requirements

- See what changed in a pull request, with the ability to see the full file, not only the diff.
- Code highlighting.
- Zoom with fingers. No percentage or + and − buttons. A reset button appears only when zoom is not 100%.
- Select text anywhere in the code.
- Landscape modes for viewing code.
- In the unified view, removed code is much dimmer, so that a changed region reads as one block at a glance.
- A button in the viewer marks the file as reviewed or unreviewed.

## Implementation

Planned, not built yet.

**Views**

- Portrait has Diff and Full file. Landscape has Side by side, Unified and Full file.
- Turning the phone changes the layout. A rotate button does the same for people who lock rotation. The portrait diff opens as side by side.
- **Unified:** removed lines are plain grey with no syntax colours. One green bar runs down the whole change, across removed and added lines.
- **Side by side:** matching old and new lines share a row and long lines wrap. Removed code keeps its red background, because it has its own column.
- **Full file:** changed lines are marked beside the line numbers, a strip on the right shows where changes are, and buttons jump between them.

**Loading**

- The diff comes from Bitbucket as standard diff text. Our own parser turns it into files, blocks and lines.
- Full files load with `GET /repositories/{workspace}/{repo}/src/{commit}/{path}` and are cached by commit. The same content fills in unchanged lines when the user expands them.
- Whole files are highlighted, not single diff blocks, so multi-line strings and comments get the right colours. This runs in the background, and plain text shows until it is ready.
- Binary files and very large files show a message instead of code.

**Zoom and selection**

- Pinching scales the picture. When the fingers lift, the font size changes to match, so text stays sharp and the point under the fingers stays in place.
- Line numbers, + and − signs and comments are left out of selections and copied text. Copied lines keep their line breaks.
- In side by side, a selection stays on the side where it started.
- The selection menu offers Copy, Comment and Share.
- Plan step 2 tests Flutter's `SelectionArea` for this. If it falls short, the code is drawn by a custom widget with its own selection.
