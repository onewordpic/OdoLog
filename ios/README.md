# OdoLog iOS

Native iPhone shell for the [OdoLog](https://odolog.online) PWA. The app loads the production web app in a `WKWebView`, so you get the full OdoLog experience without reimplementing the React/Supabase stack in Swift.

## Requirements

- macOS with **Xcode 16+** (full Xcode, not just Command Line Tools)
- An Apple Developer account for device testing and App Store submission

## Open & run

1. Open `ios/OdoLog.xcodeproj` in Xcode.
2. Select your **Team** under Signing & Capabilities (replace the empty `DEVELOPMENT_TEAM` in project settings).
3. Choose an iPhone simulator or a connected device.
4. Press **Run** (⌘R).

The app opens `https://odolog.online/app` by default.

## Local development

To point the shell at a local dev server, edit `AppConfig.startURL` in `OdoLog/AppConfig.swift`:

```swift
static let startURL = URL(string: "http://127.0.0.1:8080/app")!
```

For a physical device, use your Mac's LAN IP instead of `127.0.0.1`. You may need to add an App Transport Security exception in Xcode for plain `http` during local testing.

## Architecture

| File | Role |
|------|------|
| `OdoLogApp.swift` | App entry point |
| `ContentView.swift` | Root UI with loading overlay |
| `WebView.swift` | `WKWebView` wrapper, navigation policy, OAuth-friendly popups |
| `AppConfig.swift` | Start URL and allowed host allowlist |

External links (non-OdoLog domains) open in Safari. Supabase auth and Google OAuth hosts are allowlisted for in-app navigation.

## App Store notes

- Bundle ID: `online.odolog.app`
- Portrait-only, iPhone-targeted (matches the PWA manifest)
- Requires network connectivity (no offline bundle yet)
