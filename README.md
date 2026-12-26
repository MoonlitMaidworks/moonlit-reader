<p align="center">
  <img src="docs/moonlitmaidworks-banner.png" alt="MoonlitMaidworks" width="560">
</p>

# Moonlit Reader

An offline-first, illustrated Android book reader **and two-way reader–writer companion**, built in **Godot 4.7** by the **MoonlitMaidworks** multi-agent studio.

Moonlit Reader is more than a basic reading app. It pairs a portrait book reader with a feedback loop between readers and the writer: readers can attach quoted passage notes that are queued offline and uploaded when sync is configured, and the writer can push new volumes, text corrections, cast lists, and story-direction questions to the app over the air, without reinstalling it.

In personal use, this reader engine has powered **~735 pages** across **4 illustrated volumes** (**40 chapters** and **160 full-page plates**). This public showcase repository contains only the clean reader engine, architecture, and a tiny two-chapter placeholder demo volume—**no private story content, artwork, webhooks, or API keys are included.**

## Screens, Pages & Overlays

The app is built from **9 screens and overlays**:

1. **Animated Splash Screen** — Shows a high-resolution splash still with the series title, and plays a short intro clip over it when one is bundled (`assets/splash/splash_anim.ogv`). If the clip is missing or cannot play, the still stays up. Tap to skip. *(This public template ships the still only.)*
2. **Library Shelf** — Volume cards with cover art, a per-volume reading progress bar, and the chapter you left off on, with **Continue Reading** / **Start Reading**. Quiet **"Updated"** badges show a one-line changelog after a sync and can be dismissed. The shelf also shows an in-app **Update Available** banner, an **Author Questions** banner, a "notes waiting to send" retry button, and a manual **Sync Now** button.
3. **Book Reader View** — A portrait reader set in the bundled open-source **Literata** serif (regular and italic, with bold and bold-italic weights derived from them), with inline illustrations and Android safe-area handling. Your exact reading position is kept across font-size and theme changes and across content updates. The toolbar offers `A-` / `A+`, **Cast**, and **Theme**, the chapter title opens the chapter list, and **‹ Shelf** returns to the library.
4. **Chapter Jump Drawer** — A scrollable table of contents for the open volume, with the current chapter highlighted, for instant chapter navigation.
5. **One-Tap Cast Reference ("Cast Peek")** — A per-volume character directory listing each character's name, role, and short bio. It is spoiler-safe: only characters whose first-appearance chapter has been reached are shown. It opens over the page, so you never lose your place.
6. **Illustration Zoom Viewer** — Tap any inline illustration to open it full screen. Pinch to zoom (up to `4x`), drag to pan, jump to `1x`, `1.5x`, `2x`, or `3x` with the zoom buttons, and read the caption underneath. Closing returns you to the same reading line.
7. **Inline Passage-Note Composer** — Tap any paragraph to quote that exact passage (trim it if you like) and attach an edit suggestion or reading note. Notes go into an **offline-first queue** that is retried automatically on a timer, when the app resumes, and on each sync.
8. **Author Questions Panel** — Lists the open story-direction questions the writer has pushed through sync. The shelf banner shows the newest question, opens the full list with **Read all**, and offers **Mark Answered**.
9. **Settings Screen** — Theme switcher (**Dark**, **Warm Paper**, **Light**), font-size controls with a live preview line, an **Allow cellular sync** toggle (off means Wi-Fi only), **Sync Now** with last-sync status, **Check for App Update**, the pending offline-note count with **Retry Notes**, and the installed app version.

## Under the Hood & Companion Workflow

- **Over-the-Air Volume & Asset Sync:** When sync is configured, the app downloads new volumes, text corrections, updated cast lists, and author questions without reinstalling the APK. Pictures are delta-only: a cover or plate is downloaded only when its SHA-256 differs from the copy already on the device. Every file is size- and SHA-256-checked before it replaces the last good copy, and an open volume reloads on the same line.
- **Two-Way Reader ↔ Writer Loop:** Readers send quoted passage notes from the offline queue, which upload to the configured content repository when sync is available. The writer sends content updates and author questions back through the same sync. The fuller companion workflow also includes a one-tap **Ping Author** button that sends an HMAC-SHA256–signed webhook to tell the writer new notes are ready; that button and its webhook settings are **not included in this public template**.
- **Testing & Companion Publishing Workflow:** This repository includes automated headless smoke tests (`tools/run_tests.sh`, running `game/tests/smoke_check.gd`) that check volume loading, spoiler-safe cast filtering, themes, font sizing, the offline note queue, app-update notice validation, and the empty token stub. The reader is designed to pair with a Markdown-to-JSON book compiler, a versioned changelog publisher, and a build-time secret scanner; those authoring tools are part of the companion workflow and are **not included in this repository**.

## Project Structure

- `game/scripts/main.gd` — Splash hand-off, bookshelf, reader, settings, and overlay screens built programmatically.
- `game/scripts/splash.gd` — Opening splash still, optional intro clip, and tap-to-skip.
- `game/scripts/library.gd` — Volume, chapter, plate, spoiler-safe cast, and author-question loader.
- `game/scripts/store.gd` — Atomic JSON state persistence (`.tmp` + rename), reading positions, and "Updated" badges.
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

---

© MoonlitMaidworks
