# Moonlit Reader

An offline-first, illustrated Android book reader built in **Godot 4.7** by the **MoonlitMaidworks** multi-agent studio.

In personal use, this reader engine has powered **~735 pages** across **4 illustrated volumes** (**40 chapters** and **160 full-page plates**). This public showcase repository contains only the clean reader engine, architecture, and a tiny two-chapter placeholder demo volume—**no private story content, artwork, webhooks, or API keys are included.**

## Features

- **Offline Bookshelf & Persistent Reading Spot:** Atomic JSON state persistence restores your exact chapter and scroll position across restarts.
- **Typography & Themes:** Bundled Literata serif (Regular & Italic), quick `A-` / `A+` font sizing (`24–58`, keeping your paragraph in place), and **Dark**, **Warm Paper**, and **Light** themes.
- **Inline Illustrations & Fullscreen Zoom:** Smooth `1x–4x` pinch-and-pan plate viewer that returns to your exact reading line on close.
- **Spoiler-Safe Cast Peek:** Filters character bios by `volume` and `first_chapter <= current_chapter` so readers never see spoilers from later chapters.
- **Offline Margin Note Queue:** Tap any paragraph to save a quoted edit or margin note locally (`user://reader/notes_queue.json`) with retry-safe upload support when sync is configured.
- **Optional Wi-Fi Content Sync & Update Manifest:** Designed for private repository sync with strict path scoping, SHA-256 + size verification before atomic file swap, and an in-app **Update Available** banner driven by a signed-off `app_update.json` manifest.
- **Automated Headless Testing:** Runs end-to-end UI, state, cast-filtering, and validation checks directly in headless Godot.

## Project Structure

- `game/scripts/main.gd` — Bookshelf, reader, settings, and overlay screens built programmatically.
- `game/scripts/library.gd` — Volume, chapter, plate, and spoiler-safe cast loader.
- `game/scripts/store.gd` — Atomic JSON state persistence (`.tmp` + rename).
- `game/scripts/content_sync.gd` — Optional Wi-Fi sync and `app_update.json` validator (disabled by default via the empty `sync_config.gd` stub).
- `game/scripts/note_queue.gd` — Offline note queue with retry-safe upload hooks.
- `game/scripts/zoom_view.gd` — Fullscreen pinch/pan illustration viewer.
- `game/scripts/theme_kit.gd` — Theme palette and typography helpers.
- `game/tests/smoke_check.gd` — Headless Godot verification suite.

## Running Locally

1. Open `game/project.godot` in **Godot 4.7.2+** and press **Run** to explore the included two-chapter sample volume (*The Clockwork Observatory*).
2. Run the headless verification suite:
   ```bash
   GODOT=/path/to/godot ./tools/run_tests.sh
   ```

## Security & Privacy Design

- **Zero bundled secrets:** `game/scripts/sync_config.gd` is an empty stub. Wireless sync stays off unless you supply your own repository and local build-time token.
- **Strict URL & path guards:** Content sync restricts all reads to a single configured prefix and rejects non-`https://` update URLs.
