# pencil.koplugin — Onyx Boox fork

Stylus handwriting annotation for KOReader on **Onyx Boox** devices, using the native Onyx
pen SDK for hardware-latency ink. This is a fork of
[mysticknits/pencil.koplugin](https://github.com/mysticknits/pencil.koplugin) (a Kobo
plugin with software-rendered ink); the entire input and live-rendering layer has been
replaced with a poll-based bridge to the Onyx `TouchHelper` raw-drawing API.

## How it differs from upstream

| | Upstream (Kobo) | This fork (Boox) |
|---|---|---|
| Input | evdev stylus interception (forked `input.lua`) | Onyx pen SDK via a JNI bridge in a forked `android-luajit-launcher` |
| Live ink | software: per-point framebuffer writes + partial refreshes | hardware preview rendered by the SDK (native latency) |
| PDF coordinates | screen pixels (breaks on zoom/rotation) | page space — strokes survive zoom, rotation, scroll |
| EPUB coordinates | screen pixels + xpointer + rotation badges | unchanged |
| Color/width | hold-pen-still popup picker (experimental) | menu submenus |
| Devices | Kobo Libra Colour etc. | Onyx Boox, Android 10+ |

Kept from upstream: per-document storage (`pencil_strokes.lua` in the book's `.sdr`
folder — v3 files from the Kobo version load unchanged), undo, eraser, annotation
grouping, bookmark sync (experimental), the busted test suite.

## Requirements

**A stock KOReader APK will not work.** The plugin needs the pen bridge from the forked
launcher (`penStart`/`penStop`/`penFetchStrokes`/… JNI surface); on a stock build or
non-Onyx hardware the plugin disables itself at load. The launcher fork lives as patches
in the companion repo (`koboox`, `launcher/*.patch`) — apply them to
`platform/android/luajit-launcher` in a KOReader checkout and build with
`./kodev release android`. Requires Android 10+ (SDK floor of the Onyx pen SDK versions
used).

## Install

```bash
adb push pencil.koplugin /sdcard/koreader/plugins/pencil.koplugin
```

(or copy the `pencil.koplugin` directory into `koreader/plugins/` any other way), then
fully restart KOReader.

## Use

- **Tools (wrench) → Pencil → Enabled** toggles scribble input.
- While enabled, the stylus draws directly on the page; finger touches keep working
  normally (page turns, menus). Opening any menu or dialog suspends the pen and it
  resumes when the reader is back on top.
- Eraser: select in **Pencil → Tool**, or use the stylus's eraser end (delivered by the
  SDK's erase channel). Erased ink disappears on the next repaint tick.
- Stroke width / pen color: **Pencil → Stroke width / Pen color** (applies from the next
  stroke; per-stroke style is preserved in the saved data).
- Undo, clear page, clear all: in the Pencil menu; undo is also mappable as a gesture
  (**Pencil: undo**).

## Architecture (for developers)

```
Onyx TouchHelper (java, launcher fork)     this plugin (lua)
  raw drawing session, hardware preview  ← penStart/penPause/penResume/penStop
  stroke queue, JSON on pen-up           → 250 ms poll → ingestBatch()
                                             ├─ paging: screen→page transform through a
                                             │  per-session snapshot (lib/coords.lua)
                                             ├─ rolling: screen coords (upstream model)
                                             └─ endRawStroke fan-out: index, undo,
                                                grouping, debounced save
```

The critical invariant: while raw drawing is enabled the SDK suppresses normal screen
updates, so the pen is paused around **everything** KOReader paints — `UIManager.show`/
`close` are wrapped while the bridge runs, and page turns / zoom / rotation / suspend
re-anchor the session. Strokes are mapped through the view transform captured at session
start, never the live one, so a page turn between pen-up and the next poll can't file
ink under the wrong page.

## Tests

```bash
busted spec/
```

Pure logic (geometry, coordinate transforms, ingestion, grouping, erase) is covered
without a KOReader environment. CI runs the suite on every push.

## License

AGPL-3.0, same as upstream.
