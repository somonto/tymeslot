# Somonto-Fassung von Tymeslot

Geänderte Fassung von [Tymeslot](https://github.com/Tymeslot/tymeslot) (AGPL-3.0, siehe `LICENSE`), betrieben von der
Somonto e.U. für ihre Terminbuchung. Geändert ab 27.11.2026 auf Basis von `v1.41.0` (AGPL-3.0 § 5a). Keine offizielle
Tymeslot-Version.

## Zweige und Versionen

- `somonto`: Tymeslot-Tag plus die Somonto-Änderungen. `main` bleibt der Stand von Tymeslot.
- Image: `ghcr.io/somonto/tymeslot:<Tymeslot-Version>-somonto.<n>`, gebaut von `.github/workflows/somonto-image.yml`
  (nur `release-slim`, linux/amd64). Die übrigen Workflows von Tymeslot sind im Fork abgeschaltet.
- Nachziehen einmal im Monat: `somonto` auf den neuen Tag umsetzen (rebase), Tests der Somonto-Dateien laufen lassen,
  neues Image `…-somonto.1`. Sicherheitskorrekturen von Tymeslot sofort.

## Änderungen (Design Quill)

- Angaben in drei Seiten: „Ihre Angaben“ (Fragen außer Telefon, Name), „Kontakt“ (E-Mail, Telefonfragen), „Übersicht“
  (mit wem, wann samt Zeitzone als Name, Bestätigung an die E-Mail) mit „Gespräch buchen“; kein Nachrichtenfeld.
  `lib/tymeslot_web/themes/quill/scheduling/{live.ex,components/booking_component.ex}`
- Eine Buchungsseite mit genau einem Termintyp öffnet im Kalender, ohne Schritt „Dauer“; Foto und Begrüßung stehen dann
  über dem Kalender. `lib/tymeslot_web/themes/shared/somonto_steps.ex`
- Einbettung: Meldung `{ type: "tymeslot-step", step, index }` an die einbettende Seite bei jedem Schrittwechsel
  (gleiche Herkunftsprüfung wie `tymeslot-resize`). `assets/js/iframe_embed.js`
- Vorausfüllen per Anker zusätzlich `company` und `phone` (Antworten auf die Firmen- und Telefonfrage); `+` in `name`
  und `company` gilt als Leerzeichen. `assets/js/attendee_prefill.js`, `lib/tymeslot/scheduling/theme_flow.ex`,
  `lib/tymeslot_web/themes/shared/live_helpers/step_entry.ex`
- Nach der Wahl einer Uhrzeit gleitet die Seite langsam (800 ms, ease-in-out, eigene rAF-Animation) zu „Weiter“, nur wenn der
  Knopf nicht im Bild ist; „Bewegung reduzieren“ springt. Eingebettet meldet die Seite `{ type: "tymeslot-reveal", top, bottom }`
  an die einbettende Seite, die scrollt. `assets/js/somonto_weiter_scroll.js`, `assets/js/iframe_embed.js`
- Erstes Laden (Quill): Preload der beiden per `@import` geladenen Stile (`scheduling-theme-quill.css`, `somonto-stil.css`) im
  Kopf, Foto mit `fetchpriority="low"`. `lib/tymeslot_web/components/layouts.ex`, `…/quill/…/schedule_component.ex`
- Nextcloud Talk (Niklas 02.12.2026): Gesprächsraum jeder Buchung ohne Lobby (auch beim Verschieben und bei übernommenen
  Räumen), Gäste dürfen den Anruf starten (Rechte 246), Raumname „Ihr <Termintyp>“ ohne Namen und ohne „(intern)“,
  mit Antwort auf die Firmenfrage „Ihr <Termintyp> – <Firma>“ (Firma gekürzt auf 255 Zeichen gesamt, auch beim
  Verschieben; `EventDetails.company`, `Tymeslot.CustomFields.CompanyAnswer`), Beschreibung „Ihr <Termintyp> mit Somonto.“
  (Niklas 03.12.2026; ohne erkennbaren Termintyp „Ihr Termin mit Somonto.“, Zeile „Reference:“ unverändert).
  `lib/tymeslot/integrations/video/providers/nextcloud_talk/booking_conversation.ex`, `…/nextcloud_talk_provider.ex`,
  `lib/tymeslot/integrations/video/event_details.ex`, `lib/tymeslot/workers/video_sync_worker.ex`
- Bestätigung (Niklas 03.12.2026): Haken, „Termin gebucht“, wohin die Einladung ging, Terminkarte (Termintyp, Datum, Uhrzeit),
  „Fertig“ und „Zum Kalender hinzufügen“ nebeneinander wie in der Übersicht; kein „Weiteren Termin buchen“. „Fertig“ führt dorthin,
  wo die Buchung herkam: Anker `zurueck=<URL>` (nur https auf somonto.com und Subdomains, im sessionStorage des Tabs gemerkt) oder
  `zurueck=schliessen`; auf einer Seite „…-intern“ schließt er das Fenster (sonst Hinweis); eingebettet ohne Anker
  die Startseite der einbettenden Seite im ganzen Fenster; sonst `https://somonto.com/`.
  `…/quill/scheduling/components/confirmation_component.ex`, `assets/js/somonto_zurueck.js`. Keine neuen Tailwind-Klassen im Fork
  (sonst neuer Hash der Quill-Datei und die Stil-Einbindung greift nicht), der Stil steht in `somonto-stil.css` (betrieb).
- Kalender nicht lesbar (Niklas 23.12.2026): statt „keine Zeiten“ gelten die Einträge des letzten Abgleichs, höchstens 24 Stunden
  danach; die Störung zählt weiter für die Meldungen. Risiko: ein seither eingetragener Termin fehlt.
  `lib/tymeslot/integrations/calendar/{last_known_events,events}.ex`
- Fußzeile ohne Quelltext-Link (Niklas 28.11.2026: „ganz weglassen“); `…/shared/components/legal_links.ex` wie v1.41.0.
- Tests: `test/tymeslot_web/live/themes/somonto_quill_details_test.exs`, JS-Tests in `assets/js/__tests__/`.
  Tests von Tymeslot, die den alten Quill-Ablauf (Fragen je Seite, Nachrichtenfeld, Schritt „Dauer“, Fuß) prüfen, stehen in `somonto/bekannte-abweichungen.txt` (283 am 28.11.2026, CalendarPubSubTest wackelt). „Somonto prüfen“ lässt
  die volle Suite laufen und wird rot, sobald ein Test scheitert, der dort nicht steht (`somonto/suite_abgleich.py`);
  wieder grüne Tests meldet der Lauf als `GREEN`, die Zeile fliegt dann raus. Beim monatlichen Nachziehen: neue
  `NEW`-Zeilen ansehen, echte Brüche beheben, nur Prüfungen des alten Ablaufs in die Liste.

## 1.41.0-somonto.17 (24.12.2026)

Every booking page follows the lead account (`config :tymeslot, :somonto_lead, "beratung"` in `config/prod.exs`,
`Tymeslot.SomontoLead`; D-439), page by page of the same address, else the lead's profile: design, heading, instruction and the booking window of the meeting type at the same
address. The greeting is always "Mit <name>.". Quill is the only theme on offer (`Themes.Catalog`), `?theme=` for another
one counts as no request. What an organiser saved for these stays stored, unused; the dashboard's design screen is
read-only for everyone but the lead. If the lead's username changes, change the setting. No migration.

## 1.41.0-somonto.16 (23.12.2026)

Booking page keeps showing free times when a calendar cannot be read: busy times from the last successful sync (at most
24 hours old) instead of refusing everything (`Calendar.LastKnownEvents`, `events.ex`). Bookings made in Tymeslot stay
blocked. No migration.

## 1.41.0-somonto.15 (23.12.2026)

The stored greeting ("Ihr Berater ist …") says "Dein" on `?locale=du`. No migration.

## 1.41.0-somonto.14 (23.12.2026)

Informal German for booking pages embedded in Somonto's landing pages: `?locale=du` (`Locales.base/1`,
`Gettext.InformalFallback`, `priv/gettext/du` with only the differing sentences). Applies to that page only: not in any
picker, not remembered, stored as `de`, emails stay formal. No migration.

## 1.41.0-somonto.13 (23.12.2026)

Link previews of booking pages: always the Somonto card (`priv/static/images/brand/somonto-linkbild.jpg`), title and
description always German, site name Somonto (`layouts.ex`, `scheduling_root.html.heex`). No migration.

## 1.41.0-somonto.12 (23.12.2026)

Times behind parts of the day (Quill only): a flat day with two or more parts shows one button per part, named by its
first free time ("ab 14:00"), all closed at first; a click opens that part only. `SlotList` attribute
`collapse_periods`, `SlotGrouping.period_toggles/2`, state in the existing `expanded_hour`/`toggle_hour`. The other
themes and a day with one part stay as upstream. Style: `.slot-list__period-toggle` in `somonto-stil.css`.
