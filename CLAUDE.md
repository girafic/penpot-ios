# Penpot iOS — working notes for Claude

A native SwiftUI client for browsing, reviewing and commenting on Penpot design files.

**Name and icon: "Viewer for Penpot"**, unofficial. "Penpot" and its logo are Kaleidos'
trademarks (App Review 5.2.1 / 4.1), so the app is *Viewer for Penpot* in the store,
**"Viewer"** on the home screen (`CFBundleDisplayName`), bundle ID
`io.github.girafic.viewerforpenpot` (never `app.penpot.*`), with its own icon: an eye
drawn as a vector path (round nodes like Penpot's path editor, a bezier handle) on the
old icon's gradient (top to bottom `#55D5C6` → `#4C54D0` at 49 % → `#7B2DE3`): white eye,
handle and knobs, `#7EFFF5` iris, `#18181A` pupil. `AppIcon` is that. `LaunchLogo` is the
glyph in one color above "Viewer" (Work Sans SemiBold 26 pt) and "for Penpot" (Regular
15 pt, 60 %), the text as paths; the node rings and the iris are cut out by an even-odd
clip path (a mask would be rasterized in the PDF). The splash (`SplashView`) shows the
same image centred on the whole screen, so the handover from the launch screen is
invisible.
Penpot's logo (`PenpotLogo`) stays only where Penpot itself shows it: the default team's
avatar. The repo and the Xcode target keep the name `penpot-ios` / `PenpotiOS`.

## Use the knowledge graph first

This repo ships a **graphify knowledge graph** of the Swift source in `graphify-out/`.
Before grepping or reading files to understand architecture, call graphs, or "what uses X",
**query the graph** — it's the fastest, most complete map of how a change ripples:

- Ask: `/graphify query "how does the auth/session flow work?"`
- Trace a path: `/graphify path "LoginView" "PenpotClient"`
- Explain a node: `/graphify explain "PenpotClient"`
- Read the map directly: `graphify-out/GRAPH_REPORT.md` (audit + communities),
  `graphify-out/graph.html` (interactive), `graphify-out/graph.json` (raw, GraphRAG-ready).

Coverage: **130 Swift files → 2,942 nodes / 8,013 edges / 150 communities** (Swift AST +
the docs). Highest-connected app-owned nodes: `AppIcon`, `Writer` (the SVG writer in
`PenpotSVG`), `PenpotClient`, `PageCanvasUIView`, `BoardPreviewRenderer`, `FileListItem`,
`PenpotError`. `Models.swift` is the cross-domain bridge —
nearly every feature decodes through it.

## Keep the graph fresh

After changing Swift files, refresh it: **`graphify update .`** (incremental; Swift AST
extraction is free, no API key needed). Never hand-edit anything under `graphify-out/`.
The graph is scoped to the Swift source + README + `project.yml`; icon assets and
asset-catalog JSON are deliberately excluded as noise.

## Project shape

- **Networking/** — `PenpotClient` plus one extension per domain: `+Dashboard`, `+Account`,
  `+Auth` (register / recover / server-capability probe), `+Members`, `+Share`, `+Versions`,
  `+Export`, `+Import`, `+Fonts`. Around it: `SessionStore`/`Keychain` auth, `PenpotError`,
  `RemoteImageLoader`, `JSONCoding`, `FileOutlineCache` (ETag-revalidated outlines),
  `BoardPreviewRenderer` (render queue and disk cache; the exporter is its fallback),
  `PenpotNotifications` (Penpot's websocket, below), `OfflineStore` and `NetworkStatus`
  (files kept offline, below), `FileDirectory` (the files iOS search and Shortcuts offer,
  below).
- **Models/** — Codable Penpot API models (`Profile`, `Team`, `PenpotFile`, `Board`,
  `CommentThread`, `AccountSettings`, …). `PinMath` for board↔pin geometry. `FileAssets`:
  a file's library and design tokens (`TokenLibrary`, `TokenResolver`). `PenpotLink`:
  a link into Penpot, in every shape Penpot makes them (below). `SharedFile`: what a
  share link opens.
- **App/** — entry point (`PenpotApp`), `AppState` (auth/session), `AppSettings`.
  **Several accounts** (`SessionStore.accounts`, one active, `StoredAccount`): each one's
  `auth-token` in the Keychain (`penpot.authToken.<account id>`); servers, emails and the
  cached profiles in `UserDefaults`; the single session of older versions is migrated
  into the first account. Only the *active* account's cookie is in the shared cookie
  storage, so two accounts on one server work: a switch captures the cookie (Penpot may
  renew it), swaps it and rebuilds the screens (`RootView` keys `TeamsView` on
  `AppState.accountID`). A login that doesn't happen (failed, form closed) took the
  active account's cookie of the same host with it: `restoreActiveCookie()`. A 401 signs
  the active account out but keeps it listed; the user's own Log Out forgets it and hands
  over to the next account still signed in. With more than one account, the dashboard
  and the team screens name the active one under their title (`.accountSubtitle()`,
  iOS 26's `navigationSubtitle`): its server, or its email where two accounts share a
  server (`StoredAccount.distinction`); the switch menu shows the same as a second line.
  The file screens leave it out (their bars are full).
  **Penpot links** come in through `viewerforpenpot://open?url=<link>` (`onOpenURL` in
  `RootView`; `PenpotLink.appURL` builds it), the dashboard's Open Link sheet
  (`OpenLinkSheet`, the system `PasteButton`: no paste prompt) and "Share → Viewer" (the
  `ViewerShare` extension, below). `AppState.open` picks the account on the link's
  server (switching to it) or asks (`unopenableLink`: add an account there, or the
  browser); `TeamsView.openPendingLink` pushes the team and the file
  (`FileViewerView(file:link:)`), whose `followLink` goes on to the comment's thread, the
  board (nested ones from their page), the player at the view mode's board, or the page's
  canvas. A link names no file: its name comes with the outline, its team via the project
  (`get-project`). A **share link** (`share-id`) takes that way only for an account signed
  in on its server that can read the file (`PenpotClient.canRead`, `has-file-libraries`
  with that account's token; the active one first); otherwise `AppState.sharedLink`
  presents `SharedLinkView` over whatever is on screen, signed in or not: the pages the
  link shares in the native player, its client in the environment (`shareLinkClient`). No
  comments there (Penpot lets a link's viewers comment only signed in), Penpot's view mode
  in the menu with the `share-id`. The Open Link sheet hands its link over and the
  dashboard opens it in the sheet's `onDismiss`, so what it presents never meets a sheet
  still going away.
- **Features/** — `Auth`, `Dashboard`, `Viewer`, `Comments`, `Settings` — SwiftUI screens.
  `Viewer` holds the on-device renderer (`PenpotSVG` → `LocalBoardRenderer`), the board
  detail (`BoardDetailView`, `BoardVectorView`), the native page canvas (`PageCanvasView`
  with `CommentPinView`s), the live canvas (`PenpotCanvasView`), the native prototype
  player (`Prototype/`: `PrototypePlayerView`), Penpot's own view mode as its fallback
  (`PenpotViewModeView`), the Inspect mode (`Inspect/`), `LiveFile` (live changes and
  presence), the file's library (`Assets/FileAssetsView`) and the file sheets (export,
  share links, versions, info). The file grid selects boards to export together (a
  page's download button, "Select" in a board's menu; `ExportBoardSheet(boards:)`).
  **Printing** (the app's own, `BoardPrinting`): a board's menu in the grid, the board
  detail's ⋮, the selection's printer button and ⌘P hand the on-device vector PDF, a page per
  board, to the system's print panel (`.boardPrinting($job)`, a pencil while it draws).
  The file's search (`FileSearchView`: `FileSearchModel`, `FileSearchResultsView`;
  the index `FileSearchIndex` in `Models/FileSearch.swift`) is the grid's `.searchable`.
  `Settings/AccountsSection` lists the other accounts.
- **Features/Offline/** — "Available Offline" (`OfflineFiles`, `OfflineViews`): a file kept
  whole on the device. Saving loads the outline and every page (`get-page`) and has all
  the screens show drawn (or taken from the cache): each root board as PDF + preview, the
  canvas' islands, every board the player can reach (`viewerBoards`, flow starts, their
  destinations, on and on) or its `scroll-`/`fixed-` layers, components, media and
  typography samples. `OfflineStore` keeps them in Application Support (not Caches, which
  iOS empties), out of backups, per server and file, for a list of accounts; pages and
  renders are named by revision (`<page>_<revn>.json`, `<id>_<revn>_v<renderVersion>`),
  so a save in progress never passes an old page or picture off as the new one, and an
  app with a new `renderVersion` draws them again. Readers fall back to it: the client's
  `pageJSON`/`page` answer from the copy when it is at the shown `revision` (no request),
  or offline; `BoardPreviewRenderer.loadFromDisk` after its cache (exact revision online,
  the newest kept offline); the file screen takes the kept outline offline and says so.
  **Offline nothing is drawn** (`LocalBoardRenderer` refuses): fonts and images come from
  the server, and a board drawn without them would be cached wrong for its revision. A
  missing connection is no failure against the board or server (`Outcome.offline`).
  Copies catch up when the dashboard loads and a kept file opens (`get-file` with the
  freshest ETag, the file screen's or the copy's: a 304 when unchanged). The user's own
  Log Out removes the account's copies. Debug builds take `-SimulateOffline YES`: every
  request fails as without a connection, which the Simulator (the Mac's network) can't
  otherwise show. Entry points: a file's context menu, File info's switch, Dashboard →
  Offline, and the dashboard itself when the server can't be reached.
- **Favorites** (`Dashboard/Favorites.swift`, the app's own: Penpot has pinned projects
  only): files and boards kept at hand, per account, newest first, in Application Support
  (`Favorites/<account id>.json`, out of backups). Added from a file's or board's context
  menu, the board detail's ⋮ and File info's switch; listed under Dashboard → Favorites (the
  sidebar's row on wide screens), a board with the newest preview the app drew of it
  (`cachedPreviews`), else Penpot's thumbnail, opening in its file through a link to it. A file that opens updates
  its favorites' names and boards. The user's own Log Out and removing an account forget
  them.
- **iOS search and Shortcuts** (`FileDirectory`, `Spotlight`, `App/Shortcuts.swift`): the
  files each account knows, each team's recent files (`get-team-recent-files`, the ten
  last changed per project) read with its projects when the dashboard loads (at most
  every 30 minutes), and the files opened in the app (the last 50 beyond those). They
  are kept in Application Support (`FileDirectory/<account id>.json`, out of backups)
  and in Spotlight, an item per file (`<account id>/<file id>`, the account as its
  domain); a tap opens it with that account (`AppState.openKnownFile`,
  `open(_:accountID:)`). The root boards of a file opened in the app (at most 500) are
  items too (`<account>/<file>/<page>/<board>`, in the domain `<account>.<file>`), with
  the newest preview the app drew of each as a 240 px thumbnail
  (`BoardPreviewRenderer.cachedPreviews`), indexed anew at every open; a tap opens the
  board (`page-id`/`board-id` in the link). A file that goes takes its boards along. App Intents: `OpenFileIntent` (opens the app), `ExportBoardIntent`
  (Penpot's exporter, hands the file to the shortcut; its boards depend on the file,
  `@IntentParameterDependency`), with `FileEntity`/`BoardEntity`. Shortcuts run without
  the app's screens: another account's requests carry its token by hand
  (`ShortcutClient`). The user's own Log Out and removing an account forget both; a file
  the server says is gone leaves them.
- **Handoff** (`App/Handoff.swift`): the file, page, board, player and share link screens
  offer their Penpot link as an `NSUserActivity` (`io.github.girafic.viewerforpenpot.viewing`,
  `webpageURL`; declared in `NSUserActivityTypes`): a Mac opens it in its browser (the
  workspace with `page-id`/`board-id`, the view mode with `frame-id`), another iPhone in the
  app (`onContinueUserActivity` → `AppState.open`). A share link's player hands over the
  link itself. The Simulator can't show Handoff; it needs two devices on one Apple Account.
- **ShareExtension/** — "Share → Viewer" (`ViewerShare` target,
  `io.github.girafic.viewerforpenpot.share`): the first Penpot link among what another app
  shares (a URL, or text with one) goes to the app as `viewerforpenpot://open?url=`. A
  share extension has no API to open its app (`NSExtensionContext.open` serves widgets
  and iMessage apps only; `UIApplication.open` is unavailable to extensions at compile
  time), so it reaches the `UIApplication` through the responder chain and calls
  `openURL:options:completionHandler:` by selector. Where that fails (iOS may close it
  one day), the link goes to the clipboard with "Open Viewer and paste it there with ↗."
  It shares `PenpotLink`, `Typography`, `Color+Penpot` and `PenpotButtonStyle` with the
  app, bundles the Work Sans fonts and has its own string catalog
  (`ShareExtension/Localizable.xcstrings`; three of its four strings are the app's).
- **Common/** — the design system (below) plus `RemoteImage`, `PenpotAvatar`, `StateViews`,
  `Typography`, `AppIcon`, `FontFileMetadata` (CoreText font sniffing), `FlowLayout` (a row
  that wraps between its items, never inside one: the file's assets row, whose counts go
  under "Assets" where a design system's don't fit beside it).

## Design system — use these, don't hand-roll

Every screen is built from `Sources/Common`; there is no `List` or `Form` left in the app.

| Component | Use for |
| --- | --- |
| `PenpotCard` / `PenpotCardRow` / `PenpotCardDivider` | grouped rows — the `List` replacement |
| `.penpotField(label:error:)` | every text input |
| `PenpotPasswordField` | every password input: Penpot's eye shows and hides what was typed |
| `.buttonStyle(.penpot(.primary/.secondary/.ghost/.link/.destructive))` | every button |
| `PenpotMenuPicker` | a dropdown in a card row's trailing slot |
| `PenpotSegmentedPicker` | tab switchers |
| `.penpotSwipeActions(id:)` | swipe-to-delete on a row |
| `.penpotPageBackground()` | screen background |
| `PencilLoaderView` / `PencilLoadingBadge` | loading states |
| `AppIcon` | every icon. No SF Symbols anywhere |
| `PenpotMenuChoices` / `PenpotMenuCheckLabel` | single choices and toggles inside a `Menu` |
| `.toggleStyle(.penpot)` | every `Toggle`: Penpot's 30×18 switch (×1.2), not iOS 26's 63×28 one |
| `.navigationChromeFollowsAppearance()` | a page or page state with no scroll view (see the traps below) |
| `.penpotShortcuts(isActive:_:)` | what keyboard shortcuts do on a screen; never SwiftUI's `keyboardShortcut` |
| `.penpotRefreshable { }` | pull to refresh; never SwiftUI's `refreshable` (see the traps below) |
| `.accountSubtitle()` | a dashboard or team screen: the active account under the title |
| `.penpotReadableWidth(.auth/.form/.list/.table)` | a screen's column of cards or fields, centred on wide screens: Penpot's 412 (sign-in; `EmptyStateView` and `ErrorStateView` too), 500 (settings forms, tabs and bottom bars), 712 (lists), 1000 (team tables); grids of files stay wide |

**Icons** come from Penpot's set via `Scripts/fetch-penpot-icons.sh`. Penpot's icons are
Feather icons scaled to 2/3. Icons Penpot lacks are drawn in that style in
`Scripts/penpot-icons-extra/`. A `Picker` or `Toggle` inside a `Menu` would draw Apple's
checkmark, so menus use `PenpotMenuChoices` with Penpot's `tick`. `.searchable`'s glyphs
and the back chevron are swapped via UIKit appearance in `PenpotApp`. The one SF Symbol
is outside the app: an App Shortcut's tile in Shortcuts and Spotlight, whose iOS 17 API
takes only a system image name (`ViewerShortcuts`).

Verified against Penpot's own live CSS and `penpot/penpot@develop`, so change these only
with equal evidence:

- **8px radius everywhere** (`$br-8`) — cards, inputs, buttons, tabs, thumbnails. The one
  exception is the dashboard library badge, which Penpot gives 6px on a 32px square.
- **Inputs have no visible border at rest.** Penpot declares `border: 1px solid
  var(--input-border-color)`, but that token and `--input-background-color` both resolve to
  `--color-background-tertiary`, so it is the fill color. The accent border is the *focus*
  signal, 1px, and the fill does **not** change on focus.
- **Field labels are `--color-foreground-primary`** (pure black/white), 12px uppercase at
  weight 500 — not a muted gray.
- **Links** (`forgot-pass-link` / `register-link` / `demo-account-link` share one rule):
  14px weight 400, `--color-accent-primary`, no fill, no padding, sentence case, underline
  only on hover → mapped to the pressed state on touch.
- Filled buttons uppercase their label at the **display layer** (`.textCase`), never in the
  string catalog — casing rules differ per language.

## SwiftUI traps that already bit us

- **`.swipeActions` is `List`-only** and fails *silently* elsewhere. That is why swiping
  vanished with the `List` removal; `PenpotSwipeActions.swift` restores it as a nested
  horizontal `ScrollView` (UIKit arbitrates perpendicular nested scrolling correctly, so a
  hand-rolled `DragGesture` fighting the vertical scroll is not needed).
- **`.listRowBackground` is also `List`-only** — same silent no-op.
- **A `Section` is not a view**, so no background or border can be drawn behind a whole list
  section. That is the reason `PenpotCard` exists at all.
- **`ButtonStyle.makeBody` cannot read `@Environment(\.isEnabled)`** — an inner `View`
  struct must, or every `.disabled()` call site renders as enabled.
- **`.frame(maxWidth:)` does not make a `Text` re-wrap.** Only a *definite* width is
  proposed down to the text; a max just clips it. `PenpotSwipeActions` uses a fixed width.
- **`Dictionary.values.first` is non-deterministic per launch** — it made file covers appear
  to shuffle. Sort before picking.
- **iOS 26 only refreshes the navigation chrome on a light/dark switch when the page has a
  scroll view.** Without one, the page turned dark but the bar title, the glass back/toolbar
  buttons and the status bar stayed light (dark text on black) until the page was pushed
  again — the board detail and every loading/error/empty state. The bar's trait collection
  stays cached even though its superview's is current; no layout pass or override fixes it,
  and the glass buttons sit in a separate private container anyway. Pages (or page states)
  without a scroll view call `.navigationChromeFollowsAppearance()`, an empty disabled
  `ScrollView` behind the content; `LoadingView`/`ErrorStateView`/`EmptyStateView` already
  do. Never add it beside a real scroll view: iOS 26 takes that one for the scroll-edge effect.
- **`configurationForConnecting` must not read `connectingSceneSession.configuration`.**
  With `@UIApplicationDelegateAdaptor` (for the external display's scene), reading it asks
  the delegate again, without end: the app hung on the launch screen, 1,600 calls in ten
  seconds. Return `UISceneConfiguration(name: nil, sessionRole:)` for SwiftUI's own roles;
  SwiftUI fills in its delegate.
- **A restored scene session doesn't ask `configurationForConnecting`.** iOS keeps the
  external display's session across launches and restores it by looking its
  configuration's name up in the Info.plist, which declares none: the scene came without
  a delegate, the app never heard of the display (no switch in the player's menu) and
  the display stayed black. `ExternalDisplay.start()` watches `UIScene` connect and
  disconnect notifications (and the scenes already connected) instead.
- **Mutate `@Observable` UI state on the main actor.** `AppState` wasn't isolated, so
  `bootstrap()` set `phase` from a background executor and the app could hang on the
  splash screen. It is `@MainActor` now; keep new observable state classes that way.
- **A state change reaches views a moment later, and leaving views get it too.** An
  account switch sets up the next account (`SessionStore`, even `AppState.client`) before
  the last account's screens are gone, so they took a pending link along with them. Such
  handlers check that their own account is the active one and `phase` is authenticated.
- **Replacing a `NavigationPath` element with another of the same type keeps the view's
  state.** A second link to the same file found the first one's view, which had followed
  its link already: each opened link is its own identity (`LinkedFile.opened`, `.id`).
- **A view's `.task` ends as soon as another view is pushed over it.** The file grid's
  websocket ran in a `.task` and closed the moment a board detail opened, exactly when
  live changes matter. Anything that must outlive navigation inside a screen belongs to an
  object with its own `Task` (`LiveFile.start`), ended by `.onRemoval`
  (`LiveFile.stop`), which comes when the screen is closed, also from under a board. Not by
  `deinit`: the link that opened a screen holds its initial state, so every file ever
  opened kept its socket, and opened again it showed the user themselves as "Also in this
  file" (1.4 and before).
- **iOS 26 never frees a closed screen's refresh control** (a layout constraint of the
  navigation bar holds it), and SwiftUI's `refreshable` action holds the screen's view with
  all its state: every file opened stayed in memory, pages and search index included.
  `.penpotRefreshable` leaves the control an empty box. **`userActivity` leaks too** (its
  closure and tracking state hold each other), so `.handoff` keeps its own list of offers
  (`HandoffOffers`, the topmost screen's link). To check: open two files in turn by link,
  then `heap <pid> | grep LiveFile` (one is right) and `leaks <pid>` (on the iPad simulator).
- **A `UIViewRepresentable` with an empty `updateUIView` never shows new input.**
  `BoardVectorView` kept its first PDF; a board redrawn live stayed old until it swaps the
  page in `updateUIView`.
- **Wide screens** (≥ 600 pt: an iPad window, the iPhone Duo's inner screen, landscape):
  the board detail has Penpot's view-mode sidebars, decided by the width, never by the
  device. Left: the page's boards (200 pt), or while inspecting the layers
  (`InspectLayerList`, Penpot's `inspect/left_sidebar.cljs`) where both sidebars fit;
  right: the inspect panel (without its Layers tab when the layers are a sidebar), or the
  comments list (`CommentListSidebar`, Penpot's "Show comments list", a checkable entry in
  ⋮ replacing "Comments in this file" there, `board.showsCommentsList`). Sidebars are
  Penpot's 318 px (at most 45 % of the width), the board keeps at least 360 pt, so both
  sidebars need ~1000 pt and the board column steps aside where it doesn't fit. The
  zoomed board pans to its edges and no further (`PinMath.clampedOffset`; unzoomed it
  stays put) and is clipped to its column, `contentShape` included: `clipShape` alone
  leaves the hidden part taking the sidebar's taps. Below
  600 pt the panel sits under the board. The page canvas has the comments list on the
  right too and, where the canvas keeps 640 pt beside it (a tablet, not a phone in
  landscape), Penpot's workspace sidebar on the left (`PageSidebar`: the pages, then the
  page's root boards; a board is fitted into the view, `CanvasFocus.rect`, a focus only
  ever on its own page). Its sidebars take the canvas' light or dark, as its bar and
  status bar do: on a dark page a light sidebar hid the clock. The player shows the comments list beside the stage in comments
  mode only, never in full screen, as Penpot's view mode; its boards stay in Penpot's
  strip at the bottom. One setting for all three (`comments.showsList`); the widths are
  `WideLayout`'s. The dashboard, in a regular-width window at least 700 pt wide, is a
  `NavigationSplitView`: Penpot's dashboard sidebar (`DashboardSidebar`, the inbox and
  files kept offline above Penpot's team selector, then the team's search, recent files,
  projects, drafts, members, sources, recently deleted and pinned projects; counts from
  `TeamOverview`, which the phone's team screen reads too) and the pick beside it in its
  own `NavigationStack`, so the sidebar stays while a project or file opens there; the
  system's button hides it. Settings is a pick too: the profile at the sidebar's foot
  (Penpot's `profile-section*`, avatar and name, touch and hold switches accounts), not
  in its bar, where in an iPad window the avatar ran into the window's buttons. Every pick
  starts the stack anew (`TeamsView.fromTheStart`): a screen pushed with its own link isn't
  in `path`, and the split view keeps its detail screens even under a new identity, so
  `NavigationProbe` pops the UIKit stack first and the pick follows a turn later (in the
  same turn the new screen's first load is cancelled, a pushed one stays blank).
  In an iPad window smaller than the screen iPadOS puts its window buttons into the
  sidebar's bar (`WideLayout.hasWindowControls`): no title there, and the avatar keeps its
  distance. Sheets go through `.penpotSheetDetents`: in the middle of an iPad's window a
  half-high one is wrong, lists take the system's size, small dialogs a `centeredHeight`.
  iPad windows resize freely only because `UISupportedInterfaceOrientations~ipad` lists all
  four orientations; without it iPadOS scales the app like an old full-screen one.
  Below that width, or compact, the phone's stack. Never let the
  split view collapse on its own: its compact mode only navigates from a `List`. The widths come from `trackingWidth`, so the
  safe areas count: a Pro Max in landscape has ~830 pt. Xcode 26.6 has no Duo simulator;
  an iPad or a phone in landscape stands in.

## Penpot API gotchas (bite easily)

- Responses are **camelCase**, request params are **kebab-case** (`file-id`, not `fileId`).
- **`GET` is only allowed for commands starting with `get-`**; anything else must be a POST
  or the server answers **405**. This broke `search-files`.
- `get-profile` is Cloudflare-challenged (403) for the app — validate sessions with
  `get-teams`, recover the profile/avatar via `get-team-members`. Map HTTP 403 to a
  non-fatal error, never to "logged out". A 403 *with* a JSON `code` body is a real server
  error and is surfaced as such; HTML/empty means Cloudflare.
- The **five unauthenticated auth POSTs** (register/recover) are Cloudflare-challenged on
  the SaaS. Link out to the website — never attempt to evade the challenge.
- `/api/export` speaks **transit**, and Penpot registers a *custom* tag: the download URI
  arrives as `{"~#uri": "…"}`, not a plain string.
- **A file's library is only in `get-file`** (`data.components`, `colors`,
  `typographies`, `media`, `tokensLib`), so it is kept with the cached outline
  (`FileOutline.assets`); an outline cached before that has none and is loaded anew once
  (no `If-None-Match`). Components v2 carry `mainInstanceId`/`mainInstancePage`, and the
  main copies are usually *nested* frames: `Page.drawing(board:)` draws any shape alone
  (frames as boards, others at their visual bounds), and the board detail opens them.
  Components of v1 files (Penpot's own Design System template) have only id, name and
  path: nothing to draw. Deleted components stay in the map with `deleted: true`. Media
  ("Graphics", v1; v2 turned them into components) is served at
  `/assets/by-file-media-id/<id>`, mostly SVG, which only WebKit draws
  (`PenpotSVG.mediaDrawing`). Component thumbnails, where the editor made them, are object
  thumbnails tagged `component`. Typography samples are "Ag" in the real font through the
  renderer too (`PenpotSVG.typographySample`, a document job of `LocalBoardRenderer`).
- **Design tokens arrive as DTCG JSON** (`tokensLib`): sets as top-level keys (tokens
  nested in groups, `$value`/`$type`/`$description`, a group's `$type` inherited),
  `$themes` (`selectedTokenSets` → `enabled`), `$metadata` (`tokenSetOrder`,
  `activeThemes` as `group/name`, `activeSets`). Penpot's tokens panel shows one set's
  tokens by type (types sorted by Penpot's key, titles from `token-properties`, English in
  Penpot too) and resolves them against the active sets in order, the selected set on top;
  `TokenResolver` does that, references (`{accent.700}`) and arithmetic with one unit
  (`{base} * 3`) included.
- **Google font files come from `fonts.gstatic.com`**, even through Penpot's
  `/internal/gfonts/css` (design.penpot.app too): the renderer contacts Google for designs
  in Google Fonts. The privacy pages say so.
- Server capabilities have no RPC — probe **`{server}/js/config.js`** and parse
  `penpotFlags` (`PenpotClient+Auth.swift`). `design.penpot.app` ships
  `disable-demo-users`, so the demo-login link is hidden there.
- `get-file` is sent **without** a `features` param on purpose (servers then inline page
  data); pointer pages are still resolved via `get-file-fragment` → `get-page` as a
  robustness fallback. Declaring features is no shortcut: the server then demands every
  team feature.
- **`get-file` is huge for design systems**: Carbon is 217 MB of JSON and 51 s, of which
  the grid needs ~80 KB. So `FileViewerView` shows a cached `FileOutline` at once and
  revalidates with the ETag (`If-None-Match` → 304 in ms; the ETag covers revn, vern and
  permissions). A first open shows `get-page` (first page only, under a second) while the
  whole file loads.
- **A file's search reads the same page data.** Penpot's layers panel searches layer
  names and text content; the app does that for the whole file, plus pages, root boards
  and components by name. `FileSearchIndex` holds every text (the content tree's leaves,
  `Shape.text`, decoded for text shapes only: a path's `content` is geometry) and every
  named layer, once per root board, without the root boards (the outline has them) and
  without what Penpot hides. It is built from `get-file` with the outline
  (`FileOutline.search`, never encoded with it) and cached *beside* it
  (`<file>.search.json`): Plants-app's is 150 KB to the outline's 63 KB, and the grid
  must open from the outline alone. A 304 leaves the cached index; an outline cached
  before the index (or an index of another revision) makes the search fetch the pages
  one by one (`get-page`) the first time someone searches, then caches them. Pages that
  changed live come from `LiveFile.searchEntries`. A hit opens its root board in Inspect
  with the shape selected (`BoardDetailView(inspectShapeID:)`); one outside every board
  opens the page canvas.
- Board thumbnails: `get-file-object-thumbnails` is keyed by
  `"<file-id>/<page-id>/<frame-id>/frame"`; media served at `/assets/by-id/<id>`.
- **A comment's `frame-id` depends on where it was made.** Penpot's editor takes the
  topmost frame under the click, nested ones included (`get-frame-id-by-position`: a
  table cell); its view mode, and this app, take the root board. The view mode then only
  shows threads of that root board. The board detail also shows threads on frames nested
  in it (`PinMath.thread(_:isOn:pageBoardIDs:)`: a frame that is no root board of the page,
  at a position inside the board); the page canvas shows every thread of the page.
- Team-wide comments can only be listed as **unread** (`get-unread-comment-threads`); the
  documented `team-id` on `get-comment-threads` is ignored.
- The canvas embeds **`#/workspace`** — Penpot's real *editor*, because its read-only state
  is not reachable by URL. `readOnlyGuardJS` swallows every trusted input event; CSS-hiding
  alone does not prevent edits. Only the prototype view mode uses `#/view`, and that one
  needs no guard.
- **The view mode's `index` is not paint order.** It counts Penpot's `get-viewer-frames`:
  every frame of the page, nested ones too, minus `hide-in-viewer`, the topmost layer
  first and a frame before the frames inside it; flex/grid children by z-index
  (`PenpotPage.viewerFrameIDs`). The root's `shapes` lists the bottom layer first, so
  reading it in order opened the wrong board. The route also takes `frame-id` (≥ 1.19.2),
  which wins over `index`; `PenpotViewModeView` sends both.
- **Penpot routes by query string since 2.19**: `#/workspace?…` is redirected to
  `/?screen=workspace&…`, `#/auth/login` to `/?screen=auth-login`, and navigation uses
  `pushState` (no `hashchange`). Never read `location.hash` for the route: use
  `PenpotWebView.routeJS` (`__penpotRoute()`, both formats). The input guard keyed on the
  hash went inert and the canvas became editable, so it now fails closed: everything is
  blocked except the `auth-*` screens. The app keeps building `#/…` links because servers
  before 2.19 only understand those.
- **Links Penpot hands out** (`PenpotLink` reads them all): the comment emails still use
  the hash route (`format-comment-url`: `file-id`, `page-id`, `team-id`, `comment-id`);
  "Copy link" with boards selected adds one `board-id` per board (`copy-link-to-clipboard`,
  nested frames too); the view mode has `section`, `index`, `frame-id` and, for share
  links, `share-id`; Penpot 1 put ids in the path (`#/workspace/<project>/<file>`,
  `#/view/<file>/<page>/<index>`, `#/dashboard/team/<team>/projects/<project>`).
- **A share link without a session gets only `get-view-only-bundle` and
  `get-file-fragment`** (`::rpc/auth false`). `get-page`, `get-font-variants` and the
  comment commands take a `share-id` too, but answer 401 without a session. So
  `SharedFile` keeps the bundle's pages (only those the link shares; pointers fetched
  as fragments) and the team's fonts, and a client made with it (`PenpotClient.shared`)
  hands them to the player and the renderer. The bundle is fetched with a cookie-less
  session (`URLSession.shareLink`): with a member's cookie the server would send the
  whole file. **Since 2.18 `/assets/by-file-media-id/` checks read access** and takes
  `?share-id=` (Penpot's `resolve-file-media`): without it a link's images were WebKit's
  "?" glyph, so the writer appends it (`PenpotSVG.Page.shareID`). `/assets/by-id/`
  (fonts) stays public. The exporter needs a session: a link's boards render on the
  device only.
- **Board thumbnails are made by the web editor, not the server.** `get-file-object-thumbnails`
  is empty for imported/template files until someone opens each page in Penpot's
  *classic* renderer. The WebGL renderer (`render-wasm/v1`) skips thumbnail generation
  entirely (`data/workspace/pages.cljs`), so files only ever opened with it never get any.
- **Boards are rendered on the device** (`LocalBoardRenderer`): `get-page` →
  `PenpotSVG` (an SVG document per board, following Penpot's classic renderer
  `render.cljs`/`ui/shapes/*`) → hidden `WKWebView` → `createPDF`. The PDF feeds the
  board detail and the native page canvas (`BoardVectorView`, a `CATiledLayer` that
  re-tiles under zoom), and a bitmap drawn from it is the preview where Penpot has no
  thumbnail. Text is HTML in a `foreignObject` laid out from the content tree, like the
  editor: the stored `positionData` can be stale (the exporter cuts "Back Toke" from it).
  Fonts: `/fonts/sourcesanspro-*.woff`, Google fonts via `/internal/gfonts/css`, team
  fonts via `get-font-variants` → `/assets/by-id/<woff1FileId>`.
- **WKWebView traps of that renderer**: outside any window WebKit throttles timers and
  font loads (renders stall); a view removed from the window after loading never
  finishes `createPDF`. So the web views sit at the bottom of the window, covered.
  One document for a whole design-system page made `createPDF` take seconds *per board*
  (it paints the whole document), hence one document per board. Two workers, newest
  request first; `createPDF` of a text-heavy board is real work (~0.8 s on a Mac).
- **`createPDF` cuts a rect taller than 14,400 pt** (200 in, PDF's page limit) into pages
  of at most that height; a wide one stays one page. A render is all its pages, one under
  the other (`CGPDFDocument.drawBoard(in:rect:)`, `boardSize`): drawing page 1 alone
  stretched it over the whole board (a 19,853 pt document: narrow letters, a tall map)
  and lost the rest. An exported PDF keeps WebKit's pages.
- **`createPDF` turns every element with a `filter` or a `mask` into a bitmap** (2× on
  a Mac), children and text included: a card with a drop shadow came out stair-stepped
  under zoom. So shadows are drawn from *copies* of the shape (`shadowed`: drop shadows
  under it, inner shadows over it) and the shape itself carries no filter; an opaque
  board casts its shadow from its outline, so its children aren't laid out twice. Plain
  opaque masks become clip paths. Only layer blur keeps one filter (blurred anyway).
  Shadows **without blur** are paths, no filter at all (`hardShadow`): Penpot's filters
  read a hard alpha, which for a filled, untransformed rect/board/ellipse is its outline
  (`alphaIsOutline`; a fill-less board counts when filled children cover it). Carbon draws
  table rules as 1 px inner shadows, ~350 per board: as filters a 1080×6510 board took
  19 s on a Mac and failed on an iPhone 13 mini; as paths 1.1 s.
- **Background blur** (WebGL-renderer only, `backgroundBlur` on the shape) is CSS
  `backdrop-filter` in Penpot's own SVG export, which WebKit **never** draws into a PDF
  (nor into an offscreen snapshot). So the writer tracks the markup written so far
  (`backdrop`, only on pages that have one) and draws a blurred copy of it, cut to the
  shape, before the shape. Its sigma is render-wasm's `0.57735 × value + 0.5`; layer blur
  keeps the classic renderer's `stdDeviation = value`.
- **Bullet lists** (Penpot 2.21, `listStyleType: "disc"` on a paragraph; only render-wasm
  draws them, `list_marker`): a dot of radius 0.16 × font size (at least 1.5) in the first
  run's paint (an empty item borrows the item before), centred 0.32 × font size above the
  baseline, 0.33 × font size before the text box (after it in RTL), so outside the box
  (`bulletReach` grows `visualBounds`). **WebKit misplaces positioned elements inside a
  `foreignObject`**: with `position: relative/absolute` the bullets and their whole
  paragraphs landed off the board. So a bullet is an unpositioned inline-block pulled out
  by a negative `margin-inline-start`.
  Raise `BoardPreviewRenderer.Key.renderVersion` when renders change, or the cache keeps
  showing the old ones.
- **Files nobody opened in the editor carry stale geometry.** Imported files (Carbon-v48)
  have texts without `positionData` whose stored sizes are far off (a 54 px headline
  stored 106 px wide), so the flex layouts around them are stale too and texts overlap.
  Penpot's editor re-measures such texts when a page opens, reflows and *saves* (a revn
  bump). So boards with such texts get a layout pass first (`needsLayout`): `layoutProbe`
  mirrors the board as HTML (flex → CSS flexbox, children in *reverse* `shapes` order,
  `stretch` acts as start for items that aren't `fill`), WebKit measures it
  (`layoutScript`), and the writer translates moved shapes and resizes texts and hug
  boards. Only stale texts and the layouts holding them reflow; the rest keeps its stored
  geometry, as in Penpot, where a hug board whose content didn't change keeps its size.
  Root boards keep their size (their document is that rect).
- **Imported SVGs keep their own coordinates** in `svgDefs` (clip paths, masks, filters):
  the classic renderer maps them per shape (`svg-transform-matrix`, ids prefixed per
  render), the WebGL renderer ignores `clip-path`, `mask` and `filter` in `svgAttrs`
  altogether (its `SvgAttrs`: fill rule, line cap, join). The writer emits the defs
  unmapped, so a clip landed beside its shape and cut it away (the ring of the
  "#1 Community" sticker); shapes now leave those three attributes out, like WebGL.
  `svg-raw` content keeps its own clip paths (WebGL draws it through Skia's SVG DOM).
  Children of an `svg-raw` `defs` are never drawn, in either renderer.
- The exporter (`/api/export`) is only the fallback now. It is scarce: 5 headless
  browsers per instance, 10 s to get one, else a 500 `~:timeout`; a 504 marks the board
  as failed for the session (`BoardPreviewRenderer`, one job at a time).
- **Several boards in one exporter job** (`exportBoards`): images through
  `export-shapes` (several come as a ZIP), a PDF through `export-frames` (Penpot's
  "Export boards as PDF", joined server-side with `pdfunite`). The exporter renders a
  job's boards on the page of its *first* export (`prepare-exports` groups by type and
  scale only), so a board of another page times out (500, `locator.waitFor`): one job
  per page, the pages' PDFs joined on the device (`BoardRenders.joined`), their images
  shared as a file per page. `export-frames` needs `is-wasm` (a spec error on nil; the
  web always sends it) and only waits for its file since 2.19; where it fails, the PDF
  is drawn on the device (`BoardRenders.document(of:)`). One board in a job takes the
  job's `name`, so it goes without one. The resource `uri` is built from
  `PENPOT_PUBLIC_URI` (a devenv's `https://localhost:3449`, self-signed), so the
  download goes to the server the app talks to (`PenpotClient.reachable(_:on:)`).
- **Live changes come over Penpot's notification websocket** (`/ws/notifications?session-id=<uuid>`,
  `PenpotNotifications`), authenticated by the `auth-token` cookie and *not* behind
  Cloudflare's challenge on design.penpot.app (a 401 transit body without the cookie).
  The server writes transit `json-verbose` (`{"~:type":"~:file-change","~:revn":20,…}`),
  reads either form; the client sends `subscribe-file` and gets `file-change` (with the
  changes: page ids, shape ids), `join-file`/`presence`/`leave-file`/`disconnect` (who
  else has the file open), `pointer-update` (where their pointer is: `page-id`,
  `position` in canvas coordinates) and `file-restored`/`file-deleted`. A session never
  hears its own messages. The page canvas draws the others' pointers as Penpot's
  workspace does (`session-cursor*`, `viewport/presence.cljs`): its pencil path in the
  session's color (the first free one of `presence-palette`), the name beside it (over 16
  characters cut to 12 + "..."), gone 5 s after the last move (`LiveFile.pointers`,
  `PresenceCursorView`). To see them without a second person, a script can log a demo
  account in, open the socket with its cookie and send `subscribe-file` and
  `pointer-update`s (Node has a global `WebSocket`). **Comments send nothing**, so open boards, canvases and players fetch
  their threads every 20 s. `LiveFile` fetches each touched page again (`get-page`),
  marks the boards whose shapes changed (their subtrees' JSON fingerprints, or the
  changes' shape ids before it has the earlier page) and gives only those a new render
  revision (`BoardRenders.boardRevisions`; islands follow `pageRevision`); every other
  board keeps its cached render, and Penpot's stale thumbnail stays until the new
  preview is drawn. A reconnect, page changes or a restore revalidate the outline.
  **What others saved is listed** (`LiveFile.changes`, the app's own; Penpot's history
  panel shows one's own undo steps): `file-change` names its `profile-id`; who changed
  which boards of which page, one entry per person and page within five minutes
  (`record`), pages added/renamed/deleted and restores as entries of their own. The file
  grid shows the latest under "Changes" (`FileChangesRow`), a tap lists them all
  (`FileChangesSheet`), a board there opens once the sheet is gone. Only while the file
  is open, nothing kept. To try it, change a file from another session with
  `update-file` (any session id) while the app has it open.
- **The Inspect mode is Penpot's view-mode Inspect** (`ui/inspect/*`): a tap picks the
  innermost shape under the finger (each shape takes the pointer itself; groups only
  through their children; a board where none of its children is, clipping them), the
  path above the tabs reaches the parents. Tabs as in Penpot since 2.12 (`inspect-styles`):
  Layers, **Styles** (the default), Computed (the older Info) and Code. The **Styles tab**
  is `styles.cljs` (`InspectStyles`): `type->panel-group` per shape type (a variant
  container or a variant copy gets Variant Properties first), "Token Sets & Themes" where
  the file has active themes or sets, and each value's **applied design token**
  (`appliedTokens`, its name in the accent color, what it resolves to beneath; a tap
  copies the name). A fill's or stroke's color token counts only on the first one and only
  where it resolves to that color; a color row copies the token, else the library color's
  name, else `css-term: value;` with Penpot's quirk ("Font Color" → `font--color`); each
  panel's copy button copies Penpot's shorthand (`border-radius: 8px 8px 8px 8px;`, the
  stroke's `border` plus `border-image` and per-side widths, checked by running Penpot's
  `generate-stroke-shorthand` in the devenv). The Computed tab follows `type->options` (images,
  booleans and imported SVG get only their size, Penpot shows them nothing), the rows
  are `InspectCSS`, a port of `util/code_gen/style_css*.cljs` from `upstream/develop`
  (the local `~/DEV/penpot` checkout is a fork branch with extra motion code): CSS
  property names and some titles stay English, as in Penpot. Distances are measured to
  the board, or, as Penpot measures to the hovered shape (`measurements.cljs`,
  `calculate-distance-lines`), to the shape a **touch and hold** picks (0.35 s): sliding
  on measures to the shapes under the finger, the last one stays until the selection
  changes (`InspectOverlay.distances(from:to:)`, the target's box and size in the
  distance color). One `DragGesture(minimumDistance: 0)` tells tap, hold and slide apart:
  a `LongPressGesture` sequenced before a drag learns where the finger is only once it
  moves. A finger that moves before the hold pans the zoomed board; two fingers zoom
  (`magnify`, simultaneous, on the whole board area: beside a narrow board too) and take
  back a hold they rested into (`endInspectTouch`). The gesture counts in the board area's
  space (`boardArea`), not the board's, which is zoomed and moves under the finger. A hint
  names the measuring gesture the first three times a layer is picked, *over* the
  board (an inset above it moved the board when it went, and put another layer under a
  measuring finger). Selection `--color-accent-tertiary`, distances `$pink-400`
  `#FF6FE0`, 11 px labels.
  Below the panels, as in Penpot's `attributes.cljs`: the **component's annotation**
  (`get-component-annotation`: the copy's or main's `componentFile`/`componentId` → the
  component's `annotation`), read from the outlines the app keeps (`ComponentAnnotations`:
  the file's own, a library's only once it was opened or kept offline; `get-file` of a
  design system is too big to load for it). Outlines keep annotations since
  `FileOutline.currentAssetsVersion` 2; older ones are loaded anew once (`isCurrent`).
  Then the **exports** (`inspect/exports.cljs`): the shape's own (`exports`, set in the
  workspace), "+" adds PNG 1x, each a format, a scale (bitmaps; Penpot's 0.5–6x) and a
  suffix, all in one `export-shapes` job (`PenpotClient.shapeExportBody`). The exporter
  names a single file after its entry's `name` alone, so one export carries its suffix in
  the name ("Nav@2x.png", as Penpot does); several are a ZIP of "name + suffix" files.
  Penpot's layer sidebar (`inspect/left_sidebar.cljs`, rows of `layer_item.cljs`) is the
  panel's first tab, `InspectLayerList`: the board, then children topmost first
  (`shapes` reversed), all expanded until collapsed (the view mode's default), hidden
  shapes dimmed, a component's insides in `--color-accent-secondary`, icons from
  `util/shape_icon.cljs` (`InspectBoard.layerIcon`). A shape picked on the board opens
  its parents and scrolls into view; a second tap on the selected row shows its Info.
  The **Code tab** is Penpot's `code.cljs`: "Copy all code" (English in Penpot too), the
  CSS of the shape and its subtree, and its markup with Penpot's HTML / SVG switch; each
  section folds with Penpot's arrow and scrolls sideways (lines keep their indentation),
  long code is cut for display (`InspectMarkup.preview`), the copy buttons copy all of it.
  The HTML (`InspectMarkup`, a port of `markup_html.cljs` and `html_text.cljs` in code
  mode) matches what Penpot's frontend writes after `js-beautify`, checked by running its
  `generate-formatted-markup-code` in the devenv's view mode (a share link; the
  namespaces are globals in the dev build). The SVG comes from the app's writer in
  `codeMarkup` mode (`PenpotSVG.Page.markup(of:)`): texts as SVG `<text>` from their
  `positionData` like Penpot's export (`svg_text.cljs`), no layout pass, laid out an
  element per line; Penpot's own (`render/object-svg`) differs in ids and attribute order.
  "Copy all code" is Penpot's `page-template`: fonts (`@font-face`, Google's stylesheet
  fetched), the prelude and the CSS, then the markup, every image and font inside as a
  data URI (`embeddingResources`; the media URLs need a session).
  `InspectCSS` follows upstream's gradient CSS of 2026-12-09: a linear gradient keeps its
  angle and stop places, a radial one its ellipse, a gradient stroke is a transparent
  `border` plus `border-image`, or SVG where `border-image` can't draw it (round corners,
  not solid). Penpot's own `gradient-border-image-unfit?` calls the shape as a function,
  which a shape *record* isn't: on develop, Inspect throws for such a stroke.
- **The Styles tab's contrast check is the app's own** (`InspectContrast`; Penpot has
  none): under a text's panel, each text block's color against what lies behind the
  text's centre, WCAG 2's ratio cut (not rounded) to two places, and AA / AAA with their
  least ratios (large text: 24 px, or 18.66 px and bold). What lies behind is read from
  the page data, not a render: the shapes painted before the text whose outline holds
  its centre, their fills from the first opaque one up, over white; an image there can't
  be measured; gradients count with each stop, the worst ratio shown.
- **"Show guides"** in the board detail's ⋮ menu (Penpot's `:display-guides`, which
  shows both): the layout grids of the board and the boards inside it
  (`LayoutGuides`, a port of `common/geom/grid.cljc` and `viewport/frame_grid.cljs`:
  columns and rows filled where they have a gutter, else lines; square grids as lines
  every `size`; cut by the boards around that clip) and the page's ruler guides (the
  page's `guides`, older files' `options.guides`; a board's own within it, the page's
  across the board; `#FF3277` at 70 % or the guide's `color`), one screen pixel wide at
  any zoom. Loads the page data like Inspect.
- **Keyboard, mouse and dragging** (an iPad, or an iPhone with a keyboard).
  `PenpotShortcut` holds Penpot's own shortcuts (viewer, dashboard, the workspace's for
  looking; ⌘+ ⌘- ⌘0 and ⌘. besides) and Settings lists them; a screen says what they do
  with `.penpotShortcuts(isActive:_:)`, not active while a sheet or another screen covers
  it. An invisible view takes the keys as the first responder (`ShortcutCatcherView`, key
  commands, "G" then a second key within a second); while a text field has the keyboard
  (`TextEditing`) it gives them up. Beside an open file the dashboard leaves them to the
  file (`AppState.openFiles`). Commands with modifiers come first: on a German keyboard ⇧0
  types "=". A pointer over the board in Inspect measures like Penpot's hover; a mouse
  wheel or two fingers on a trackpad pan the board detail, with ⌘ or ⌃ they zoom around the
  pointer (`ScrollPan`; the canvas and the player are scroll views). Its recognizer checks
  where the pointer is in `gestureRecognizerShouldBegin`: in `shouldReceive` the location
  is still the last one's. Boards drag into other apps from the grid, the board column and
  the page sidebar (`BoardDrag`: PNG at 2x first, then PDF, drawn from the lift on).
  To try it on a Simulator, a throwaway UI test outside the repo works (`typeKey`,
  `scroll(byDeltaX:deltaY:)`): the first key after a launch gets lost, Esc and `hover()`
  send nothing (a scroll by 1 does show the pointer), a scroll carries no ⌘.
- **Comments written without a connection wait** (`CommentOutbox`, the app's own;
  Penpot's web app loses them): a new thread or a reply that fails for want of a
  connection (or is written offline) is kept in Application Support
  (`CommentOutbox.json`, out of backups) and sent, the oldest first, at launch, when the
  network comes back (`NetworkStatus.becameOnline`), when the app comes to the front and
  every 30 s while some wait (`RootView`); a refusal keeps it with its reason. New
  threads show as gray dashed pins on the board detail (tap: send now or delete), replies
  under their thread, all of a file in "Comments in this file". The user's own Log Out
  and removing an account delete the account's. Debug builds try it with
  `-SimulateOffline YES`.
- **Token themes can be switched in the token view, for looking only** (`TokenThemeChoices`,
  per file while the app runs; Penpot's theme switch writes the file, the app doesn't): a
  picker per theme group, one theme each (`TokenLibrary.themeGroups`, `activating`, which
  turns on the chosen themes' sets plus Penpot's hidden theme), "Only here: the file keeps
  its own themes." with a way back. The Styles tab resolves tokens under the same themes,
  but matches a fill's color token under the file's own (`Context.ownTokens`): under
  another theme it resolves to another color.
- The page canvas is native (`PageCanvasView`): boards at their selrect positions in a
  `UIScrollView`, plus **islands**: root shapes outside any board, grouped by proximity
  (`PenpotSVG.islands`) and drawn like boards (id `island-<lowest shape id>` through
  `LocalBoardRenderer`, never the exporter, which only renders boards). Tiles are layered
  in Penpot's paint order (`Page.layers`); a board lying under one shape and over another
  splits their island, so each island is entirely under or over every board it overlaps.
  Island bounds come from stored geometry, so a stale auto-width text outside any board
  can still be clipped. Every page opens natively. Its title is a `PageSwitcher` (the
  player's too): another page is another canvas (`.id(page.id)`), from the file's page
  summaries. Its bar, like the board detail's, holds three buttons (play, add comment, ⋮)
  so the name keeps its room; the thread list and the live canvas are in the ⋮ menu.
  iOS 26 lets a title that doesn't fit run *under* the bar's buttons (an iPhone 13 mini),
  so `NavigationBarFit` measures it against the glass buttons' widths: where it doesn't
  fit, the icons move into ⋮ too (only cancelling a comment placement stays) and a
  full-screen page's "Done" becomes an X (`DoneButton`; player, live canvas, view mode).
  The page's comment threads show as pins there too (UIKit-hosted `CommentPinView`s in a
  screen-space layer); a new one goes to the topmost board under the tap, or to
  `Board.rootFrameID` outside every board, as in Penpot. Touch and hold moves a pin; the
  drop point picks its board the same way (`update-comment-thread-position` `frame-id`).
  As in Penpot's workspace (`viewport.cljs`), the canvas is the page's `background`
  (`#E8E9EA`, `clr/canvas`, when unset; old files kept it in `options`), whatever the
  app's appearance; the bar's title and the status bar follow how light it is
  (`toolbarColorScheme`). Board names are Penpot's `frame-title`: `#8F9DA3` on any color,
  with a 12 pt icon only for the file's thumbnail board (`boards-thumbnail`) and a main
  component or variant container (`component`), `Board.titleIcon`. Only root boards are
  named, and not a copy of a component (a `componentId` without `mainInstance`) or a
  hidden one (`frame-titles*`, `Board.showsCanvasTitle`).
- SaaS pages load a cookie banner from `penpot.app/scripts/cookie-consent.js`
  (`div.CookieConsent_wrapper`). CSS attribute selectors are **case-sensitive**, so
  both WebViews hide it with `[class*='cookie' i]`. Without the `i` the banner stays up.
- Server-version requirements are mostly **author annotations, not runtime gates**: import
  ≥ 1.15, templates ≥ 1.19, @mentions ≥ 2.7 (a 400 is retried once without mentions),
  Recently Deleted ≥ 2.12 / restore ≥ 2.13, versions ≥ 2.4, a version's preview ≥ 2.16,
  font upload ≥ 2.17, file info (`get-file-stats`) ≥ 2.17, owned-organizations warning
  ≥ 2.18. Only font upload, version history, a version's preview and file info surface an
  explicit "unsupported" state.
- **A version's content is `get-file-snapshot`** (≥ 2.16; `file-id`, `id`): the file as
  `get-file` sends it with the version's pages, their pointers materialized by the server,
  what Penpot's own "Preview version" (`enter-preview`, `data/workspace/versions.cljs`)
  loads. A tap on a version in the versions sheet opens it read-only
  (`VersionPreviewView`, `FileVersion`): its boards drawn on the device
  (`BoardRenders.version`, cached as `<file>@<snapshot>` at revision 0; never the
  exporter, which draws the file as it is), marked where they changed or were deleted
  since (`VersionComparison`: the page now from `get-page`, each board's subtree
  fingerprint as `LiveFile` takes it), the boards added since below them. A board opens
  `VersionCompareView`: the version left of a divider, the board now right of it, both at
  one scale from their top-left corner (`VersionCompareLayout`: a phone's width, a tall
  board scrolls; on a wide screen the whole board in view, centred, unless that made it
  narrower than 200 pt: then it scrolls, 360 pt wide);
  or the board now over the version at the
  slider's opacity ("Overlay"); or "Differences" (`VersionDifferences`, the app's own):
  both drawn into bitmaps, every pixel where a channel differs by more than 40 marked in
  `$pink-400`, the rest the board now faded to a light gray. Penpot's banner, "Previewing version: …" with
  Exit and Restore, sits at the bottom. **A version is as big as the file** (Carbon:
  217 MB): parsed whole it took ten times that (a slimmed 39 MB Carbon peaked at 405 MB on
  iOS, 292 MB of Android heap). So it is downloaded to a file (`transportDownload`, in
  `tmp/versions/`, one at a time), mapped, walked once for each page's byte range
  (`JSONScanner`), and a page is decoded when it is shown (`FileVersion.summary`,
  `fingerprints`, `pageJSON`); the same version then peaks at 110 MB.
- `get-owned-organizations-summary` returns `[]` unless the server has the `admin-console`
  flag (SaaS does, a devenv doesn't), so the delete-account org list only shows on SaaS.
- A resent upload chunk is rejected as `duplicate-chunk-index` on 2.18 but as
  `chunk-already-exists` on `develop`. Accept both: either means the chunk was stored.
- With the `admin-console` flag (mandatory in a future release), *every* request 503s
  while the Admin Console is unreachable (`{"type":"nitrate-unavailable"}`) or not set up
  (`nitrate-not-configured`). There is no `code`, only a `type`. `PenpotError` shows
  Penpot's own wording for both; session restore already treats 503 as transient.
- **2.19 closes some RPC param schemas** (those marked `:closed true`, shown with `!` in
  `/api/main/doc`): an unknown param there is a 400, not ignored. Only send params the
  method's schema lists. `create-file`/`-project`/`-team` reject a client `id`.
- **2.20 (on design.penpot.app by 2026-12-02) requires `file-id`** with `update-file-snapshot`
  and `delete-file-snapshot` (also `lock-`/`unlock-`). Older servers ignore it: their
  schemas for both are open (2.19 closes only some, marked `:closed true`: `create-file`,
  `-project`, `-team`, invitations, media, binfile import, profile props). The app sends it,
  and on a 400 `params-validation` naming it once more without it (`snapshotMutation`). 2.20 also lists every method under `/api/main/methods/<name>`; the
  old `/api/rpc/command/<name>` still answers, and older servers only know that one. New in
  2.20: `get-file-tokens`, binfile jobs (`create-export-binfile-job`,
  `create-import-binfile-job`, `get-job`); fragments carry `data` (was `content`). The
  method reference: `{server}/api/main/doc` (the OpenAPI JSON beside it answers 500).
- `export-binfile` takes `type` (`include-libraries` / `merge-libraries` /
  `detach-libraries` / `link-later`) since 2.19. The old `include-libraries` /
  `embed-assets` booleans are deprecated but still in the schema, and pre-2.19 servers only
  read those, so `exportBinfile` sends both. `FileDownloadSheet` mirrors Penpot's dialog:
  shown only when `has-file-libraries` (a POST) is true, and `link-later` only with the
  `export-link-later` flag (off on SaaS).
- **Multipart fields are text, and 2.18+ schemas don't coerce them.** `import-binfile`'s
  `version` became `[:enum 1 3]` in 2.18, so the app's `version=3` was a 400
  `params-validation` and no file could be imported, while the web app (which sends no
  `version`) worked. 2.18+ detect the format themselves; up to 2.17 the field was an
  int defaulting to 3. So a zip sends no `version`, and a legacy v1 archive sends it and
  retries once without it on that 400 (`PenpotClient+Import.swift`).
- 2.19 locks an account after repeated failed logins: a 429 with `code: account-locked`
  and the remaining seconds in `ttl`. `PenpotError` turns it into minutes.
- **A file one has no access to** answers `get-file` with a 404 `object-not-found`, like a
  deleted one. Penpot's "no permission" page (`request-access*`, `ui/static.cljs`) tells
  them apart with `get-file-info` (no session needed, `deletedAt`) and offers "Request
  access" (`create-team-access-request` with `file-id` and `is-viewer`, mailing the team's
  owner; again within a day is a 400 `request-already-sent`): `RequestAccessView` in the
  file screen, which then hides the file's actions.
- A failed login is a 400 with a `code` Penpot's login form words itself
  (`ui/auth/login.cljs`): `wrong-credentials` and `account-without-password` (an account
  that signs in with Google, GitHub, …) as "Email or password is incorrect.",
  `profile-blocked` and `admin-only-profile` as "The profile is blocked", in Penpot's own
  translations (`PenpotError.loginMessage`). Without that the raw code showed.

## Canvas WebView traps

- User-script CSS goes in as a **JSON string literal** (`styleInjectionScript`). A JS
  template literal broke on a single backtick in a CSS comment and silently dropped *all*
  injected CSS. `BoardExportTests` evaluates the script in JavaScriptCore.
- Penpot's CSS-module class names carry the file path (`main_ui_workspace_top_toolbar__…`,
  `main_ui_viewer_thumbnails__…`) and change between releases. Match on
  `[class*='…__']` and re-check them against the live CSS after a Penpot update.
- iOS kills the web content process when Penpot's editor outgrows its memory budget
  (WebGL dies within a second on a 4 GB iPhone; heavy pages die without it, in Safari too).
  Without `webViewWebContentProcessDidTerminate` WebKit reloads by itself, which loops.
  `PenpotCanvasView` falls back from WebGL to the classic renderer once, then shows a
  memory error. Its first button leads to what the app draws itself behind the canvas
  (`PenpotCanvasView.NativeView`: the board it was opened from, or the page canvas, which
  goes along to the page the live canvas was at), so nobody has to know there are two
  renderers; the retry beside it rebuilds the web view (`webViewID`), as does picking
  another page after a failure. To see it in the Simulator, end the canvas' web content
  process (its PID is in the log's `didStartProvisionalLoadForFrame`).
- **Prototypes play natively** (`Prototype/`), so a design system no longer needs
  Penpot's web app in a web view (below): `get-page` → `PrototypeModel` (what a tap
  runs) → `PrototypeStageView` (one zoomable `BoardViewport` per board, the vector
  renders of `LocalBoardRenderer`, Penpot's transitions). Rules from
  `ui/viewer/shapes.cljs` and `interactions.cljs`:
  - a click or mouse-press runs on the front-most painted shape or its first ancestor that
    has one (the DOM event stops there), so a sibling painted over a hotspot swallows the
    tap; groups paint nothing, a board only with a fill;
  - `after-delay` runs when its board appears, `prev-screen` goes back without animation,
    hover events don't exist on touch;
  - dissolve fades the new board in over the first half and the old one out from a third
    to two thirds; slide in/out and push move by the whole stage; fill zoom is the
    *larger* ratio (`zoom-to-fill`);
  - overlays (`calc-overlay-position`, `data/viewer.cljs`): placed in the base board's
    coordinates against the source shape (manual), `positionRelativeTo` or the board,
    `center` by default (`relativeTo` in exports is a leftover, ignored); stacked, the
    top one tested first; a tap outside closes one with `closeClickOutside`, and one with
    a background (20 % black) swallows it; toggling off and tap-outside play the open
    animation with the direction inverted; slides come from the screen edge; navigating
    clears them; `close-overlay` without a destination closes the overlay the shape is in;
  - "fix when scrolling" (`fixed-scroll?`) counts only for a frame's direct children
    (not inside a group); those shapes are drawn as a separate layer (`fixed-<id>`, the
    board without them is `scroll-<id>`, see `PenpotSVG.Page.layer`) that stays on screen,
    above the board, and takes taps first where it shows. An overlay placed against a
    fixed shape stays with it.
  - every page plays, with or without interactions, from the page grid, the page canvas
    and the board detail; the page switcher lists all pages (`viewer-pagination`):
    previous / next step through `PenpotPage.viewerFrameIDs` (nested frames too) at once,
    remembered for going back, overlays closed; the bottom has "go to the first board"
    (index 0, not the flow start) and the "n / total" counter. Penpot slides them away in
    full screen until the pointer comes near; touch has no pointer, so a switch in the ⋮
    menu (`AppSettings.prototypeNavigation`) shows or hides them everywhere. A swipe
    steps too (always, even with the buttons hidden), with a push in its direction; not
    on a board wider than the screen, which the swipe scrolls instead. Loading never
    shows over the middle of the design: a small pencil sits in the bottom trailing
    corner, in line with the counter.
  - Penpot's "Interactions" menu (`interactions-menu*`), in ⋮: "Don't show interactions",
    "Show interactions" (every hotspot of the board and its open overlays stays marked,
    `interaction` in `viewer/shapes.cljs`: the box grown by 1, `--color-accent-tertiary`
    at 20 % with a 1 px line; fixed shapes' marks move with the fixed layer) and "Show
    interactions on click" (the default: a tap that hits nothing flashes them),
    `AppSettings.prototypeInteractions`.
  - boards hidden in the view mode ("Show in view mode" off, `hide-in-viewer`; Penpot sets
    it on a board put into another board and keeps it when it's taken out) are never shown,
    as in Penpot (`data/viewer.cljs`): playing starts at the board played from or the
    first flow's start only when the view mode shows it, else at its first board; a link
    to a hidden board goes to the first board too (`go-to-frame` falls back to index 0),
    and only closes the overlays when that one is on screen; overlays open hidden boards
    (`all-frames`). Where the view mode shows no board, the page shows "No boards on this
    page" and plays nothing (`PrototypeModel.viewerBoard(for:)`).
  - Penpot's flow menu (`flows-menu*`, the view mode's header): on a page with flows, a
    button in the bottom trailing corner shows ▷, the flow playing (picked, or the one
    whose start the player began at) and ▾; a tap lists the flows, the one playing ticked,
    and a pick plays it from its start. The phone's bar has no room for it, and in the ⋮
    menu, below zoom and full screen, testers didn't find the flows. The counter moves
    from the centre towards "go to the first board" where the name needs the room; the
    name ends in an ellipsis only where even that isn't enough. The loading pencil then
    sits above the menu. With the navigation hidden, the flows are in the ⋮ menu instead
    (`FlowMenuButton`; Android `FlowMenu`).
  - the counter (or "Boards" in ⋮) opens Penpot's thumbnails panel
    (`viewer/thumbnails.cljs`, `PrototypeBoardStrip`): "n boards", a row of previews
    with names, the board on screen marked; a pick goes there like the pagination and
    keeps the panel open. It sits *below* the stage in a `VStack`, never over it (the
    stage shrinks and refits).
  - Penpot's comments mode (`viewer/comments.cljs`), the bar's comments button: the
    board's threads show as pins (`PinMath.thread`, the page canvas' `CommentPinTile`s
    in a screen-space `PinLayerView` of the stage), a tap on the board places a new
    comment on that board (its `frame-id`, even a nested viewer frame) instead of
    running the prototype, delays wait, and touch and hold moves a pin. Pins only show
    in comments mode, as in Penpot, so a presentation stays clean.

  - **an external display** (cable, AirPlay screen mirroring) gets the prototype alone,
    full size: iOS hands the app a `windowExternalDisplayNonInteractive` scene
    (`ExternalDisplay`, `AppDelegate`), whose window holds a second `PrototypeStageView`
    as the phone stage's `mirror`. It follows the phone's `MirrorEvent`s (each board with
    its transition, overlays opening and closing, the scroll as a fraction of the range,
    the zoom) and takes the PDF documents the phone already has, so it never renders and
    keeps no model, no delays, no buttons, no pins. Joining mid-presentation, it gets the
    current board and overlays at once (`syncMirror`). A new board drops whatever was
    still queued. The window only shows while a player is open (and the ⋮ menu's switch,
    `AppSettings.prototypeOnExternalDisplay`, is on); otherwise the display stays black:
    once the app holds the display's scene, iOS doesn't mirror the phone there. The
    Simulator adds a display under I/O → External Displays; `xcrun simctl io <device>
    screenshot --display=external` shows it, and `log show --predicate 'subsystem ==
    "io.github.girafic.viewerforpenpot"'` its scene coming and going.
  - **the laser pointer** (Keynote's gesture, Penpot has none): a touch and hold on the
    stage (0.35 s; not in comments mode, not on the buttons) shows a red dot under the
    finger and sends its *board* point to the mirror (`followPointer`), so it lands on the
    same spot however the two screens are zoomed or scrolled. While it points, the
    board's pan and tap recognizers and the swipes are switched off, so the finger
    neither scrolls nor taps; they come back when it lets go. A hint names the gesture
    when a display joins.
  - **the presenter view** (Keynote's presenter display, Penpot has none,
    `PresenterPanel`): while the prototype shows on an external display, the phone keeps
    its stage to drive it and adds the time of day, the time since the panel came (reset
    by its button; the player keeps the start, so moving the panel doesn't reset it), the
    next board of the viewer's list (a tap goes there) and the board's comments as notes.
    Beside the stage on a wide screen, under it on a phone; not in full screen or comments
    mode. A check in ⋮ (`AppSettings.prototypePresenterView`, on by default). Debug builds
    take `-SimulatePresenter YES` to show it without a display (the Simulator adds one
    only from its menu).
  - **"Play automatically"** (the app's own): every 5 s to 1 min the next board of the
    viewer's list, after the last the first again, with half a second's dissolve
    (`PrototypeStageView.advance`, not remembered for going back), counted from when a
    board is drawn; it waits in comments mode and under sheets. A slideshow or a
    presentation keeps the device awake (`isIdleTimerDisabled`).

  Penpot's view mode stays in the menu. Traps:
  - a `CATiledLayer` draws its tiles only once on screen, so a board moving in showed
    gaps, hence a bitmap under the tiles (`PrototypeLayerView.prepare`);
  - setting a transformed view's `frame` in `layoutSubviews` cancelled the transition's
    offset, so the stage sets `center` and `bounds.size`;
  - an opaque `WKWebView` paints white under the page *into the PDF*: the fixed layer
    covered the whole board, and on a dark page color islands and boards without a fill
    showed as white boxes, until `LocalBoardRenderer` made its web views clear;
  - a SwiftUI overlay over this `UIViewRepresentable` never got its taps (they went to
    the board), so the navigation buttons are `UIButton`s in the stage. Full screen has
    no close button over the design: a 2 s touch and hold with **two fingers** ends it
    (`exitHold`, simultaneous with the boards' gestures), and a hint says so for 3 s when
    it starts. VoiceOver takes those touches, so there its escape gesture (two-finger
    scrub, `accessibilityPerformEscape`) ends it. Full screen runs edge to edge (a
    design with its own status bar looks like the app), or, the menu's second entry,
    within the safe area, so nothing hides behind the Dynamic Island or the home
    indicator, and the status bar stays in the strip that frees (`fullScreenSafeArea`,
    `stageIgnoredEdges`).
- **The prototype view mode loads the whole file**: `get-view-only-bundle` sends every
  page (and every linked library in full), and `load-bundle` resolves every page pointer
  up front. Measured on a devenv: Carbon is a 280 MB bundle and 1.8 GB of JS heap in the
  view mode, iOS 27 59 MB and ~200 MB, while a median Carbon page is under 2 MB. So
  `PenpotViewModeView` always sends `wasm=false` (newer servers play prototypes with the
  WebGL renderer, `available-viewer-wasm`), handles the process end with "too large to
  present" instead of WebKit's reload loop, and its retry rebuilds the web view.

## Localization

All 34 languages of Penpot's `supported-locales` are in `Sources/Localizable.xcstrings`.
`PenpotLanguage.all` maps Penpot codes to catalog codes; the catalog code must equal the
`.lproj` name (`ja`, `nb`, `zh-Hans`), not a region code. Arabic, Hebrew and Persian
switch to right-to-left through `AppSettings.layoutDirection`. Info.plist texts (purpose
strings) are translated separately in `Sources/InfoPlist.xcstrings`, the phrases Siri
knows the App Shortcuts by in `Sources/AppShortcuts.xcstrings` (each with
`${applicationName}`); the intents' titles, parameters and summaries (`Open ${file}`)
are in the app's catalog.

- **Terminology follows Penpot's own `.po` files** (`penpot/penpot@develop`
  `frontend/translations/`). Where Penpot has the same English text, use its translation.
  German uses formal "Sie", as Penpot does. Strings Penpot doesn't have are AI
  translations with no native review.
- **Never open that file for writing with a truncating write.** A stub script once emptied
  it. Read, mutate, validate, then write.
- Plural strings need hand-added `%lld` keys with `variations.plural` holding each
  language's CLDR categories (e.g. Arabic needs all six). Extraction writes dead `%@`
  twins that the runtime never looks up.


## Build & run

XcodeGen project — the `.xcodeproj` and `Support/Info.plist` are generated artifacts.
After pulling or editing `project.yml`, or after **adding a file**: `xcodegen generate`.
The Simulator needs no signing. For device builds, `DEVELOPMENT_TEAM` comes from the
git-ignored `Support/Signing.local.xcconfig` (included by `Support/Signing.xcconfig`).
The repo is public, so never commit a team ID to `project.yml`.
The share extension has its own App ID: Xcode's automatic signing creates it and its
profile on the first archive *in Xcode* (a command-line archive can't use the account).

App Store setup:
- **iPhone and iPad since 1.5** (`TARGETED_DEVICE_FAMILY: "1,2"`, the app and the share
  extension; the user's decision of 2026-12-22). An update can never drop a device family
  again, and every release needs iPad screenshots too (`AppStore/screenshots/<locale>/iPad-13-inch/`).
- `ITSAppUsesNonExemptEncryption: false`: the app only uses HTTPS through Apple's APIs.
- `NSAllowsArbitraryLoads` stays for self-hosted http servers. Explain it in the review
  notes.
- `Sources/PrivacyInfo.xcprivacy` declares no tracking, no collected data and one
  required-reason API: `UserDefaults` (CA92.1). Add the reason there when code starts
  using file timestamps, disk space, system uptime or active keyboards, or the upload is
  rejected.
- **No link to Penpot's subscription, billing or pricing pages.** App Review counts a path
  to purchases outside In-App Purchase as steering (3.1.1); the Settings "Subscription"
  row was removed for that.
- `NSPhotoLibraryAddUsageDescription` must stay: a PNG/JPEG board export goes to the share
  sheet, whose "Save Image" writes to Photos, and without the key iOS kills the app. Its
  translations live in `Sources/InfoPlist.xcstrings` (all 34 languages, Penpot's board
  term from `Localizable.xcstrings`). Every new Info.plist purpose string goes there too.
- **Store listing** lives in `AppStore/`: one text file per field, for `en-US` and
  `de-DE`, in fastlane `deliver`'s layout. `review-notes.txt` holds the review notes, and
  `AppStore/README.md` the field limits and the App Store Connect answers (privacy label
  "Data Not Collected", age rating, content rights). Demo-account credentials never go
  in the repo.
- **Privacy policy and support pages** are the GitHub Pages site in `docs/` (Jekyll,
  `main` branch, `/docs` folder), in English and German. Settings → About links to the
  policy, because guideline 5.1.1 wants it inside the app. Update `docs/privacy.md` and
  `docs/de/datenschutz.md` whenever the app starts storing or sending something new.

Tests: `xcodebuild test -project PenpotiOS.xcodeproj -scheme PenpotiOS -destination
'platform=iOS Simulator,name=iPhone 17 Pro'` — 374 tests across 34 files, all unit-level
(decoding, geometry, multipart layout, transit parsing, flag parsing, error mapping, the
WebView scripts in JavaScriptCore, the preview renderer's queue, the outline cache and
its 304 path via a URLProtocol stub, the SVG generator, the inspect CSS port and picking,
the websocket messages (one captured from a devenv), a file's library and its tokens,
Penpot's link formats, a share link's bundle, the exporter's job bodies and joined
PDFs, the file's search index, files kept offline, a version against the file now,
Inspect's distances between two shapes, its exports, its Styles tab (shorthands against
Penpot's own) and its HTML (against Penpot's own output) and SVG, tokens under another
theme, Handoff's links, the files and boards for iOS search, the contrast check, layout
grids and guides, a version's differences, comments waiting for a connection, keyboard
shortcuts, a dragged board's picture and PDF, favorites, the change log's entries, and a
WebKit SVG→PDF probe). No UI
tests. A test run
relaunches the app on that Simulator.
