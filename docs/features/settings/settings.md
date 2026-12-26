# Settings

## Requirements

- A settings screen where the user can switch to a dark theme.

## Implementation

Built.

- The gear button in the header of the pull request list opens the screen.
- **Theme** is "Same as the phone", "Light" or "Dark". It starts as the phone has it, and a choice applies at once.
- `themeProvider` holds the choice and `shared_preferences` keeps it on the phone. `main` reads it before the first screen, so the app does not open in the wrong theme. While Android starts the app, it shows the icon on the dark brand colour in both themes.
- Each theme has one set of colours for the app (`AppColors`) and one for code (`CodeColors`). Widgets get the current one from `context.colors` and `context.codeColors`. Headers and toolbars are dark in both.
- **Open-source licenses** lists the licences of the packages and fonts in the app, which they require.
- A test measures that text and code have a contrast of at least 4.5:1 with what is behind them, in both themes.
