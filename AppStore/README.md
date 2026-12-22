# App Store Connect

The listing text for **Viewer for Penpot**, one file per field and language. The layout is
the same as fastlane `deliver` uses (`deliver --metadata_path AppStore/metadata`), but
copying and pasting each file works just as well.

| File | Field | Limit |
| --- | --- | --- |
| `name.txt` | Name | 30 |
| `subtitle.txt` | Subtitle | 30 |
| `promotional_text.txt` | Promotional Text (can change without a review) | 170 |
| `description.txt` | Description | 4000 |
| `keywords.txt` | Keywords (comma-separated, no spaces needed) | 100 bytes |
| `release_notes.txt` | What’s New in This Version (one per release) | 4000 |
| `support_url.txt`, `privacy_url.txt`, `marketing_url.txt` | URLs | — |

Languages: `en-US` (primary) and `de-DE`.

Rules for these texts:
- **Keywords** don't repeat words that are already in the name or subtitle; Apple indexes
  those anyway. They never name other apps or services (guideline 2.3.7).
- **No pricing words** ("free", "no in-app purchases") in the metadata, and **no link to
  Penpot's pricing, subscription or billing pages** (guideline 3.1.1).
- The description always ends with the **unofficial disclaimer** (guidelines 5.2.1 / 4.1).
- The app is a **viewer**: the texts never promise drawing or editing.

The support and privacy URLs are the GitHub Pages site in `docs/`. It has to be live
before you submit: Settings → Pages → Deploy from a branch → `main`, folder `/docs`.
The app links to the privacy policy too (Settings → About), as guideline 5.1.1 requires.

## Review information

- **Notes:** `review-notes.txt` (English, under the 4000-character limit).
- **Sign-in required:** yes. Use a demo account on `design.penpot.app` that has one team,
  one project and one file with a few boards, some comments and a prototype flow. Type
  its email and password into App Store Connect only. **Never put them in this repo.**
- **Contact:** your own name, phone number and email, again only in App Store Connect.

## Answers for App Store Connect

- **Category:** Graphics & Design (primary), Productivity (secondary).
- **Price:** free. **Availability:** all countries except China mainland, where an app
  needs an ICP filing.
- **EU Digital Services Act:**
  - Declare your trader status. Whether you are a trader is your own legal call.
  - Without that declaration the app is missing from every EU storefront, even once
    approved (1.0 was, until the status was set). Check a storefront with
    `https://itunes.apple.com/lookup?id=6838299207&country=de`.
  - A trader's name, address, phone number and email are shown on the EU store page.
- **App Privacy:**
  - **Data Not Collected.**
  - The developer receives no data.
  - The app talks only to the Penpot server the user chooses, and that server's
    operator is responsible for the data stored there (see `docs/privacy.md`).
  - This matches `Sources/PrivacyInfo.xcprivacy`, which declares no tracking and no
    collected data.
- **Age rating:**
  - Answer "None" for every content type.
  - **Unrestricted Web Access:** No. The web views only show the user's Penpot server,
    and there is no address bar.
  - **User-Generated Content:** Yes. Team members write comments that other members of
    the same private team can read.
  - **Messaging and Chat:** No.
  - **Advertising:** No.
- **Content rights:**
  - The app shows third-party content: the user's own designs, fetched through Penpot's
    public API.
  - Answer that you have the necessary rights.
  - Licenses:
    - Penpot's icons are Feather icons (MIT), and Penpot's code is MPL-2.0 (see
      `Scripts/penpot-icons-extra/NOTICE.md`);
    - Work Sans is under the SIL Open Font License (`Sources/Resources/Fonts/OFL.txt`).
- **Export compliance:** answered by `ITSAppUsesNonExemptEncryption: false` in the build.
- **Copyright:** `2026` and your name.
- **Version:** 1.4.0 (build 16; 15 was only in TestFlight), iPhone only: an earlier version's preview and its boards compared with the file now, the prototype player's flow menu and Interactions menu, boards hidden in the view mode stay hidden, requesting access to a file, a password field's eye, login errors in Penpot's words, the live canvas' memory error leading back to the board or page, very tall boards drawn whole, long page names. 1.3.1 (build 14) was archived but never submitted. 1.3.0 shipped as build 13 (files available offline; version history on Penpot 2.20; a large library's asset counts; build 12 was archived but never submitted). 1.2.0 shipped as build 10 (Inspect, search, live changes, a file's assets, several accounts, Penpot links, presenting on a big screen), 1.1.0 as build 5 (the native prototype player), 1.0.0 as build 2 (build 1 could not import .penpot files on Penpot 2.18+).

## Screenshots

App Store Connect wants two iPhone sizes, 3–10 screenshots each per language:
- **iPhone with Dynamic Island (large display), 1320 × 2868**: `screenshots/en-US/` and
  `screenshots/de-DE/` (fastlane `deliver` layout). The slot is under "All Sizes".
- **iPhone with Dynamic Island (medium display), 1206 × 2622**: required.
  `screenshots/<locale>/6.3-inch/` holds the same images scaled down.
- **iPhone Duo** (outer 1398 × 2034, inner 2007 × 2853): only required from April 2027
  for builds with the iOS 27.1 SDK or later.
- **iPad 13-inch, 2752 × 2064** (landscape): required since 1.5, the first version for iPad.
  `screenshots/<locale>/iPad-13-inch/`,
  taken 2026-12-22 on the iPad Pro 13-inch (M5) Simulator (build 18) with the demo account
  and the same file: the canvas with the page sidebar and the comments list, a board between
  its boards and comments sidebars, Inspect with the layers and a layer's distances, the
  contrast check in dark mode, the player with its boards panel, the presenter view
  (`-SimulatePresenter YES`; its clock shows the real time, so the status bar's override
  takes the same), the dashboard sidebar with the favorites (boards the app has drawn a
  preview of; others show a glyph), the assets, a version beside the board now, the file's
  boards beside the dashboard sidebar. Links open most of them at once (`xcrun simctl openurl
  <device> "viewerforpenpot://open?url=<encoded Penpot link>"`). Turn off windowed apps first
  (Settings → Multitasking & Gestures → Full Screen Apps), or iPadOS 26 draws the window's
  resize handle in the corner. The iPad status bar shows the date in the simulator's own
  language: switch it (`xcrun simctl spawn <device> defaults write -g AppleLanguages -array
  en-US`, `AppleLocale en_US`, reboot the simulator) for each locale.

They were taken for 1.2 (2026-11-30) on the
iPhone 17 Pro Max Simulator with the demo account and the file "Café Linde – iPhone
prototype", status bar overridden to 9:41 (`xcrun simctl status_bar … override`), alpha
channel removed (App Store Connect rejects transparency). File names give the order:
1. `01-canvas`: the page with its boards on the native canvas, comment pins on one.
2. `02-board-comments`: a board in detail with comment pins.
3. `03-inspect`: Inspect with the saucer selected, its distances and its Info.
4. `04-layers`: Inspect's layer list, `latte` selected, `status-bar` and `nav` collapsed.
5. `05-prototype`: the native player with the boards panel, navigation buttons switched
   off in ⋮ (the counter would sit on the design's tab bar).
6. `06-search`: the file's search for "latte".
7. `07-assets`: the file's components.
8. `08-comments-list`: the file's comment threads.
9. `09-boards`: the file's boards; `10-boards-dark`: the same in dark mode.

Never capture Settings, the profile or the @mention picker: they show the demo account's
email address. To retake one language, set the app's language in its container's
preferences (a plain `defaults write io.github.girafic.viewerforpenpot` misses them):
`xcrun simctl spawn <device> defaults write "$(xcrun simctl get_app_container <device>
io.github.girafic.viewerforpenpot data)/Library/Preferences/io.github.girafic.viewerforpenpot"
AppleLanguages -array en` (and `AppleLocale en_US`), relaunch, and delete both keys
afterwards.
