# Reviewed files

## Requirements

- A button in the code viewer marks the file as reviewed. It toggles between reviewed and unreviewed.
- The file tree shows and changes the same status.
- The status is kept on the phone only.

## Implementation

The file tree's checkboxes and the storage are built. The button in the code viewer comes in step 4 of the plan.

- All code views, in portrait and landscape, show "Mark reviewed" or a green "Reviewed" at the top. The file tree has a checkbox per file and a count.
- Both read the same stored value, so a change in one appears in the other at once.
- The status is stored on the phone, because we found no Bitbucket API for it. It does not sync with the website or other devices.
- It is saved for the pull request, the file path and a fingerprint of the file's diff, which the Git provider supplies. If the author changes the file, it becomes unreviewed again. New commits that do not touch the file leave it reviewed.
- Records of pull requests not opened for 90 days are deleted when the app starts.
