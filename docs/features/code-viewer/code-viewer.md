# Code viewer

## Requirements

- See what changed in a pull request, with the ability to see the full file, not only the diff.
- Code highlighting.
- Zoom with fingers. No percentage or + and − buttons. A reset icon button appears in the toolbar only when zoom is not 100%. The zoom is remembered between files.
- Line numbers and code scroll sideways together, so line numbers do not take up the screen when zoomed in.
- A horizontal scrollbar shows that some text does not fit.
- The vertical scrollbar has a track that shows, by colour, where the changes are. It also shows where comments are.
- The toolbar is compact and hides when scrolling down. Small movements of the finger do not hide it or bring it back. It has arrow buttons for the previous and next change. In landscape, they are just before the button that turns the screen.
- The change that an arrow leads to lights up for a moment.
- A toolbar button shows or hides all unchanged lines in the diffs. The choice is remembered between files.
- In side by side, the separator can be dragged to see more of one version and less of the other. Its position is remembered between files. It has no handle, because that would cover comments.
- Each side has its own horizontal scrollbar when its code does not fit.
- Select text anywhere in the code.
- Landscape modes for viewing code.
- In the unified view, the text of removed code is much dimmer, so that a changed region reads as one block at a glance. Its red background and red bar at the left are still easy to notice.
- In an added line that replaces a similar one, the new characters are highlighted. A line that is new as a whole has no such highlight.
- A file name that does not fit in the toolbar gets smaller, up to a point.
- A button in the viewer marks the file as reviewed or unreviewed.
- Image files can be viewed and compared: the old and the new image both show.
- The old and the new image zoom and move separately, because their shapes can differ.
- The separator between the two images can be dragged, so that one takes almost the whole screen.
- Tapping an image opens it full screen, where it zooms and moves the same way.
- Transparent areas of an image show as white.
- An SVG file shows either as code or as the drawn image. It opens as the image.
- A Markdown file also has a preview, which compares the old and the new document as they look to a reader. In landscape, the separator between them can be dragged, as in side by side.
- The preview shows images that are in the repository.
- Lines with merge conflicts are highlighted.
- For any binary file, the comparison shows how the file size has changed.
- A toolbar button turns word wrap on. Files with one big line need it.

## Implementation

Built. [Comments](../comments/comments.md) appear between the lines.

**Views**

- Portrait has Diff and Full file. Landscape has Side by side, Unified and Full file.
- Turning the phone changes the layout. The button at the right end of the toolbar does the same for people who lock rotation. From then on, only the button turns the screen, until the viewer closes.
- The portrait diff opens as side by side in landscape. When the reader chooses Unified there, that is remembered until the viewer closes.
- Changing the view or turning the phone keeps the place in the file and the zoom. A removed line at the top stays there if the new view has it. Otherwise the next line of the changed file takes its place.
- **Unified:** removed lines have grey text with no syntax colours, on a red background as strong as the green one of added lines. The bar at the left is red for removed lines and green for added lines.
- **New parts of a line** have a stronger green in both diffs. The full file does not show them, because it has no green lines.
  - `Replacement` compares the removed and the added lines of a change. It pairs lines, in order, that have at least half of their text in common. The other added lines count as new as a whole.
  - Two paired lines are compared word by word, where `maxRetryCount` is three words. When a word only got longer, only its new characters are marked. Text that was only removed leaves no mark in the added line.
  - Lines are compared when they first come on screen. In changes with more than 10,000 pairs of lines or a lot of text, each added line is compared only with the removed line at the same position.
- **Side by side:** old and new lines that replace each other share a row, and long lines wrap. Colours are the same as in the unified view. New and deleted files have nothing to compare, so they show the unified view.
- The separator between the two sides can be dragged from 10% to 90% of the width, and settles in the middle when let go close to it. It is a thin line that can be dragged at any height, starting up to 24 px beside it. On comments it cannot be dragged, because they cover it and can scroll sideways themselves. The wider side decides where lines wrap. The narrower side then scrolls sideways on its own and has its own scrollbar, because wrapping it there would leave large empty spaces on the wide side. With the separator in the middle, all lines fit and neither side scrolls.
- **Full file:** added lines have a green bar beside their number. A red line shows where lines were removed. The toolbar arrows and the change track work here too. A deleted file has no such view, because its diff is already complete.
- The diffs leave out most unchanged lines. A row in their place opens all of them, and hides them again. For more than 40 lines, it can also add 20 at either end.
- The toolbar button shows all of them in every file, without those rows, and turns yellow. A file then opens at its first line, once it has loaded. If it cannot load or is too large, the diff shows with its rows. Turning the button on or tapping a row then tries again and says why. Turning the button off also hides lines that were opened by hand. New files, deleted files, renames without changes and the full file have nothing to hide, so the button is not there.
- A note shows where the old or the new file ends without a line break, because Git counts that as a difference.
- Renames without changes, and files with more than 20,000 changed lines, 3 million characters or a line of a million characters show a message instead. Long lines need wrapping (see below).
- Git does not say that a renamed file is binary, so the full file also checks for zero characters near its start. It then shows the sizes.

**Merge conflicts**

- The line numbers of a conflict have the same yellow ground as the "C" in the [file tree](../file-tree/file-tree.md), in every view of the code. The change track has yellow behind the marks of these lines. The toolbar says "Conflict" below the name of the file, also for images and in the preview.
- A row below each conflict names the destination branch. "Show theirs" opens what that branch has there, up to 200 lines.
- Bitbucket tells which files conflict, but not where. `GitProvider.destinationDiff` therefore gives what the destination branch changed since the branches parted. Both sites have that as the comparison of the pull request with its sides swapped.
- `findConflicts` compares it with the diff of the pull request, by the rules of Git's own merge. Changes that overlap or touch each other are in conflict, unless they are the same. Lines at the start and end of a conflict that both branches have are left out.
- When the destination branch deleted or renamed the file, a note above the code says so. There is also one when the lines are not known, or did not load.

**Wrapping**

- The toolbar button wraps lines at the width of the screen, in the unified view and the full file. It turns yellow, and the choice is remembered for every file. Side by side always wraps, so the button is not there.
- Wrapping keeps the place in the file. Zooming wraps the lines again for the new size.
- A line of more than 20,000 characters shows only when it is wrapped, because a line that scrolls sideways has to be drawn as a whole. Until then, a message has a "Wrap lines" button.
- `CodeRows` cuts a very tall row into pieces of 40 lines of text. Only the pieces on screen are built and drawn, so a file of one line with a million characters scrolls like any other.
- In lines of more than 50,000 characters, everything between the first and the last difference counts as new. Finding single words would take too long.
- The arrows lead to changed lines, not to places inside a long one.

**Images and other binary files**

- `ImageComparison` shows the old image above the new one, or beside it in landscape. A new or deleted image has only one version.
- Each one is a `ZoomableImage` with its own zoom, up to 12 times. When its place gets another size, as when the phone turns, it keeps the zoom and the part in the middle.
- With the separator in the middle, both start at the same scale, so a change in size is visible. Dragging it makes one larger and the other smaller. At least 72 px of each stays, with its name. The position is remembered for every image, apart from the one for code. Like that one, it is a thin line without a handle, and settles in the middle.
- A tap opens `ImageScreen`. The image fills the screen there, also a small one, and the phone's status bar is hidden. Another tap hides the toolbar or brings it back.
- Above each image are its size in pixels, its file size, and how much that changed.
- Transparent areas are white, in the dark theme too.
- PNG, JPEG, GIF, WebP, BMP and ICO files count as images, by their name. So do AVIF and HEIC, which only newer phones can show. When an image cannot be shown, a message takes its place and the sizes stay.
- Images are decoded at up to 3,000 pixels on the longer side, to save memory. A larger one is less sharp when zoomed in. Images of more than 1 MB load again after leaving them.
- SVG files have an "Image" tab after the ones for code, and open there. From a comment they open as code, because comments show only there. One that Git takes for binary shows only as an image, and one without a size of its own only as code. The chosen tab stays for the next SVG file, and does not change what other files show. `flutter_svg` draws them. It leaves out what it does not know, such as styles in a `<style>` element, and never loads anything from the internet.
- `SizeComparison` shows the old size, the new size and the change for other binary files. It also does so for images of more than 20 MB or 50 million pixels, which would need too much memory.
- The Git site gives the size without the content. The old version is the one at the commit where the branches parted, as in the diff. Bitbucket has its address in the list of changed files. GitHub tells that commit when comparing the branches.

**Markdown preview**

- Markdown files have a "Preview" tab after the ones for code. It stays chosen for the next Markdown file.
- `compareBlocks` pairs the blocks of both documents: headings, paragraphs, tables, code blocks and single items of a list. A block has changed when it looks different. Breaking the same text into other lines, or empty lines in a list, change nothing. In very long documents, blocks that are there only once are paired first (`_onlyOnce`).
- In landscape (`MarkdownComparison`), the old document is on the left and the new one on the right, with the same blocks beside each other. In portrait, the old version of a changed part is above the new one, and the rest shows once. Colours are the same as in code. Single changed words are not marked.
- The separator in landscape works as in side by side, and both have the same remembered position. The wider side decides where text wraps. The narrower one scrolls sideways on its own (`SidewaysColumn`), after any wide table or code block under the finger (`_LowestFirst`). While the separator moves, the row at the top stays there (`_holdPlace`).
- A new or deleted file shows once, without colours.
- The arrows, the yellow light on a change and the hiding bars work as in code. Only blocks near the screen are built, so their heights are not known before. An arrow to a far change therefore starts the list again at that place (`_start`), instead of scrolling there. The other views of the file do not lose the place.
- Text can be selected. In landscape, a selection over several blocks has the text of both sides. The preview cannot be zoomed or commented on, which the other tabs are for.
- `MarkdownText` draws it, like descriptions and comments. HTML shows as it was typed, and only web links open. A paragraph with more than 2,000 formatted parts shows as plain text, because drawing it would take seconds. Settings between `---` lines at the start show as code.
- Files are read in the background. A file of more than 500 KB shows only its sizes.

**Images in the preview**

- `repositoryPath` finds an image from the folder of the document, or from the top folder when its address starts with a slash. `DocumentImageView` draws it, SVG files too. It gets smaller to fit the width. A tap opens it full screen, also when it is part of a link.
- The old document shows the images as they were before the change. `GitProvider.repositoryFile` gives any file of the repository at either commit. An image that the pull request did not change loads only once.
- A paragraph also counts as changed when only the image file in it has changed. An image that only moved is the same.
- Images on websites show only their description, because loading them would tell the website who reads the document. Images in `<img>` tags show as typed, like other HTML. Descriptions and comments show no images.
- A note takes the place of an image that is not found, too large or not readable, and says which. One that did not load can be tapped to try again. The limits are the same as for image files.
- Images load when they come near the screen, and their size is not known before. `SteadySliverList` therefore keeps the text on screen in its place when an image above it appears.

**Toolbar and scrollbars**

- `StoredSetting` keeps the zoom, both separators and the choices of unchanged lines and of wrapping on the phone, so they also apply after a restart.
- The toolbar (`CodeToolbar`, built from the shared `Toolbar`) lies over the code in rows of 40 px. Portrait has a second row with the views and "Mark reviewed", and a bar at the bottom to move between files. Landscape fits everything in one row. `ToolbarScreen` hides the phone's status bar there.
- A long file name goes down from 15 to 11 px. If it still does not fit, its end is cut off.
- The bars slide away after scrolling down 24 px. They return after scrolling up 72 px and at both ends of the file, without moving the code. `BarScroll` measures this from the furthest place reached, so moving back and forth over less does nothing. Several short drags count together. With a screen reader, the bars always stay.
- An arrow places the change just below the toolbar, with two lines above it for context. After scrolling by hand, the arrows start from what is on screen. An arrow is dimmed when there is no further change that way.
- The lines of that change turn yellow and fade back within a second.
- The change track (`ChangeTrack`) is also the vertical scrollbar. Removed lines are red in its left lane and added lines green in its right lane, so they can be told apart by position too. Touching or dragging it moves through the file. Drags can also start just beside it, where taps still reach the code. A speech bubble across both lanes marks comments, grey when all at that place are resolved. Merge conflicts are yellow behind the marks.
- The horizontal scrollbar stays visible whenever lines are wider than the screen.
- `CodeViewController` connects the bars to the code. It carries the zoom, the place in the file, whether the bars show, and which arrows are available.
- Previous and next file follow the order of the file tree. "File 4 of 7" leads back to where the file was opened, the tree or a comment.

**Loading**

- The Git provider gives a file's diff in Git's unified format. `FileDiff` turns it into blocks and lines.
- It also gives the whole changed file. That fills in unchanged lines, and finds the colours. The diff shows without waiting for it, unless all unchanged lines are to show.
- Both are kept in memory by commit, so going back to a file needs no request. If they do not fit together, the pull request has changed in between. The full file then offers to load everything again, and the diff shows without colours. Opening unchanged lines there says so and loads everything again.
- `file_page.dart` arranges the lines for each view.
- Whole files are highlighted, not single diff blocks, so multi-line strings and comments get the right colours. This runs in the background. Plain text shows first, and colours arrive without moving the code or clearing a selection. Files over 1 million characters stay plain.
- Highlighting uses a patched copy of `re_highlight` in `third_party/`. The original copied the rest of the file at the end of every coloured part, so long files were slow. On the emulator, a TypeScript file of 5,000 lines now takes about 0.4 s. A similar one took 6.8 s before.
- Joined characters in the code font are turned off, so `<=` is never drawn as one sign.

**Zoom and selection**

- `CodeView` draws each line itself and gives all lines of text the same height. `CodeRows` finds where lines wrap by counting characters. The position of any line is therefore known without laying out the file. `SliverRows` uses that to build only the visible lines.
- Pinching scales the drawing, so text stays sharp. The code under the fingers stays in place. Zoom runs from 60% to 250% and settles on 100% when it ends close to it.
- Line numbers, signs and code scroll sideways as one, in side by side for each side. Rows between the lines always stay in view at the width of the screen.
- A long press selects a word. Dragging on, or dragging a handle, extends the selection. The code scrolls along when the finger moves towards an edge.
- The selection is stored as positions in the source text (`CodeSelectionController`). Copied text keeps its line breaks and tabs, and never includes line numbers, signs or comments.
- In side by side, a selection stays on the side where it started.
- The selection menu offers Copy and Share, which opens the phone's share sheet. Comment starts a [comment](../comments/comments.md) on the selected lines, and tapping a line number starts one on that line.
- The menu hides while the code moves and returns when it rests, if the selected text is on screen.
- Characters that would hide or reorder code, such as zero-width letters and text direction overrides, are drawn as a visible mark. Copied text keeps the originals.
