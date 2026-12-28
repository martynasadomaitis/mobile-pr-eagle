# Reviewed files

## Requirements

- A button in the code viewer marks the file as reviewed. It toggles between reviewed and unreviewed.
- The file tree shows and changes the same status.
- Marking a folder marks all files in it.
- The status is kept on the phone only.

## Implementation

Built.

- All code views show "Mark reviewed" or a green "Reviewed" at the top. In landscape, only the tick shows. The file tree has a checkbox per file and a count.
- Both read the same stored value, so a change in one appears in the other at once.
- The checkbox of a folder marks every file in it, also in the folders inside and in closed ones. When all have a mark, it removes them. A message offers Undo for 5 seconds, or 20 with a screen reader, because a slip of the finger could lose the marks of many files.
- The status is stored on the phone, because we found no Bitbucket API for it. GitHub has one, which the app does not use. It does not sync with the website or other devices. All accounts on the phone share it.
- It is saved for the pull request, the file path and a fingerprint of the file's diff, which the Git provider supplies. It is made from the changed lines, without their line numbers. If the author changes the file, it becomes unreviewed again. New commits that do not touch the file leave it reviewed. When the diffs of a pull request on Bitbucket are more than 3 MB together, each loads on its own, and every new commit makes its files unreviewed. On GitHub, a file that is binary, or too large for the list of files, becomes unreviewed when its content changes.
- Records of pull requests not opened for 90 days are deleted when the app starts.
