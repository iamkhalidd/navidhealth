# Navid · developer handoff

Everything a Flutter developer needs to build Navid from the design canvas.

| Folder / file | What it is |
|---|---|
| `flutter/lib/theme/navid_tokens.dart` | Colours (light + dark), spacing, radius and minimum sizes as Dart constants |
| `flutter/lib/theme/navid_theme.dart` | `NavidTheme.light()` / `.dark()` (`doctor: true` for the doctor app) and the `NavidColors` extension for warning, success, live, call-end and AI colours |
| `flutter/pubspec_snippet.yaml` | Packages plus launcher-icon and splash config |
| `screens.md` | One section per screen: route, purpose, widgets to use, state, links, behaviour |
| `brand/` | Logo SVGs, app icon PNGs (iOS 1024, Android adaptive layers, Play Store 512), splash PNGs |

## Start

1. Copy `flutter/lib/theme` into the app and add the packages from `pubspec_snippet.yaml`.
2. `MaterialApp(theme: NavidTheme.light(), darkTheme: NavidTheme.dark())`.
3. Copy `brand/` to `assets/brand/`, then run `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`.
4. Build screens from `screens.md`. Check every state on the canvas boards (S-Components, S-Patient-*, S-Doctor, S-Small) and the rules on S-A11y and S-AI.

## Rules that are easy to miss

- No hex codes in widgets. Use `Theme.of(context).colorScheme` or `Theme.of(context).extension<NavidColors>()!`.
- Sizes are minimums. Text can grow to 200% without clipping.
- Every icon-only button has a `tooltip`.
- Field borders are `outline` (#7F9479), not the light divider colour, so they meet the 3:1 rule.

## Not yet checked

- Theme files were written without a local Flutter SDK. Run `flutter analyze` once they are in the app.
- The wordmark in the lockup SVGs is live text in Plus Jakarta Sans. Convert it to outlines before print or brand use.
- "Navid" is not cleared as a trademark. A web search found no health app with that name, but that is not a registry search. Have an accredited agent search IPO Nigeria (classes 9, 42, 44) and CAC before launch. Checklist is on the Name check board.
- Research has not been run. The plan, interview guides, test tasks and findings log are on the Research board.
