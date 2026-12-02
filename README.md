# Viewer for Penpot

A native SwiftUI app to **browse, review and comment on [Penpot](https://penpot.app)
design files from your iPhone**.

It talks to Penpot's RPC HTTP API: it lists your teams, projects and files, **draws the
boards itself as vector graphics** (sharp at any zoom, no server thumbnails needed), shows
whole pages on a native zoomable canvas, and lets you read, write and move comments right
where they belong. Penpot's own web workspace is still one tap away as a read-only live
canvas. It's a **viewer + reviewer** — editing designs is intentionally not supported.

Works with `design.penpot.app` and self-hosted Penpot, up to the current 2.19.

**[Get it on the App Store](https://apps.apple.com/app/id6838299207)** (iPhone, iOS 17 or later).

**Unofficial.** This app is not made by or affiliated with Kaleidos, the company behind
Penpot. "Penpot" and its logo are their trademarks, so the app is called *Viewer for
Penpot* ("Viewer" on the home screen) and has its own icon: an eye drawn as a vector path.

## Features

### Accounts & access

- **Login** against any Penpot instance (cloud `design.penpot.app` or a configurable
  self-hosted server URL), with quick server presets. Each account's `auth-token` cookie is
  kept in the Keychain; servers, emails and cached profiles live in `UserDefaults`.
- **Several accounts**, on one server or several (the SaaS and a self-hosted one): add one
  in Settings, switch with a tap there or by touching and holding the avatar on the
  dashboard, without signing in again. The dashboard names the account's server under
  its title. Logging out of one leaves the others signed in.
- **Penpot links**: share one to Viewer from Mail, Messages, Safari or a chat, or paste a link copied in Penpot, a mail or a chat (the ↗ button on the
  dashboard), and the app opens its file at the board, comment, page or prototype board it
  points to, with the account on its server. A **share link** plays its prototype in the
  app's own player, without an account. Shortcuts can hand links over too:
  `viewerforpenpot://open?url=<link>`.
- **Sign up and password recovery** in-app, including pasting the link from the
  verification / reset email. Both adapt to the server: the app probes `js/config.js` and
  hides what the instance has switched off (registration, terms checkbox, newsletter).
- **Demo login** on servers that enable Penpot's `demo-users` flag. It is hidden on
  `design.penpot.app`, which ships `disable-demo-users`.

### Browsing

- **Teams → Projects → Files**, Drafts, pinned projects, shared **Libraries** and
  **Fonts**; create, rename, duplicate, move and delete, with a **Recently Deleted**
  recovery area and item counts throughout the team dashboard.
- **Recently edited** files surfaced on the team dashboard, newest first.
- **File search** per team on its own screen, with recent-search history and filters
  (by project, shared libraries only).
- **Search inside a file**: pull down on a file for its search field. It finds pages,
  boards and components by name, and the texts and layer names inside every board, as
  Penpot's layers panel does. A text or a layer opens its board in Inspect, the layer
  selected. The index comes with the file's data and is cached beside it.
- **Available offline**: touch and hold a file (or use the switch in its File info) to
  keep it on the device. The app loads its outline and every page and draws all it shows:
  the boards, the canvas' loose shapes, the boards the player can reach with their fixed
  layers, and the assets' pictures. The grid, the canvas, a board with Inspect, the player,
  the search and the assets then work without a connection; comments, versions and sharing
  need one. Copies live in Application Support (iOS doesn't empty it), out of backups,
  per account, and catch up whenever the app is online (a 304 when unchanged). Dashboard →
  **Offline** lists them; without a server the dashboard shows them right away.
- **Swipe a row** to delete, restore, remove or resend — everything is also reachable from
  the row's long-press menu.

### Reviewing

- **Boards rendered on the device**: the app turns each board's page data into SVG and lets
  WebKit draw it into a vector PDF, following Penpot's own renderer: fills, gradients,
  strokes, shadows, layer and background blur, masks, imported SVG and text in the file's
  fonts. Renders are cached per file revision, so a file opens instantly the second time.
  Penpot's exporter is only the fallback.
- **Even stale and huge files**: a design system like IBM Carbon (217 MB of file data) opens
  from a cached outline while it revalidates. Files imported without ever being opened in
  Penpot's editor carry outdated text sizes; the app lays such boards out again (flex
  layout and real text measurement), as the editor would.
- **Board detail**: the board as a vector PDF — zoom in and text stays sharp — with comment
  **pins** overlaid at the right position. Touch and hold a pin to move it. On a wide
  screen (the iPhone Duo's inner screen, landscape) the page's other boards sit in a
  column beside it.
- **Inspect**, as in Penpot's view mode: tap any layer to see its size, position and
  distances to the board's edges, its layout, fills, strokes, shadows, blur and
  typography (HEX, RGBA or HSLA), and its CSS, generated the way Penpot generates it.
  Every value copies with a tap. The Layers tab lists the board's layers as Penpot's
  view mode does, topmost first, to select any of them, groups included.
- **Assets**, as in Penpot's workspace: a file's components (drawn on the device, each
  opens like a board, Inspect included), graphics, colors and typographies (a sample in
  the real font), grouped and searchable, and its **design tokens** by set and type, with
  references and formulas resolved against the active themes. A tap copies a color's hex,
  a typography's CSS or a token's value.
- **Live**: while a file is open, changes others save in Penpot show up within seconds,
  only the boards that changed are drawn again, and the file shows who else has it open.
  Comments refresh on their own.
- **Page canvas**: a whole page natively, boards at their real positions, plus the shapes
  that lie outside any board, layered in Penpot's paint order, on the page's own background
  color; the title switches to the file's other pages. Comment pins live there too:
  open a thread, drop a new comment anywhere (it goes to the board under your finger), move
  a pin, or jump to a thread from the page's thread list.
- **Live canvas**: Penpot's real web *workspace* in a `WKWebView`, read-only — the editor has
  no read-only URL mode, so an injected guard swallows every input event.
- **Prototype player**: plays interaction flows natively on the boards the app draws itself
  (taps, delays, back, links, overlays, shapes fixed while a board scrolls; dissolve, slide
  and push), with fit/fill/100 % zoom, full screen (edge to edge, or within the safe area
  with the status bar) and the page's flows, straight from any page or board. As in
  Penpot, previous / next buttons (or a swipe) and a counter page through the boards, a strip of previews jumps to any of them, and every page plays.
  Its comments mode shows the board's pins and places new comments with a tap. On a
  display connected by cable or AirPlay, the prototype plays full size on its own, without
  the phone's bars and buttons, and follows every tap on the phone. Touch and hold the
  prototype for a **laser pointer**: a red dot that follows the finger, on the phone and
  on the big screen, at the same place on the board. Penpot's own view mode is one menu
  item away.
- **Comments**: an unread inbox across teams, read threads with author avatars, reply,
  resolve, delete, and create a brand-new comment by tapping on the board or the canvas.
  Filter threads (all / only yours / mentions, show resolved) and mention teammates with an
  **@-autocomplete** composer.

### Collaborating

- **Team members & invitations**: roster with roles, invite by email, change roles,
  transfer ownership, remove members and leave a team. Admins and owners can also change
  the team photo.
- **Share links**: create, copy and revoke public view links for a file, with the web
  dialog's comment/inspect audience options.
- **Version history**: named versions and day-grouped autosaves — save, rename, pin,
  restore (with Penpot's automatic safety backup) and delete.

### Assets

- **Export & import**: download a file as `.penpot` (with Penpot's library options when the
  file uses shared libraries), import `.penpot` archives into a project, export a board as **PNG/JPEG/WebP (1x–3x), SVG or PDF** via the share
  sheet, or **several at once** (a page's download button, or "Select" on a board): one PDF
  with a page per board, or their images, as Penpot's own exporter makes them. Publish /
  unpublish a file as a shared library.
- **Font management**: upload `.ttf`/`.otf`/`.woff`/`.woff2` (family, weight and style are
  read from the file itself, chunked upload for large files), rename a family, and download
  a family as a ZIP.

### Look & feel

- Rebuilt in **Penpot's own design language**, verified against its live stylesheet:
  8px corner radius throughout, tonal cards on a flat page, Penpot's button and input
  styles, and its animated pencil loader for loading states.
- **Appearance** (light / dark / system) and **app language** are selectable right on the
  login screen and in Settings, applied instantly without a relaunch.
- **Profile & account**: edit name/avatar, account language, change email, notification
  settings, and account deletion.
- Localized in all 34 languages Penpot itself ships (right-to-left included), using
  Penpot's own terminology from its translation files; uses Penpot's **Work Sans** UI
  typeface, its icon set (no SF Symbols) and brand accent colors (purple on light, cyan
  on dark).

## Requirements

- macOS with **Xcode 15+** (iOS 17 SDK). The app targets **iOS 17**.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the Xcode project from
  `project.yml`.

## Build & run

```bash
brew install xcodegen        # once
xcodegen generate            # creates PenpotiOS.xcodeproj
open PenpotiOS.xcodeproj
```

In Xcode: select the `PenpotiOS` scheme, then run on a Simulator (no signing needed) or a
device. For a device, put your team in a git-ignored `Support/Signing.local.xcconfig`
(`DEVELOPMENT_TEAM = ABCDE12345`). Unlike a team picked under *Signing & Capabilities*,
it survives `xcodegen generate`.

> The generated `PenpotiOS.xcodeproj` and `Support/Info.plist` are build artifacts — run
> `xcodegen generate` after pulling changes, and after adding any file.

## Tests

```bash
xcodebuild test -project PenpotiOS.xcodeproj -scheme PenpotiOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

287 unit tests across 25 files: response decoding, pin geometry, transit parsing, multipart
layouts, font metadata sniffing, search history and settings, the WebView scripts (run in
JavaScriptCore), the file-outline cache, the SVG generator, the inspect CSS generator and
layer picking, the live-update websocket messages, a file's library and design tokens
(references and formulas), Penpot's link formats and a share link's bundle, the file's
search index, files kept offline (revisions, clean-up, the client's fallback), and
WebKit probes that turn SVG into
PDF and lay out a flex row. There are no UI tests.

## Manual test checklist

1. Launch, enter server URL (default `https://design.penpot.app`), email, password → log in.
2. Pick a team → a project → a file.
3. Confirm the boards appear (drawn on the device; a pencil loader shows while one renders).
4. Open a board, zoom in: text stays sharp. Tap an existing comment pin, read the thread,
   post a reply.
5. Tap an empty spot on the board to create a new comment; verify it appears in the
   Penpot web app at the same position.
6. Open a page's canvas (the expand button in its header): zoom, pan, see shapes outside
   boards and the page's comment pins.
7. Touch and hold a file → Make Available Offline; once its ring is full, relaunch with
   `-SimulateOffline YES` (Debug builds): the dashboard lists the file, and its grid,
   canvas, boards, Inspect and player open without the server.

## Project layout

```
Sources/
  App/         App entry point + global app state
  Networking/  RPC client (one extension per domain), session/keychain storage, images
  Models/      Codable models for Penpot API responses
  Features/    Auth, Dashboard, Viewer, Comments, Settings, Offline (SwiftUI screens)
  Common/      Design system (cards, buttons, fields, pickers, swipe actions) + helpers
  Localizable.xcstrings   ~545 keys × 34 languages
  Resources/   Bundled Work Sans fonts
  Assets.xcassets/  App icon, launch assets, Penpot icon set
ShareExtension/  "Share → Viewer": hands a shared Penpot link to the app
Tests/         25 unit-test files
project.yml    XcodeGen project definition
graphify-out/  Generated knowledge graph of the source (see CLAUDE.md)
```

## Notes / limitations

- **Designs cannot be edited.** The embedded canvas is deliberately read-only, and there is
  no drawing or shape editing anywhere. Everything *around* the design is fair game though —
  files, projects, teams, members, fonts, versions, share links and imports can all be
  changed from the app.
- Auth uses Penpot's `login-with-password` and the resulting `auth-token` session cookie.
  `get-profile` sits behind a Cloudflare challenge for non-browser clients, so sessions are
  validated via `get-teams` and the profile/avatar recovered from team membership.
- On `design.penpot.app`, **sign-up and password recovery are also Cloudflare-challenged**.
  The app detects this and links out to the website rather than working around the
  challenge.
- **Board export** to PNG/JPEG/WebP/SVG/PDF needs the server's exporter service (always
  present on design.penpot.app; optional on self-hosted). Viewing boards does not: the app
  draws them itself. Several features also need a recent enough
  Penpot: import ≥ 1.15, templates ≥ 1.19, Recently Deleted ≥ 2.12 (restore and permanent
  delete ≥ 2.13), @mentions ≥ 2.7, version history ≥ 2.4, font upload ≥ 2.17. Only font
  upload and version history show an explicit "unavailable" state; the rest simply degrade
  (a mention is retried without mentions, a missing menu entry stays hidden).
- The on-device renderer follows Penpot's classic renderer. Not covered yet: stroke end
  markers (arrows) and per-run text gradients. Groups and rotated shapes inside a layout that
  the app lays out again keep their stored size.
- The team-wide comment inbox can only list **unread** threads (API limitation); the full
  thread list is available per file.
- Rendered boards and file outlines are cached on disk; everything else needs a connection.
