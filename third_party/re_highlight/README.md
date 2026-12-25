# re_highlight, patched

A copy of [re_highlight](https://pub.dev/packages/re_highlight) 0.0.3 (MIT, see `LICENSE`) with two differences:

- `lib/src/highlight.dart` no longer copies the rest of the file at the end of every coloured part. `endOfMode` matches at a position in the file instead. Without this, the time grows with the square of the file's length: a 20,000-line TypeScript file took 76 s instead of 2.3 s. The output was identical for 633 files in 27 languages.
- Only the languages that PR Eagle uses are included, and no `styles`. To add one, copy its file from the original package and list it in `lib/core/highlight/languages.dart`.

Return to the published package if it fixes this.
