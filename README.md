# S-Shot

> English | [繁體中文](README_zh.md)

S-Shot is a native macOS 15+ menu-bar screenshot and screen-recording app built with Swift 6, AppKit/SwiftUI, ScreenCaptureKit, and Vision. It has zero third-party dependencies and runs 100% on-device with no network access or telemetry. The interface supports English and Traditional Chinese (`zh-Hant`) as well as System, Light, and Dark appearances.

## Features

### Screenshots & Region Selection

- **Capture modes**: Region (supports spanning multiple displays; mixed-scale displays export at the highest display scale), Full Screen (display under the cursor), Window (optional window drop shadow), and Delayed Capture (3 / 5 / 10 s with a menu-bar countdown).
- **Region selection & adjustment**: Freezes all displays for selection, then lets you fine-tune with 8 resize handles, drag inside to move, or drag outside to re-select. Confirm with `Enter`, double-click, or **Capture**; cancel with `Esc` or right-click.
- **Magnifier, presets & snapping**: Shows output pixel dimensions, a cursor magnifier with point coordinates and sRGB HEX color readout, aspect-ratio presets (`1:1`, `4:3`, `3:2`, `16:9`, `9:16`, or custom `W:H`), fixed pixel-size presets (`1280 × 720`, `1920 × 1080`, `1080 × 1920`), editable `W` / `H` pixel fields, and background on-screen edge snapping (hold `Option` to pause).
- **Pixel-exact output**: Retina captures export at native pixels without resampling in PNG (default) or JPG (quality 0.9) with DPI metadata (`72 × display scale`). Files are saved to `~/Pictures/S-Shot` (configurable) as `S-Shot yyyy-MM-dd HH.mm.ss.<ext>` with ` (2)`, ` (3)` collision suffixes. Optional shutter sound (off by default).

### Scroll Capture

- Select a region on a single display (live, un-frozen) and manually scroll down using the trackpad or mouse wheel. S-Shot incrementally stitches newly revealed rows into a single tall image up to 30,000 px high.
- Keeps fixed top headers once, trims right-side scrollbars, prompts if alignment is lost ("scroll back slightly"), and delivers the stitched image into the standard preview card, clipboard, and annotation workflow.

### Open Existing Images

- Open existing raster images directly in the annotator via menu bar **Open Image…** (`⌘O` while the menu is open), Finder's **Open With > S-Shot**, or dragging files onto `S-Shot.app` in Finder (or its Dock icon if you pin it there; S-Shot runs without a Dock icon). Supports multi-select and cold launch from Finder.
- Decodes any raster format supported by ImageIO (PNG, JPEG, HEIC, TIFF, GIF first frame, BMP, WebP, etc.), applies EXIF orientation, normalizes grayscale/CMYK/16-bit/float images to sRGB 8-bit, and infers Retina scale from 144 / 216 DPI (±1).
- Original files are never modified, renamed, or deleted. Opening an image leaves the clipboard untouched until you click **Done** (which saves a new file or copies according to your post-capture settings). Requires no Screen Recording permission.

### Annotation, OCR & Pinning

- **Annotation tools**: Pen, Highlighter, Arrow, Rectangle, Ellipse, Numbered markers (auto-incrementing), Text (S / M / L), Redact (Mosaic / Blur / Solid black), Spotlight (renders a single combined dark overlay across multiple spotlight regions), and component-level Eraser.
- **Editing & history**: Directly select, move, resize, restyle, double-click text to re-edit, or delete any existing annotation; unlimited Undo / Redo (`⌘Z` / `⇧⌘Z`); whole-image **Invert Colors** on the shared undo timeline; canvas zoom and pan (`⌘+`, `⌘-`, `⌘0`, or trackpad pinch).
- **On-device OCR & QR scanning**: Recognizes text across the whole image or a dragged selection using local macOS Vision (system languages, Traditional Chinese, English; accurate mode with a 10 s timeout and fast fallback). Automatically detects QR codes so you can copy their payload or open `http` / `https` links after an explicit confirmation prompt.
- **Pin to Screen**: Float any capture or annotated image in a borderless always-on-top window across Spaces and full-screen apps. Drag to move, zoom from 10% to 800% (pinch, `⌥` / `⌘` + scroll, or `⌘+` / `⌘-` / `⌘0`), right-click or press `⌘C` / `⌘S` / `⌘W` to Copy / Save / Close, or press `Esc` / double-click to dismiss.

### Continuous Capture & Preview Cards

- Every screenshot copies to the clipboard immediately and stacks as a non-activating preview card in the bottom-right corner (unless **Skip annotation** is enabled). You can keep capturing while annotation windows remain open.
- Hover over the stack to expand it (showing capture timestamp and output pixel dimensions), then **Edit** (live-syncs edits to the clipboard), **Save**, **Pin**, **Discard**, or run batch **Save All** / **Discard All** (with 3-second in-place confirmation). Preview cards are excluded from all screenshots and recordings.
- Quitting S-Shot while cards remain offers **Save All and Quit**, **Quit Without Saving**, or **Cancel**. The menu bar also keeps a list of the 5 most recent saved screenshots.

### Screen Recording & GIF Export

- Record a single-display region (live selection, even pixel dimensions) or full screen to MP4 (H.264, no audio) at 30 or 60 fps, with configurable pointer visibility, click highlights, and red recording border.
- Pause and resume from a draggable on-screen control bar (excluded from the recording); paused segments are automatically joined into a single MP4.
- Open any recording card in the **Recording Editor** to preview, trim start and end points (minimum 0.2 s), and export to **MP4** or **GIF** (10 / 20 / 50 fps, 1x / 2x output size, optional looping, with consecutive identical frames merged for smaller files). Exports write atomically via temporary files without overwriting existing files, and stale temp files are cleaned up on launch.

## Requirements & Permissions

- **OS**: macOS 15.0 or later (ScreenCaptureKit and `SCRecordingOutput`).
- **Build tools**: Swift 6 / Command Line Tools (or Xcode); zero third-party dependencies.
- **Screen Recording permission**: Requested on first capture or recording under `System Settings > Privacy & Security > Screen Recording`, with automatic detection and a one-click restart button if macOS requires a relaunch.
  - Global hotkeys use Carbon `RegisterEventHotKey` and require **no Accessibility permission**.
  - **Open Image…** does **not** require Screen Recording permission.
- **Privacy**: Fully offline — no network connections, no analytics, and no cloud uploads.

## Build & Run

### 1. Build the App Bundle

Run the local certificate helper once if you want Screen Recording permission to survive rebuilds (otherwise `scripts/build-app.sh` falls back to ad-hoc signing):

```bash
# Optional (recommended): run once so Screen Recording permission survives rebuilds
scripts/create-signing-cert.sh

# Build build/S-Shot.app (defaults to release; pass "debug" for a debug build)
scripts/build-app.sh

# Launch S-Shot (appears in the top menu bar, no Dock icon)
open build/S-Shot.app
```

You can copy `S-Shot.app` to `/Applications`. If Finder's **Open With** menu does not list S-Shot right away, open the app once to register its document types with Launch Services.

### 2. Package a DMG

```bash
scripts/package-dmg.sh
```

This creates `build/S-Shot-<version>.dmg` (currently `1.0.0`). Because the bundle is signed with a local self-signed certificate rather than Apple notarization, recipients on other Macs must approve it once in `System Settings > Privacy & Security`.

### 3. Run Unit Tests

```bash
swift build && swift test
swift test --enable-code-coverage
```

## Keyboard Shortcuts

### Global Shortcuts

| Default Shortcut | Action |
|---|---|
| `⌥⇧3` | Full-screen screenshot |
| `⌥⇧4` | Region screenshot |
| `⌥⇧5` | Start / stop screen recording |
| *(Not set)* | Window screenshot (assign in **Settings > Shortcuts**) |
| *(Not set)* | Scroll capture: start, or finish the capture in progress (`Esc` cancels) |

All global shortcuts can be changed, cleared, or restored to defaults in **Settings > Shortcuts**. Press `⌘O` while the menu bar menu is open to open the image picker.

### Annotation Window Shortcuts

| Shortcut | Action |
|---|---|
| `P` | Pen |
| `H` | Highlighter |
| `A` | Arrow |
| `R` | Rectangle |
| `E` | Ellipse |
| `N` | Numbered marker |
| `T` | Text |
| `M` | Redact (Mosaic / Blur / Solid) |
| `S` | Spotlight |
| `X` | Eraser |
| `1` / `2` / `3` | Line width (2 / 4 / 8 pt) |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `⌘+` / `⌘-` / `⌘0` | Zoom in / Zoom out / Fit to window |
| `Delete` | Delete selected annotation |
| `Enter` | Done (save/copy output) |
| `Esc` | Cancel (discard annotations, keep preview card) |

## Settings

The fixed-size **Settings** window contains four tabs:

| Tab | Options |
|---|---|
| **General** | Post-capture action (Copy and Save / Copy Only / Save Only), skip annotation, open at login, appearance (System / Light / Dark — applies immediately), language (System / 繁體中文 / English — applies after restart) |
| **Capture** | Image format (PNG / JPG), save folder (default `~/Pictures/S-Shot`), include window shadow, snap selections to on-screen edges, capture shutter sound |
| **Recording** | Show pointer, highlight clicks, frame rate (30 / 60 fps), show red frame; GIF default fps (10 / 20 / 50), output size (1x / 2x), loop playback |
| **Shortcuts** | Region, Full Screen, Window, Scroll Capture, Screen Recording; toggle for macOS shortcut-conflict warnings; restore default shortcuts |

## Architecture

```text
SShotCore  <──  SShotRecordCore  <──  SShotRecord  <──  SShotApp
   ^───────────────────────────────────────────────────────┘
```

Pure business logic lives in `Sources/SShotCore/` and `Sources/SShotRecordCore/` so it can be unit-tested without UI or system capture dependencies; `Sources/SShotCore/` never imports recording modules, and `Sources/SShotApp/` acts as a thin system adapter.

| Target | Responsibility |
|---|---|
| `Sources/SShotCore/` | Screenshot geometry & naming, selection presets & edge snapping, annotation model & renderer, OCR/QR, scroll stitching, and image import (tested by `Tests/SShotCoreTests/`) |
| `Sources/SShotRecordCore/` | Recording state machine, trim ranges, GIF timing & frame merging, recording settings, and stale temp-file selection (tested by `Tests/SShotRecordCoreTests/`) |
| `Sources/SShotRecord/` | System adapters for `SCStream` / `SCRecordingOutput`, MP4 joining & trimming, GIF export, scroll frame capture, and recording UI (tested by `Tests/SShotRecordTests/`) |
| `Sources/SShotApp/` | Menu-bar app shell: ScreenCaptureKit capture bridge, selection overlays, annotation window, preview card stack, pinned windows, settings window, and Carbon hotkeys |

Each target bundles its own `en.lproj` and `zh-Hant.lproj` localization strings, and helper scripts under `scripts/` (`scripts/build-app.sh`, `scripts/create-signing-cert.sh`, `scripts/package-dmg.sh`, `scripts/make-app-icon.sh`) handle app bundling, local signing, DMG packaging, and icon generation.

## Known Limitations

- **Screen recording**: Does not capture system audio or microphone input; window recording, cross-display recording, and video annotations are not supported.
- **Scroll capture**: Phase 1 supports manual downward scrolling on a single display (up to 30,000 px). Automatic scrolling, horizontal or cross-display scrolling, fixed bottom banners/sidebars, and animated or video regions are out of scope. While scroll capture is active, `Esc` is temporarily captured globally and released immediately upon completion or cancellation.
- **Opening images**: Supports raster images only (no PDF or SVG); multi-frame or multi-page files load the first frame; images are capped at 30,000 px per side and 160,000,000 total pixels.
- **Localization**: Supports English and Traditional Chinese (`zh-Hant`) only; changing the app language requires restarting S-Shot.
- **Signing & distribution**: Local builds use a self-signed certificate rather than Apple notarization; opening the packaged app on another Mac requires one-time approval in `System Settings > Privacy & Security`.

## Documentation

| Document | Purpose |
|---|---|
| `docs/specs/SPEC-sshot.md` | Product specification (Spec v1.8, FR / NFR traceability) |
| `agent_docs/TECHNICAL-REFERENCE.md` | Architecture, module inventory, and implementation notes |
| `docs/specs/MANUAL-CHECKLIST.md` | Manual macOS integration verification checklist |
| `CLAUDE.md` / `GEMINI.md` | AI-assisted development workflow & repository conventions (index in `docs/INDEX.md`) |
