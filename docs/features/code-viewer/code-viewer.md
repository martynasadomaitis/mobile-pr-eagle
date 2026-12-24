# Code viewer

## Requirements

- See what changed in a pull request, with the ability to see the full file, not only the diff.
- Code highlighting.
- Zoom with fingers. No percentage or + and − buttons. A reset icon button appears in the toolbar only when zoom is not 100%.
- Line numbers and code scroll sideways together, so line numbers do not take up the screen when zoomed in.
- A horizontal scrollbar shows that some text does not fit.
- The vertical scrollbar has a track that shows, by colour, where the changes are.
- The toolbar is compact and hides when scrolling down. It has arrow buttons for the previous and next change.
- Select text anywhere in the code.
- Landscape modes for viewing code.
- In the unified view, the text of removed code is much dimmer, so that a changed region reads as one block at a glance. Its red background and red bar at the left are still easy to notice.
- A button in the viewer marks the file as reviewed or unreviewed.

## Implementation

Partly built. A prototype with a made-up 5,000-line file covers the unified diff look, highlighting, zoom and selection. It opens from the start screen in development builds. Everything else below is planned.

**Views**

- Portrait has Diff and Full file. Landscape has Side by side, Unified and Full file.
- Turning the phone changes the layout. A rotate button does the same for people who lock rotation. The portrait diff opens as side by side.
- **Unified:** removed lines have grey text with no syntax colours, on a red background as strong as the green one of added lines. The bar at the left is red for removed lines and green for added lines.
- **Side by side:** matching old and new lines share a row and long lines wrap. Backgrounds are the same as in the unified view.
- **Full file:** changed lines are marked beside the line numbers. The toolbar arrows and the change track work here too.

**Toolbar and scrollbars**

- The toolbar (`CodeToolbar`) is 40 px high and lies over the code. It slides away on scrolling down and returns on scrolling up or at the top of the file, without moving the code.
- An arrow places the change just below the toolbar, with two lines above it for context. After scrolling by hand, the arrows start from what is on screen. An arrow is dimmed when there is no further change that way.
- The change track (`ChangeTrack`) is also the vertical scrollbar. Removed lines are red in its left lane and added lines green in its right lane, so they can be told apart by position too. Touching or dragging it moves through the file. Drags can also start just beside it, where taps still reach the code.
- The horizontal scrollbar stays visible whenever lines are wider than the screen.
- `CodeViewController` connects the toolbar to the code. It carries the zoom, whether the toolbar shows, and which arrows are available.

**Loading**

- The diff comes from Bitbucket as standard diff text. Our own parser turns it into files, blocks and lines.
- Full files load with `GET /repositories/{workspace}/{repo}/src/{commit}/{path}` and are cached by commit. The same content fills in unchanged lines when the user expands them.
- Whole files are highlighted, not single diff blocks, so multi-line strings and comments get the right colours. This runs in the background. Plain text shows first, and colours arrive without moving the code or clearing a selection.
- Highlighting slows down sharply with length. On the emulator, 1,000 lines take 0.4 s and 5,000 lines take 6.8 s, because `re_highlight` copies the rest of the file at every token. Step 4 fixes this with a patch or by highlighting in parts.
- Joined characters in the code font are turned off, so `<=` is never drawn as one sign.
- Binary files and very large files show a message instead of code.

**Zoom and selection**

- `CodeView` draws each line itself and gives all lines the same height. The position of any line is therefore known without laying out the file, and only visible lines are built.
- Pinching scales the drawing, so text stays sharp and is not laid out again. The code under the fingers stays in place. Zoom runs from 60% to 250% and settles on 100% when it ends close to it.
- Line numbers, signs and code scroll sideways as one. Comments sit between lines and always stay in view at the width of the screen.
- A long press selects a word. Dragging on, or dragging a handle, extends the selection. The code scrolls along when the finger moves towards an edge.
- The selection is stored as positions in the source text (`CodeSelectionController`). Copied text keeps its line breaks and tabs, and never includes line numbers, signs or comments.
- The selection menu offers Copy and Comment, which receives the selected lines. Share is planned.
- The menu hides while the code moves and returns when it rests, if the selected text is on screen.
- Characters that would hide or reorder code, such as zero-width letters and text direction overrides, are drawn as a visible mark. Copied text keeps the originals.
- In side by side, a selection stays on the side where it started.
