---
title: Datenschutzerklärung
permalink: /de/datenschutz/
---

# Datenschutzerklärung

**Viewer for Penpot** für iPhone und Android. Stand: 18. Dezember 2026.
[English version]({{ '/privacy/' | relative_url }})

## Kurzfassung

Der Entwickler von Viewer for Penpot erhebt, speichert und teilt keine personenbezogenen
Daten von Ihnen. Die App enthält keine Analyse, keine Werbung, kein Tracking und keine
Absturzberichte. Sie verbindet sich nur mit den Penpot-Servern, bei denen Sie sich anmelden, und bei Designs
in Google Fonts mit den Schriftservern von Google (siehe
[Schriften in Designs](#schriften-in-designs)).

## Wer die App anbietet

Viewer for Penpot ist eine unabhängige App eines einzelnen Entwicklers. Er ist im App Store
als Anbieter und bei Google Play als Entwickler genannt. Die App stammt nicht von Kaleidos,
der Firma, die Penpot entwickelt und `design.penpot.app` betreibt, und ist nicht mit ihr
verbunden. Der Quellcode ist öffentlich, unter
[github.com/girafic/penpot-ios](https://github.com/girafic/penpot-ios) für das iPhone und
[github.com/girafic/penpot-android](https://github.com/girafic/penpot-android) für Android.
Dort können Sie alles nachprüfen, was in dieser Erklärung steht.

## Der Penpot-Server, bei dem Sie sich anmelden

Die App ist ein Client für Penpot. Wenn Sie sich anmelden, verbindet sie sich direkt mit dem
Server, den Sie auf dem Anmeldebildschirm wählen. Das ist entweder `design.penpot.app`, den
Kaleidos betreibt, oder ein selbst gehosteter Penpot-Server.

Dieser Server empfängt und speichert alles, was Sie in der App tun, zum Beispiel:
- Ihre Anmeldung;
- Ihr Profil;
- Ihre Teams, Projekte und Dateien;
- Ihre Kommentare, Einladungen und Freigabe-Links;
- Schriftarten, Bilder und Dateien, die Sie hochladen.

Wie jeder Server, mit dem Sie sich verbinden, sieht er dabei auch technische Daten wie Ihre
IP-Adresse. Für all das gilt die Datenschutzerklärung des Serverbetreibers. Bei
`design.penpot.app` ist das
[die Datenschutzerklärung von Penpot](https://penpot.app/privacy-policy). Der Entwickler
dieser App hat auf keine dieser Daten Zugriff.

Zwei Ansichten zeigen Penpots eigene Web-App innerhalb der App: „Live-Canvas öffnen“ und,
im Menü des Prototyp-Players, „Im Ansichtsmodus von Penpot öffnen“. Diese Seiten kommen vom selben Server und verhalten sich wie in
einem Browser. Sie können Cookies und Website-Daten auf Ihrem Gerät speichern und Inhalte
laden, die der Serverbetreiber ausgewählt hat.

## Schriften in Designs

Die App zeichnet Designs auf Ihrem Gerät so, wie Penpot es tut, in den Schriften, die sie
verwenden. Schriften aus Google Fonts, die Penpot in seinem Editor anbietet, lädt sie so wie
Penpots eigene Web-App: Die Liste der Schriftdateien kommt von Ihrem Penpot-Server, die
Dateien selbst von den Schriftservern von Google (`fonts.gstatic.com`). Wie jeder Server
sehen diese Ihre IP-Adresse; sonst sendet ihnen die App nichts. Für sie gilt die
Datenschutzerklärung von Google. Schriften, die Ihr Team hochgeladen hat, kommen von Ihrem
Penpot-Server.

## Auf Ihrem Gerät gespeicherte Daten

- **Sitzungen:** Penpots Sitzungstoken für jedes Konto, bei dem Sie angemeldet sind, im
  iOS-Schlüsselbund, unter Android verschlüsselt mit einem Schlüssel, der den
  Android-Keystore nie verlässt.
- **Konten:** die Serveradresse und die E-Mail-Adresse jedes Kontos, das Sie hinzufügen,
  damit Sie ohne neue Anmeldung zwischen ihnen wechseln können, und die Ihrer letzten
  Anmeldung, damit das Anmeldeformular beim nächsten Mal ausgefüllt ist.
- **Profile:** der Name und die Kennung des Profilbilds jedes Kontos, damit Ihre Konten
  angezeigt werden, bevor der Server antwortet.
- **Einstellungen:** Ihre App-Einstellungen (Erscheinungsbild und Sprache) und Ihre
  letzten acht Suchen je Team.
- **Zwischenspeicher:** gerenderte Zeichenflächen, Vorschaubilder, Profilbilder und die
  Gliederung geöffneter Dateien (ihre Seiten, Zeichenflächen und Namen), dazu ihre Texte
  und Ebenennamen für die Suche darin. Der Zwischenspeicher lässt Dateien schneller
  öffnen und durchsuchen und liegt im Cache-Ordner der App.
- **Offline verfügbare Dateien:** die Dateien, die Sie offline verfügbar machen, so wie
  die App sie ohne Verbindung braucht: ihre Gliederung und Seiten mit allen Formen, Texten
  und Ebenennamen sowie ihre gerenderten Zeichenflächen. Sie gehören zu dem Konto, das sie
  gespeichert hat, liegen im eigenen Speicher der App, den das System nicht leert, und sind
  von Geräte-Backups ausgenommen.
- **Favoriten:** die Dateien und Zeichenflächen, die Sie zu Ihren Favoriten hinzufügen, mit
  ihren Namen, nur auf Ihrem Gerät für das jeweilige Konto gespeichert und von
  Geräte-Backups ausgenommen.
- **iOS-Suche und Kurzbefehle (iPhone):** die Namen der zuletzt geänderten Dateien Ihrer
  Teams und der Dateien, die Sie geöffnet haben, mit Projekt und Team, sowie die Namen der
  Boards in den Dateien, die Sie geöffnet haben, mit einer kleinen Vorschau, damit die
  iOS-Suche (Spotlight) sie findet und Kurzbefehle die Dateien anbieten können. Sie bleiben
  auf Ihrem Gerät, im Suchindex des Systems und im eigenen Speicher der App. Die Suche
  schalten Sie für die App in deren Einstellungen für Siri und Suche in den
  iOS-Einstellungen aus.
- **Ohne Verbindung geschriebene Kommentare:** Ein Kommentar oder eine Antwort, die Sie
  schreiben, während die App Ihren Server nicht erreicht, wartet auf Ihrem Gerät, im
  eigenen Speicher der App und außerhalb von Geräte-Backups, bis sie gesendet ist. Das
  geschieht, sobald der Server erreichbar ist. Bis dahin können Sie sie löschen.
- **Handoff (iPhone):** Solange eine Datei, eine Seite, ein Board oder ein Prototyp
  angezeigt wird, steht ihr Penpot-Link Ihren anderen Apple-Geräten mit demselben
  Apple Account bereit, damit Ihr Mac ihn im Browser öffnen kann. Apples Handoff
  überträgt ihn; Sie können Handoff in den iOS-Einstellungen unter „Allgemein“
  ausschalten.
- **Verknüpfungen am App-Symbol (Android):** die Namen der zuletzt geöffneten Dateien,
  damit langes Drücken auf das Symbol der App sie anbietet. Sie bleiben auf Ihrem Gerät, in
  der Liste der Verknüpfungen der App beim System. Abmelden oder das Konto entfernen
  löscht sie.

Nichts davon verlässt Ihr Gerät, außer dem, was die App an Ihren Penpot-Server sendet, um
auszuführen, was Sie verlangen. Unter Android gelangen die Daten der App auch nicht in
Backups und nicht auf ein neues Gerät.

Wenn Sie sich von einem Konto abmelden (Einstellungen → **Abmelden**, oder dort **Abmelden**
bei einem Ihrer anderen Konten) oder Ihr Konto löschen, vergisst die App dieses Konto und
löscht all das außer der Serveradresse, der E-Mail-Adresse und Ihren App-Einstellungen, die
beim nächsten Mal das Anmeldeformular ausfüllen:
- das Sitzungstoken des Kontos;
- sein zwischengespeichertes Profil;
- Ihre letzten Suchen;
- den gesamten Zwischenspeicher;
- die Dateien, die es offline verfügbar gemacht hat;
- seine Favoriten;
- seine Dateien und Boards in der iOS-Suche und in Kurzbefehlen;
- seine Kommentare, die noch auf das Senden warten;
- die Cookies und Website-Daten der Ansichten, die Penpots Web-App zeigen.

Ihre anderen Konten bleiben angemeldet. Beendet der Server Ihre Sitzung, werden Sie ebenfalls abgemeldet. Der Zwischenspeicher
bleibt dann erhalten, damit er bei der nächsten Anmeldung bereitsteht.

Sie können Daten auch selbst löschen:
- Einstellungen → Über → **Bild-Cache leeren** entfernt jederzeit gerenderte
  Zeichenflächen, Vorschaubilder und Profilbilder;
- eine offline verfügbare Datei löschen Sie, indem Sie sie gedrückt halten und
  **Offline-Kopie entfernen** wählen (auf dem iPhone auch, indem Sie sie unter Dashboard →
  **Offline** wegwischen);
- iOS und Android entfernen Cache-Dateien, wenn der Speicher knapp wird;
- wenn Sie die App löschen, werden alle Daten entfernt, die sie auf Ihrem Gerät gespeichert
  hat.

## Fotos und Dateien

- **In Fotos sichern:** Auf dem iPhone schreibt die App nur dann in Ihre Fotomediathek,
  wenn Sie eine Zeichenfläche als Bild exportieren und im Teilen-Menü „Bild sichern“
  wählen. Sie liest Ihre Mediathek nie. Unter Android gehen exportierte Zeichenflächen
  ebenfalls ins Teilen-Menü; die App selbst liest und schreibt Ihre Galerie nie.
- **Bild auswählen:** Wenn Sie ein neues Profil- oder Teambild auswählen, gibt iOS bzw. die
  Fotoauswahl von Android der App nur das gewählte Foto. Die App lädt es auf Ihren
  Penpot-Server hoch.
- **Zwischenablage:** „Link öffnen“ liest die Zwischenablage nur, wenn Sie dort auf
  Einfügen tippen.
- **Schriftarten und Penpot-Dateien:** Schriftarten und `.penpot`-Dateien, die Sie importieren,
  werden auf Ihren Penpot-Server hochgeladen.

## Konto löschen

Einstellungen → Profil → **Konto löschen** bittet Ihren Penpot-Server, Ihr Penpot-Konto zu
löschen. Was danach mit Ihren Daten geschieht, regelt dieser Server.

## Änderungen

Wenn sich diese Erklärung ändert, steht die neue Fassung auf dieser Seite, mit neuem Datum
oben.

## Kontakt

Fragen zur App stellen Sie bitte als Issue unter
[github.com/girafic/penpot-ios/issues](https://github.com/girafic/penpot-ios/issues)
(iPhone) oder
[github.com/girafic/penpot-android/issues](https://github.com/girafic/penpot-android/issues)
(Android).

Fragen zu Ihrem Penpot-Konto oder zu Daten auf einem Penpot-Server richten Sie an den
Betreiber dieses Servers. Bei `design.penpot.app` ist das der Penpot-Support unter
[help.penpot.app](https://help.penpot.app).
