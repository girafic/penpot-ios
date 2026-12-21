---
title: Privacy Policy
permalink: /privacy/
---

# Privacy Policy

**Viewer for Penpot** for iPhone and Android. Last updated: 18 December 2026.
[Deutsche Fassung]({{ '/de/datenschutz/' | relative_url }})

## Summary

The developer of Viewer for Penpot does not collect, store or share any of your personal
data. The app contains no analytics, no advertising, no tracking and no crash reporting.
It connects only to the Penpot servers you sign in to, and, for designs set in Google
Fonts, to Google's font servers (see [Fonts in designs](#fonts-in-designs)).

## Who makes this app

Viewer for Penpot is an independent app by an individual developer, who is named as the
seller on the App Store and as the developer on Google Play. It is not made by or
affiliated with Kaleidos, the company that develops Penpot and runs `design.penpot.app`.
The source code is public, at
[github.com/girafic/penpot-ios](https://github.com/girafic/penpot-ios) for iPhone and
[github.com/girafic/penpot-android](https://github.com/girafic/penpot-android) for Android,
so you can check everything this policy says.

## The Penpot server you sign in to

The app is a client for Penpot. When you sign in, it connects directly to the server you
choose on the login screen: either `design.penpot.app`, which Kaleidos runs, or a
self-hosted Penpot server.

That server receives and stores everything you do in the app, such as:
- your sign-in;
- your profile;
- your teams, projects and files;
- your comments, invitations and share links;
- fonts, pictures and files you upload.

Like any server you connect to, it also sees technical data such as your IP address. All
of this is governed by the privacy policy of whoever runs the server. For
`design.penpot.app`, that is [Penpot's privacy policy](https://penpot.app/privacy-policy).
The developer of this app has no access to any of it.

Two screens show Penpot's own web app inside the app: "Open live canvas" and, from the
prototype player's menu, "Open in Penpot's view mode". These pages come from the same server and work as they would in a browser. They
may store cookies and website data on your device and load resources that the server's
operator has chosen.

## Fonts in designs

The app draws designs on your device the way Penpot does, in the fonts they use. Fonts
from Google Fonts, which Penpot offers in its editor, are loaded the way Penpot's own web
app loads them: the list of font files comes from your Penpot server, the files themselves
from Google's font servers (`fonts.gstatic.com`). Like any server, those see your IP
address; the app sends them nothing else. Google's privacy policy applies to them. Fonts
your team uploaded come from your Penpot server.

## Data stored on your device

- **Sessions:** Penpot's session token for each account you sign in to, kept in the iOS
  Keychain, or on Android encrypted with a key that never leaves the Android Keystore.
- **Accounts:** the server address and email address of each account you add, so you can
  switch between them without signing in again, and those of your last sign-in, so the
  login form is filled in for you next time.
- **Profiles:** the name and the ID of the profile picture of each account, so your
  accounts show before the server answers.
- **Settings:** your app preferences (appearance and language) and your last eight
  searches for each team.
- **Caches:** rendered boards, thumbnails, avatars, and the outline of files you opened
  (their pages, boards and names), with their texts and layer names for searching in
  them. The caches make files open and search faster and live in the app's cache folder.
- **Files available offline:** the files you make available offline, as the app needs
  them without a connection: their outline and pages, with every shape, text and layer
  name, and their rendered boards. They are kept for the account that saved them, in the
  app's own storage, which the system does not empty, and are left out of device backups.
- **Favorites:** the files and boards you add to your favorites, with their names, kept
  for the account on your device only and left out of device backups.
- **iOS search and Shortcuts (iPhone):** the names of your teams' recently changed files
  and of the files you opened, with their project and team, and the names of the boards
  in the files you opened, with a small preview, so that iOS search (Spotlight) finds them
  and Shortcuts can offer the files. They stay on your device, in the system's search
  index and the app's own storage. You can turn search off for the app in its Siri and
  Search settings in iOS Settings.
- **Comments written without a connection:** a comment or reply you write while the
  app can't reach your server waits on your device, in the app's own storage and out of
  device backups, until it is sent, which happens as soon as the server can be reached.
  You can delete it before then.
- **Handoff (iPhone):** while a file, a page, a board or a prototype is on screen, its
  Penpot link is offered to your other Apple devices signed in to the same Apple Account,
  so your Mac can open it in its browser. Apple's Handoff carries it; you can turn Handoff
  off in the iOS Settings, under General.
- **Launcher shortcuts (Android):** the names of the last files you opened, so that
  touching and holding the app's icon offers them. They stay on your device, in the
  system's list of the app's shortcuts. Logging out or removing the account removes them.

None of this leaves your device, except what the app sends to your Penpot server to do
what you ask. On Android, none of the app's data goes into backups or moves to a new
device either.

When you log out of an account (Settings → **Log Out**, or **Log Out** on one of your
other accounts there) or delete your account, the app forgets that account and deletes
all of this except the server address, the email address and your app preferences,
which fill in the login form next time:
- the account's session token;
- its cached profile;
- your recent searches;
- all caches;
- the files it made available offline;
- its favorites;
- its files and boards in iOS search and Shortcuts;
- its comments still waiting to be sent;
- the cookies and website data of the screens that show Penpot's web app.

Your other accounts stay signed in. If the server ends your session, you are logged out too. The caches then stay, so they
are ready when you sign in again.

You can also delete data yourself:
- Settings → About → **Clear image cache** removes rendered boards, thumbnails and avatars
  at any time;
- touch and hold a file and choose **Remove Offline Copy** (on iPhone you can also swipe
  it away under Dashboard → **Offline**) to delete a file made available offline;
- iOS and Android remove cache files when storage runs low;
- deleting the app removes all data it stored on your device.

## Photos and files

- **Saving to Photos:** on iPhone, the app only adds to your photo library when you export
  a board as an image and choose "Save Image" in the share sheet. It never reads your
  library. On Android, exported boards go to the share sheet too; the app itself never
  reads or writes your gallery.
- **Choosing a picture:** when you pick a new profile or team picture, iOS or Android's
  photo picker gives the app only the photo you picked. The app uploads it to your Penpot
  server.
- **Clipboard:** "Open Link" reads the clipboard only when you tap Paste there.
- **Fonts and Penpot files:** fonts and `.penpot` files you choose to import are uploaded
  to your Penpot server.

## Deleting your account

Settings → Profile → **Delete Account** asks your Penpot server to delete your Penpot
account. What happens to your data then follows that server's rules.

## Changes

If this policy changes, the new version is published on this page, with a new date at
the top.

## Contact

For questions about this app, open an issue at
[github.com/girafic/penpot-ios/issues](https://github.com/girafic/penpot-ios/issues)
(iPhone) or
[github.com/girafic/penpot-android/issues](https://github.com/girafic/penpot-android/issues)
(Android).

For questions about your Penpot account or the data stored on a Penpot server, contact
whoever runs that server. For `design.penpot.app`, that is Penpot's support at
[help.penpot.app](https://help.penpot.app).
