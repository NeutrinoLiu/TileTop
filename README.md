<p align="center"><img src="docs/icon.png" width="128" alt="TileTop app icon"></p>

# TileTop — edge widgets for macOS

**Keep any website or folder one hover away on your Mac**, in a lightweight,
glassy widget. TileTop folds all your widgets into a small pill on the right
edge of the screen: point at it and it opens, move away and it folds back. No
Dock icon, no windows to arrange, nothing covering your work until you ask
for it.

Native AppKit in about 1,400 lines of Swift. No Electron, no Xcode project,
no WidgetKit sandbox limits — it builds with `swiftc` from the command line
and the binary is under half a megabyte.

## How it works

<p align="center"><img src="docs/edge-pill.gif" width="760" alt="Animation: hovering the TileTop edge pill opens a strip of icons, then a Wikipedia widget, then a folder widget that is pinned open and released"></p>

<p align="center"><sub>Rendered illustration. Page: <a href="https://en.wikipedia.org/wiki/Lighthouse">Lighthouse, Wikipedia</a> (CC BY-SA 4.0); <a href="https://commons.wikimedia.org/wiki/File:Aerial_photograph_60D_2012_05_13_8760_DxO_retusche.jpg">photo</a> by Walter Rademacher, derivative work Lämpel (CC BY-SA 3.0).</sub></p>

1. **Hover the pill** — it grows into a strip with one round icon per widget:
   a globe for a web page, a folder for a folder.
2. **Hover an icon** — that widget opens as a floating panel beside the strip,
   above your other windows. Slide to another icon to switch widgets.
3. **Move away** — the panel and strip fold back into the pill.
4. **Click an icon to pin** — the icon turns white and its widget stays open
   wherever the pointer goes. Click it again to unpin. One widget is open at
   a time; clicking another icon moves the pin there.

The pill follows your pointer from display to display, and shows on every
Space and over full-screen apps.

## What you can put in it

**🌐 Any web page** — Google Calendar, Notion pages, dashboards (Grafana,
Home Assistant), stock/crypto tickers, weather, docs:

- Back, forward, and reload buttons in the title bar.
- **Auto refresh** per widget: every 10 seconds, 10 minutes, 2 hours, or day.
  Off by default.
- Logins stick: cookies persist across relaunches, and the widget's own site
  gets its short-lived cookies extended to 30 days (the server can still sign
  you out sooner). A Safari user agent keeps OAuth sign-ins (Google, etc.)
  working.

**📁 Any folder** — see a folder's contents as an icon grid, like a mini Finder
window that's always within reach:

- Drag files in with real Finder semantics (move on the same volume, copy
  across volumes, hold **⌥** to force a copy) and drag files out. The pill
  opens mid-drag too, so you can carry a file from Finder to the edge and
  drop it in.
- Double-click to open, **Return** to rename in place, **⌘⌫** to trash.
- Finder-style right-click menu: Open, Show in Finder, Rename, Duplicate,
  Copy / Paste, New Folder, Move to Trash.
- If the folder is renamed or moved, the widget follows it. If it's deleted,
  a recovery overlay offers Choose Folder… / Recreate Folder and reattaches
  automatically if the folder comes back.

## Niceties

- **Manager menu**: a menu-bar item to add, remove, resize, and configure
  widgets.
- **Resizable panels**: drag a panel's edge or use Set Size… in the menu. A
  panel too big for the current screen is shrunk to fit.
- Widgets, their sizes, and their settings persist across relaunches.

## Install

Requires macOS 13+.

**Download** (Apple silicon): grab `TileTop-x.y.z.zip` from
[Releases](https://github.com/NeutrinoLiu/TileTop/releases), unzip, and move
`TileTop.app` wherever you like. The build is ad-hoc signed (no paid developer
certificate), so on first launch macOS will warn you: right-click the app →
Open, or allow it under System Settings → Privacy & Security.

**Build from source**: needs the Xcode Command Line Tools
(`xcode-select --install` — the full Xcode is *not* needed).

```sh
git clone https://github.com/NeutrinoLiu/TileTop.git
cd TileTop
./build.sh
open build/TileTop.app
```

TileTop is a menu-bar app (no Dock icon) — look for the TT icon in the menu
bar and add your first widget from there. The pill has nothing to open until
you do.

To start it at login: System Settings → General → Login Items → **+** →
select `TileTop.app` (in `build/` if you built it yourself).

## FAQ

**How is this different from Apple's desktop widgets?**
Apple's WidgetKit widgets are snapshots that refresh on a schedule and can't
host arbitrary web pages or act as a live drop target. TileTop widgets are
real windows: a fully interactive browser you can scroll and click, and a
folder canvas you can drag files onto. They also don't sit on the desktop —
they open from the screen edge, over whatever you're working in.

**How does it compare to Plash or Übersicht?**
[Plash](https://github.com/sindresorhus/Plash) puts one website *behind*
your desktop icons as a wallpaper layer; TileTop gives you any number of
widgets that stay folded away until you hover.
[Übersicht](https://github.com/felixhageloh/uebersicht) renders desktop
widgets you write yourself in HTML/JS; TileTop needs no code — paste a URL or
pick a folder.

**Does it phone home?**
No. There's no telemetry, no accounts, no network access beyond the pages
you add. Configs are stored locally in `UserDefaults`.

**Why is the build unsigned?**
It's ad-hoc signed so it runs on your own machine without a paid developer
account. Build it yourself from source — that's the point.

## License

[Apache-2.0](LICENSE). Free to use, modify, and redistribute — but if you
redistribute TileTop or build on it, keep the [NOTICE](NOTICE) file crediting
the original author.
