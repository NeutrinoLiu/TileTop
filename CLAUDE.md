# TileTop

Custom macOS desktop widgets, built as native AppKit apps compiled with `swiftc`
(Command Line Tools only — **no Xcode installed on this machine**, so no
`.xcodeproj`, no WidgetKit; don't suggest either).

One process hosts any number of widgets. Widgets are hidden by default and
fold into an **edge pill**: a small dark capsule on the right edge of the
screen the pointer is on. Pointer on the pill → it grows into a strip with
one icon per widget; pointer on an icon → that widget opens as a floating
panel left of the strip; pointer away from strip and panel → everything
folds back after 0.35s. Clicking an icon pins its widget open (the icon
inverts to white); clicking again unpins. (Until Dec 2026 widgets lived on the desktop layer
with roll-up, per-display placement memory, and Float on Top; all removed.)

A menu-bar item (grid icon) is the widget manager: add/remove widgets,
per-widget submenu with Set Size…, Remove, and type-specific items (Change
URL… / Change Folder…). Widget configs persist as JSON in `UserDefaults`
(`widgetConfigs`); panel sizes autosave per widget id (`Widget-<uuid>`; the
position is recomputed on every show). All widgets share the visual style:
16pt continuous-curve rounded corners, hairline border, vibrancy material,
and a faint centered title (URL host / folder name).

## Widget 1: Browser widget (implemented)

A WKWebView widget (default/migrated instance shows
`https://app.sqrtwo.com/calendar`). The glass title bar has faint
back/forward buttons (left, enabled via KVO on canGoBack/canGoForward) and a
reload button (right).

## Widget 2: Folder canvas (implemented)

An icon-grid view of a chosen folder: drag files in (Finder semantics — move
on same volume, copy across volumes, Option forces copy), drag out (copies),
Return renames in place, ⌘⌫ trashes, double-click opens. Right-click gives a
Finder-style context menu (Open, Show in Finder, Rename, Duplicate, Copy,
Move to Trash; on empty space: New Folder, Paste, Show in Finder). A kqueue monitor
(`FolderMonitor`) tracks the folder: renames/moves are followed (config path
updated via `F_GETPATH`), moves to Trash / deletion / permission loss show a
"folder not found" overlay with Choose Folder… / Recreate Folder buttons plus
a 2s poll that auto-reattaches if the folder reappears.

## Build & run

```sh
./build.sh                     # compiles Sources/main.swift -> build/TileTop.app (ad-hoc signed)
open build/TileTop.app
```

Quit the running instance before rebuilding: `pkill -x TileTop`.

## Layout

- `Sources/main.swift` — entry point + `AppDelegate` (widget manager, status-item menu).
- `Sources/WidgetCore.swift` — `WidgetConfig`/`WidgetStore`, `WidgetWindow`,
  `Widget` base class, modal prompt helpers.
- `Sources/EdgePill.swift` — the edge pill: idle/strip/open states and the
  pointer poll that drives them.
- `Sources/BrowserWidget.swift` — web view widget.
- `Sources/FolderWidget.swift` — folder canvas widget + `FolderMonitor`.
- `Resources/` — `AppIcon.icns` + `MenuIconTemplate.png`, copied into the bundle.
- `Info.plist` — copied verbatim into the bundle; `LSUIElement=true` (no Dock icon).
- `build.sh` — creates the bundle by hand (compiles `Sources/*.swift`); `build/` is disposable output.

## Key decisions & gotchas

- **Edge pill is poll-driven**: a 0.08s timer reads `NSEvent.mouseLocation`
  instead of using tracking areas, so it also reacts mid-drag (dropping a
  Finder file into a folder widget). The pill window ignores mouse events.
  The timer runs in the default run-loop mode only, so it pauses under
  menus, modal dialogs, and live resizes — nothing folds beneath those — and
  a held mouse button also keeps things open. An icon must be under the
  pointer for two consecutive polls before its widget opens.
- **Window level** is `.floating` for the pill and the widget panels, with
  `.canJoinAllSpaces` + `.fullScreenAuxiliary`. Panels are shown with
  `orderFrontRegardless()` (no app activation on hover; a click activates).
- **Login persistence** via the default `WKWebsiteDataStore`; cookies survive
  relaunches. A Safari user-agent string is set so OAuth providers (Google)
  don't reject the embedded browser. After each page load, the widget's
  home-site cookies that are session-only or expire within 30 days are
  re-stamped to a 30-day expiry (the server can still end the session sooner).
- **Borderless window quirks** handled in `WidgetWindow`: `canBecomeKey`
  override (keyboard input for login) and manual ⌘C/V/X/A/Z/Q routing
  (accessory apps have no menu bar, so edit shortcuts don't work otherwise).
- Panel sizes are remembered via `setFrameAutosaveName("Widget-<uuid>")`;
  `Widget.show(leftOf:on:)` shrinks a panel that doesn't fit the screen.
- **Login items point at the absolute path** of `build/TileTop.app`.
  `build.sh` recreates that path on every rebuild, which is fine — but
  moving/renaming the project folder breaks autostart.

## Roadmap

- README and its screenshots still describe the old desktop-layer design.
