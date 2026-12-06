# WOW4E AH Trader

<p align="center">
  <img src="WOW4E_AH_Trader/Assets/WOW4E_AH_Trader-logo.png" alt="WOW4E AH Trader Logo" width="240">
</p>

Ein eigenständiger Auction-House-, Rezept- und Margenanalysator für **World of Warcraft: Forever**. Das Addon ist aus dem ursprünglichen `TWOW_AH_Trader`-Projekt abgeleitet, verwendet aber eine getrennte moderne API-Schicht für die Forever-Beta.

> Status: Forever, Interface `16001`, Version `0.9.17-beta`; installierter Vergleichsclient `1.60.1.70938`. Lua-5.1-Verhaltenstests bestehen; echte Client-Käufe, Darstellung und vollständiger Spielneustart bleiben separat abzunehmen.

## Neu in 0.9.16: schneller AH-Preisüberblick

**AH scannen** lädt die Preisübersicht nach dem Prinzip des installierten Auctionator 346: nächste Browse-Seite anfordern, sobald die gemeinsame AH-Drosselung bereit ist. Die bisherigen 150 ms Pause pro Folgeseite und die automatisch angehängten Einzelabfragen für Rezepte, Beobachtungen und Kandidaten entfallen. Auch Detailabfragen erhalten keine pauschale 100-ms-Pause mehr; bei gesperrter AH bleibt der bisherige Warteabstand bestehen.

Detailprüfungen starten separat über **Mehr → Kandidaten detailliert prüfen**, `/aht scan details`, **Rezepte scannen** oder **Items scannen**. Vor Käufen werden aktuelle Listings weiterhin geprüft. Preisquelle, Historie und vorhandene detaillierte Verteilungen bleiben erhalten. Nachgelieferte Browse-Seiten zählen jetzt zum 100-Seiten-Limit; fehlende Antworten enden nach 30 Sekunden mit korrektem Fehler-/Teilscanstatus. [Vergleich und Prüfnachweise](WOW4E_AH_TRADER_SCANVERGLEICH_2026-11-14.md).

## Neu in 0.9.15: Sniping

**Sniping** oder `/aht sniping` zeigt Schnäppchen aus dem gesamten erfassten AH-Markt mit Rabatt, vorsichtigem Wiederverkaufsziel, Potenzial nach AH-Gebühr und Konfidenz. Eigene abgeschlossene Beobachtungstage werden zeitlich gewichtet (standardmäßig sieben Tage Halbwertszeit); jüngste Preisrückgänge, Schwankungen und alte Daten senken Zielpreis beziehungsweise Konfidenz. Viele Scans an einem Tag erhöhen die Zahl unabhängiger Vergleichstage nicht.

Standard: mindestens 20 % Rabatt, zwei historische Beobachtungstage und höchstens eine Stunde alte Angebote. Suche, Rabatt-/Konfidenzfilter und Sortierung werden pro Ansicht gespeichert. **AH scannen** erfasst alle sichtbaren Items; Kandidaten können separat bevorzugt detailliert geprüft werden. Käufe verwenden den vorhandenen Ablauf mit Live-Preisprüfung und Spielerbestätigung. Konfidenz bewertet die Preisgrundlage, keine gemessene Verkaufswahrscheinlichkeit: echte Verkäufe, Nachfrage und Verkaufsdauer sind unbekannt. Kautionsrisiken bleiben separat sichtbar. [Bedienung und Bewertungsmodell](WOW4E_AH_Trader/SNIPING.md).

## Neu in 0.9.14: Kaution und Verkaufsrisiko

Der Gewinn bei erfolgreichem Verkauf enthält nur den konfigurierten Verkaufsabzug (standardmäßig 5 %) und die Einkaufs-/Herstellungskosten. Die Kaution wird separat als vorab benötigtes Gold gezeigt: Bei Verkauf wird sie erstattet, bei Ablauf oder Abbruch geht sie verloren.

- Die Verkaufsprüfung fragt die Kaution für jede Teilauktion mit Menge und Laufzeit direkt beim Client ab und zeigt zusätzlich die Gesamtkaution. Keine fest eingebaute Mindestkaution: Sowohl 1 Silber als auch eine spätere Änderung auf 1 Kupfer werden vom Client übernommen. Fehlende/fehlerhafte Abfragen erscheinen als **unbekannt** und verhindern den betroffenen Post.
- Unmittelbar vor dem Posten werden Bestand, Preisminimum und Kaution erneut geprüft. Steigt die Kaution, muss die Vorschau erneut geprüft werden. Weiterhin erfordert jede Teilauktion einen eigenen Klick.
- Verkaufsdetails und Rezept-/Chancen-Tooltips zeigen den Gewinn bei direktem Verkauf sowie nach einem/zwei verlorenen Kautionen und anschließendem Verkauf. Mengen und Laufzeiten stehen dabei; Chancen verwenden als Vergleich eine Auktion mit **einem Stück**. Ohne Kostenbasis wird ausdrücklich Nettoerlös angezeigt. Ohne Client-Kautionswert bleibt das Risiko unbekannt, insbesondere für noch nicht hergestellte Items.
- **Mehr → Einstellungen → Verkaufsminimum: einen Fehlversuch einkalkulieren** sichert die Preisuntergrenze zusätzlich gegen eine verlorene Kaution ab (standardmäßig aus). Dies ist ein Szenario, keine Absatzprognose. Bereits tatsächlich verlorene Kautionen werden nicht automatisch erfasst; die Postinghistorie ist kein Verkaufsnachweis.

Hintergrund, recherchiert am 10.11.2026: [beobachtete Mindestkaution von 1 Silber](https://www.wowhead.com/news/minimum-deposit-of-1-silver-required-to-list-items-at-auction-house-in-wow-383774), [angekündigte Senkung auf 1 Kupfer](https://www.wowhead.com/forever/news/minimum-deposit-on-ah-being-reduced-to-1-copper-soon-in-wow-forever-383786). Die aktuelle Client-Abfrage bestimmt den verwendeten Betrag.

## Neu in 0.9.13: Addon vollständig zurücksetzen

**Mehr → Addon komplett zurücksetzen**, der gleichnamige Knopf in den Einstellungen oder **`/aht reset`** öffnen eine Bestätigung. Erst **Alles löschen und neu laden** entfernt sämtliche gespeicherten AHT-Daten und lädt die WoW-Oberfläche automatisch neu.

Gelöscht werden alle Markt-/Beta-Pools, Preise, Verläufe, Scanstände, **Berufs- und Rezeptdatenbanken**, Beobachtungs-/Einkaufslisten, gespeicherten Bestände, Aufträge, Kauf-/Postingprotokolle und Einstellungen. AHT beginnt mit einer leeren Datenbank und Werkseinstellungen. Kein stiller Reset beim Installieren. Laufende Käufe/Posts zuerst abschließen oder abbrechen. Der Dialog kann ohne Änderung geschlossen werden. Neue Live-Daten, etwa der aktuelle Tascheninhalt nach dem Neustart oder Rezepte beim Öffnen eines Berufs, werden danach wieder normal erfasst.

## Kompatibilitätskorrekturen in 0.9.11

- Detailabfragen warten auf verfügbare ItemKey-Daten. Noch nicht geladene Suchresultate werden erneut geprüft und nicht als erfolgreicher leerer Markt behandelt. Maximal drei Versuche mit jeweils 15 Sekunden; Wiederholungsereignisse verlängern die Frist nicht.
- Commodity-Ereignisse verändern keine wartenden Item-Käufe. Auch Item-Kaufereignisse werden nur für die passende Transaktionsart und Phase verarbeitet. Ohne eindeutige Transaktionskennung bleiben parallele Käufe aus mehreren Addons zu vermeiden.

## Neu: klarere Arbeitsabläufe nach Auctionator-Vorbild

- Rezeptkosten, Gewinn und Verkaufspreis in der Haupttabelle eindeutig **pro Stück**. Zielmengen im Einkaufsplan sind fertige Items; notwendige Herstellvorgänge und Rundungen werden separat angezeigt.
- Einkaufsplan mit vollständiger Zutatenliste: Bedarf, Tasche, gespeicherte Bank, Reservierungen, Fehlmenge, Stück- und Gesamtkosten. Bereits bezahlte Käufe bleiben im Auftragswert enthalten.
- Vor jeder nächsten Zutat werden Ergebnis und Materialpreise erneut abgefragt. Mindestmarge, Mindestgewinn, Budget und verfügbares Gold werden auch unmittelbar vor dem geschützten Kauf geprüft.
- Verkaufsarbeitsplatz mit Taschenliste, aktueller Konkurrenz, Historie, Preisminimum, Nettoerlös und Kaution. Gold-/Silber-/Kupfer-Eingabe; Forever-Dauern **2/8/24 Stunden**, intern API-Werte **1/2/3**. Nicht teilbare Stapel werden als ausdrücklich getrennte Posts gezeigt.
- Kaufchancen verwenden korrekte Prozentgrenzen und positiven Nettoüberschuss; NPC-Liquidation ist getrennt von spekulativem AH-Wiederverkauf. Datenabdeckung ist keine Erfolgswahrscheinlichkeit; Angebotsmenge ist keine Nachfrage.
- Marktübersichten überschreiben keine detaillierten Verteilungen. Preisquelle und Verteilungsalter bleiben erhalten; unbekannte Listingzahlen werden als `?` angezeigt. Beobachtete Items, Rezeptzutaten und Kandidaten können separat detailliert geprüft werden.
- Begrenzter Pool sichtbarer Tabellenzeilen, gebündelte Suchupdates, sortierbare Spalten und **Rechtsklick auf jede Überschrift zum Filtern**. Suche, Sortierung, Filter, optionale Marktspalten und Position werden je Ansicht gespeichert.
- Native WoW-Reiter, Itemicons, Seltenheitsfarben und Münzanzeigen. Schwarze, deckende, verschiebbare Arbeitsfenster; Escape schließt das oberste AHT-Fenster. Der Rezeptplan bleibt unabhängig vom AH-Fenster.
- Benannte Einkaufs-/Beobachtungslisten, gemeinsame offene Zutaten mehrerer Aufträge, letzte Suchen, 7-/30-Tage-Preisbalken und kleine Einstellungen unter **Mehr**.
- Schema-5-Migration ohne Löschen vorhandener Preise/Rezepte. Markt und Historie werden nach dem vom Client gemeldeten verbundenen Realm-Set getrennt; wechselnde numerische Regionswerte ändern den Pool nicht. Altbestände behalten den Hinweis „Herkunft unbekannt“; das tatsächliche Forever-Marktpoolverhalten muss im Client geprüft werden.
- Optionaler Auctionator-API-v1-Fallback mit Quelle/Alter und Einkaufslistenexport. Der Fallback-Cachepreis erzeugt **keine** AHT-Historienproben. Ist Auctionator installiert, übernimmt AHT jedoch nach jedem Auctionator-Scan bzw. -Suchlauf die heute gesehenen Preise aller AHT-relevanten Items (Scanziele: Rezepte, Beobachtungsliste, Ruf, Bestand) als Quelle „Auctionator-Cache“ in Marktdaten und Verlauf, sofern sich der Preis geändert hat oder AHT das Item heute noch nicht selbst gescannt hat. Standalone-Betrieb bleibt möglich.

Geschützte Käufe benötigen sichtbare Spieleraktionen. AHT bereitet die nächsten Schritte automatisch vor, umgeht aber keine WoW-Bestätigungen. Parallelkäufe oder parallele Vollscans in Auctionator und AHT vermeiden. Der manuell auswählbare **Replikat-Scan ist experimentell** und fällt bei Ablehnung/Timeout auf die AH-Übersicht mit maximal 100 Seiten zurück.

## Funktionen

- modernes `C_AuctionHouse`-Scanning mit Queue, Throttle-Handling, Timeout und Retry
- kompletter AH-Scan aller bekannten Items aus Taschen, Bank, Berufen, Materialliste und bisheriger Markt-Historie
- AH-Preiszeilen in Standard-Itemtooltips von Inventar, Bank und Berufsansicht
- kompatibler TooltipDataProcessor-Hook für die Forever-Beta ohne veralteten `OnTooltipSetItem`-Zugriff
- aktueller Preis, altersgewichteter Durchschnitt, robuster Marktwert und Preisänderung seit dem letzten Scan in Item-Hovern und Kontextfenstern
- Shift+Linksklick auf eine Ergebniszeile öffnet das Item über die exakte AH-Suche, ohne das Trader-Fenster zu schließen
- Strg+Linksklick auf ein herstellbares Ergebnis öffnet den eigenständigen Rezeptplan mit Ergebnis-/Material-Listings, Bedarf, Tasche/Bankbestand und separaten Kaufaktionen
- Rezeptauswertung und Gewinn-/Margenberechnung
- Materialüberwachung und begrenzte Marktpreis-Historie
- robuste Marktwerte aus Preisverteilung, altersgewichteten Tagessnapshots, Preisband und Trend
- Chancenansicht für Kauf- und Verkaufsgelegenheiten mit AH-Gebühr, Datenabdeckung, ROI und getrenntem NPC-Vergleich
- vollständiger AH-Markt-Scan über alle Browse-Seiten; Chancen werden nicht mehr auf bekannte Rezept-, Inventar- oder Materialitems begrenzt
- Kaufpläne für Items und Commodities mit Preisprüfung und sichtbarer Bestätigung
- berufsübergreifende Herstellungsaufträge mit Mengenempfehlung und Live-Marge
- automatische gemeinsame Einkaufsliste für alle Rezeptzutaten
- Taschen- und Bankbestand mit Reservierungen zwischen mehreren Herstellungsaufträgen
- dauerhaftes Kaufprotokoll mit gekaufter Menge und Goldkosten pro Auftrag
- Verkaufspläne mit Bestands-, Kautions- und aktueller Konkurrenzprüfung
- Runenstoff-/Ruf-Funktion für Hauptstadtfraktionen bis Ehrfürchtig
- Transmutationsanalyse
- Runtime-Diagnose über `/aht debug`
- Hauptansichten `Herstellen`, `Markt`, `Beobachten` und `Sniping`, plus Berufsauswahl, Transmute-Filter und Chancenfilter im Markt
- Marktansicht über alle erfassten AH-Items, mit Filtern für beobachtete Items und Taschen-/Bankbestand
- Scan-Auswahl für bekannte Items, den vollständigen AH-Markt oder ein ausgewähltes Item; Fortschritt und Teilscans werden angezeigt
- klickbare Spaltenüberschriften und Detailbereich für Preisverlauf, Bestand, Zutaten und Herstellvorschläge
- UI mit Suche und gespeicherten Filtern, Spalten und Sortierposition je Ansicht
- wiederverwendete sichtbare Tabellenzeilen ohne Begrenzung der Ergebnisanzahl
- persistenter SavedVariables-Schutz gegen temporär leere Berufsdaten beim Clientstart sowie reparierte Markt-Indizes nach einem Neustart
- persistenter Berufskatalog mit Rezeptindex: gespeicherte Rezepte werden direkt nach dem Neustart geladen; Berufsevents führen nur einen Delta-Upsert für neue oder geänderte Rezepte aus
- verschiebbare Dialoge ohne Überlagerung von Rezeptaktions- und Postplanfenster
- vollständig deckender Hintergrund für Hauptfenster und Dialoge
- vollständig schwarzer, undurchsichtiger Hintergrund für alle AHT-Fenster; der Rezept-/Materialplan ist ein eigenständiges, verschiebbares Fenster
- fehlende SavedVariables werden nicht mehr still in eine leere Datenbank umgewandelt; AHT zeigt eine Wiederherstellungs-/Erstinstallationsauswahl

## Installation

Den Ordner `WOW4E_AH_Trader` nach folgendem Pfad kopieren:

```text
World of Warcraft\_forever_\Interface\AddOns\WOW4E_AH_Trader\
```

**Für die Installation das Spiel vollständig beenden und neu starten.** Bei Änderungen an der TOC-Dateiliste übernimmt ein bloßes `/reload` neue Module nicht zuverlässig. Die bestehende Datei `WTF/Account/<Account>/SavedVariables/WOW4E_AH_Trader.lua` nicht löschen oder während eines laufenden Clients überschreiben.

Beim Umstieg aus `_classic_beta_` werden Addon und gespeicherte Daten nicht automatisch nach `_forever_` übernommen. SavedVariables und vorhandene `.bak`-Dateien zuerst sichern und nur in das passende Release-Accountverzeichnis übernehmen. Beta- und Release-Märkte bleiben getrennt, wenn der Client unterschiedliche Realm-Sets meldet; historische Pools nicht löschen oder umbenennen.

## Befehle

| Befehl | Funktion |
|---|---|
| `/aht` | Hauptfenster öffnen |
| `/aht scan` | vollständigen Scan der bekannten Items starten |
| `/aht scan all` | vollständigen Scan ausdrücklich erzwingen |
| `/aht scan market` | alle Items aus dem AH-Browse-Katalog erfassen und Chancenhistorie aufbauen |
| `/aht recipes` | gelernte Rezepte ausgeben |
| `/aht mats add <Item-Link>` | Material zur Überwachung hinzufügen |
| `/aht mats remove <Item-Link>` | Material entfernen |
| `/aht ruf` | aktuellen Ruf-/Runenstoffbedarf ausgeben |
| `/aht transmute` | Transmutationsmargen ausgeben |
| `/aht orders` | aktive Herstellungsaufträge und reservierte Materialien anzeigen |
| `/aht chancen` | belastbare AH-Chancen und Netto-ROI anzeigen |
| `/aht stop` | laufende Operationen abbrechen |
| `/aht debug` | Client- und API-Diagnose ausgeben |
| `/aht reset` | Bestätigung für einen vollständigen Addonreset einschließlich Berufen, Rezepten und Einstellungen |

Beim Öffnen des Auktionshauses erscheint ein `AH Trader`-Button direkt unterhalb der AH-Titelleiste. Die Hauptnavigation fokussiert `Herstellen`, `Markt`, `Aufträge` und `Chancen`; `Ruf` und `Diagnose` liegen unter `Mehr`. Die Berufsauswahl und der Transmute-Filter liegen in `Herstellen`. In `Markt` wechselt der Filter zwischen allen erfassten, beobachteten und in Taschen/Bank vorhandenen Items. Die Suche filtert nach Name, Item-ID und Beruf; `Nur profitabel` grenzt die passenden Ansichten auf positive Ergebnisse ein. Jede sichtbare Tabellenüberschrift ist anklickbar und sortiert ihre Spalte. Ein einfacher Klick wählt eine Zeile und zeigt zusätzliche Angaben im Detailbereich; `Im AH suchen` und `Kaufplan`/Aktionen sind dort sichtbar. Fensterposition, Größe, Ansicht, Filter und Sortierung werden gespeichert.

Die Scan-Auswahl ist unabhängig von der Ansicht: `Bekannte Items` aktualisiert Rezept-, Material-, Inventar- und bereits erfasste Markteinträge; `Ganzer AH-Markt` übernimmt die Browse-Items; `Ausgewähltes Item` aktualisiert nur das markierte Ergebnis. Der Status zeigt erfasste und verworfene Einträge, Seitenzahl sowie Alter des letzten Scans. Nach 100 Browse-Seiten wird ein Lauf als teilweise abgeschlossen markiert. `Abbrechen` erhält bereits erfasste Preise.

Bei herstellbaren Ergebnissen öffnet `Strg+Linksklick` den Reiter `AHT Rezept` direkt im geöffneten Auktionshaus. Er zeigt die aktuellen Listings des Ergebnisses und jeder benötigten Zutat, die benötigte Menge pro Herstellvorgang und für die gewählte Gesamtmenge, Taschen-/Bankbestand, den voraussichtlichen Einkaufspreis sowie eine eigene `Kaufen`-Schaltfläche je Material. Die Kaufprüfung läuft über dieselbe Live-Preis- und Mengenbestätigung wie AutoBuy; vor dem finalen Commodity-Kauf bleibt die sichtbare Blizzard-Bestätigung erforderlich. Über `Herstellvorgänge` kann die Einkaufsliste ohne erneuten Rezeptscan neu berechnet werden.

Beim Überfahren eines Rezepts zeigt ein Kontextfenster die Zutaten, aktuellen Scanpreise, robusten Marktwert, Bestand, Reservierungen und den altersgewichteten Durchschnittspreis. Zusätzlich ergänzt der Standard-Itemtooltip in Taschen, Bank und Berufsansicht dieselben AH-Werte. In der Rezepttabelle ist `Aktuell` immer der letzte AH-Scan; `Marktwert` dient als robuste Orientierung, ob dieser aktuelle Preis über oder unter dem historischen Niveau liegt. Gewinn und Marge verwenden den aktuellen Scan, sofern vorhanden, und fallen nur bei fehlendem aktuellem Scan auf den robusten Marktwert zurück. Der robuste Marktwert basiert auf Preisverteilung und Tagessnapshots; ältere Tage verlieren standardmäßig mit einer Halbwertszeit von sieben Tagen an Einfluss. Materialien zeigen zusätzlich Preisband und Trend und bieten per Klick einen erneuten Scan oder das Entfernen aus der Überwachung.

Die Ansicht `Chancen` enthält zwei klar getrennte Zeilentypen: `Kaufen` für aktuelle Angebote unter dem robusten Marktwert und `Verkaufen` für Items im eigenen Bestand, deren aktueller Nettoerlös über Markt-, Herstellungs- oder Händlervergleich liegt. `AH-Markt` erfasst dafür alle Items aus den Browse-Seiten des offenen AH, nicht nur Rezepte, Inventar und überwachte Materialien. Ein einzelner Scan liefert den aktuellen Bestand; ab dem zweiten Scan kann das Addon für jedes weiterhin angebotene Item eine belastbare Preisabweichung und Preisentwicklung berechnen. Sie zeigt Netto-Gewinn, ROI, Bestand, Listing-Anzahl und ein Vertrauensniveau.

## Herstellungsaufträge und AutoBuy

`Trank` steht im Addon für jedes herstellbare Ergebnis eines erkannten Berufsrezepts. Der Forever-Port speichert Rezepte berufsübergreifend: Jeder Beruf muss mindestens einmal geöffnet werden, damit seine gelernten Rezepte eingelesen werden.

Der Rezeptkatalog und seine Indizes werden direkt aus SavedVariables geladen. Geöffnete Berufe ergänzen oder aktualisieren den Bestand per Delta-Abgleich; ein vorübergehend leerer Berufsdaten-Event löscht keine bekannten Rezepte.

Fehlt die SavedVariables-Tabelle, erzeugt AHT sie nicht automatisch. Wer bereits Daten hatte, soll im Wiederherstellungsfenster `Erneut laden` wählen und **keine neue Datenbank anlegen**. Eine `.bak` darf nur bei vollständig beendetem WoW-Client wiederhergestellt werden; vorher beide Dateien separat sichern. `Store:Save()` aktualisiert den kanonischen In-Memory-Stand. Die Datei-Serialisierung erledigt WoW bei `/reload` beziehungsweise regulärem Logout; ein Save-Aufruf allein beweist also noch keine erfolgreiche Speicherung auf Datenträger.

Die Rezeptliste zeigt eine konservative Mengenempfehlung sowie die erwartete Marge. Ein Klick auf ein Rezept öffnet den Herstellungs- und Einkaufsplan. Dort wird die gewünschte Anzahl an Herstellvorgängen eingegeben. Das Addon:

- multipliziert sämtliche Zutaten mit der gewählten Anzahl,
- zieht verfügbare Gegenstände aus Taschen und persönlicher beziehungsweise Reagenzienbank ab,
- berücksichtigt Materialreservierungen anderer aktiver Aufträge,
- prüft die fehlenden Mengen und Preisstufen live im Forever-Auktionshaus,
- wartet danach auf einen zweiten direkten Klick auf `Kauf auslösen` (damit der geschützte AH-Kauf im Benutzer-Event läuft),
- kauft die Zutaten in einer geführten Warteschlange; Commodities verlangen zusätzlich die sichtbare Preisbestätigung,
- speichert gekaufte Menge und Kosten beim zugehörigen Auftrag.

Aktive Aufträge bleiben in der Ansicht `Aufträge` erhalten. `Hergestellt` gibt ihre Materialreservierungen frei; `Stornieren` verwirft den Auftrag ebenfalls. Bankbestände werden beim Öffnen der Bank aktualisiert. Ist noch kein Banksnapshot verfügbar, zeigt das Addon den Bankwert als unbekannt an.

## Ruf- und Runenstoffanalyse

Beim Hovern über die Rufleiste ergänzt das Addon den Tooltip für die acht Hauptstadtfraktionen. Es zeigt fehlenden Ruf, benötigte 20er-Spenden, Runenstoffmenge und — nach einem Markt-Scan — die geschätzten AH-Kosten.

Runenstoff wird über Item-ID `14047` erkannt. Der Preis wird bevorzugt als gewichteter Durchschnitt der gespeicherten Markt-Snapshots verwendet; fehlt eine Historie, wird der zuletzt gescannte Mindestpreis genutzt.

## Sicherheitsmodell

Alle AH-Anfragen laufen über eine zentrale Queue. Der AutoBuy übernimmt Suche, Mengenplanung, Reservierungen und den Wechsel zur nächsten Zutat. Nach der asynchronen Live-Prüfung muss der Nutzer `Kauf auslösen` anklicken; dadurch werden geschützte AH-Kaufaufrufe innerhalb eines direkten Benutzer-Events ausgeführt. Forever verlangt für den finalen Commodity-Preis weiterhin eine sichtbare Bestätigung; Itemauktionen werden ebenfalls nicht ohne Benutzeraktion ausgelöst. Preis und Menge werden unmittelbar vor jedem Kauf erneut geprüft. Beim Posten werden Bestand, Preis, Laufzeit und Deposit unmittelbar vor dem API-Aufruf erneut geprüft.

## Projektstruktur

```text
WOW4E_AH_Trader/
├── AuctionHouse.lua       moderne AH-Abstraktion und Queue
├── Buyer.lua              Kaufplan und Bestätigung
├── Calculator.lua         Kosten-, Gewinn- und Margenberechnung
├── Opportunities.lua      Deal-Finder mit Risiko-, Liquiditäts- und ROI-Bewertung
├── Inventory.lua          Taschen-, Bank- und Reagenzienbankbestand
├── Production.lua         Herstellungsaufträge, Reservierungen und AutoBuy-Queue
├── Poster.lua              kontrolliertes Posten
├── Recipes.lua             Rezeptdaten aus C_TradeSkillUI
├── Reputation.lua          Ruf-/Runenstoffanalyse
├── Scanner.lua             Markt-Scanner
├── Store.lua               SavedVariables und Preis-Historie
├── Commerce.lua            Einkaufslisten, optionale Auctionator-API, Herkunft und Fehlertexte
├── Tooltips.lua            AH-Werte in Standard-Itemtooltips
├── UI.lua                  Hauptfenster und Dialoge
├── UX.lua                  Tabellenpool, Filter, wiederverwendbare Arbeitsfenster und Verlauf
└── Assets/
    └── WOW4E_AH_Trader-logo.png
```

## Prüfung

Der statische Quell-Audit prüft TOC-Dateien, moderne AH-Verträge, Marktstatistik, Chancenansicht, Ruf-Funktion und den Ausschluss der alten Legacy-AH-Symbole:

```powershell
.\WOW4E_AH_Trader\Tests\SourceAudit.ps1
node .\WOW4E_AH_Trader\Tests\lua-balance.mjs
```

Ein erfolgreicher Audit ersetzt keinen echten Test im Forever-Client. Für die erste Ingame-Prüfung empfiehlt sich ein kleiner Scan sowie ein unkritischer Kauf-/Postversuch mit niedriger Menge.

Zusätzlich echte Lua-5.1-Ausführung mit nachgebildeten WoW-APIs, einschließlich Ereigniskette, Cache-/Timeout-Regressionen, Transaktionszuordnung und serialisiertem Neustart:

```powershell
python -m venv .venv-aht-tests
.\.venv-aht-tests\Scripts\python.exe -m pip install -r .\WOW4E_AH_Trader\Tests\requirements.txt
.\.venv-aht-tests\Scripts\python.exe .\WOW4E_AH_Trader\Tests\RunBehavior.py
```

Die Testabhängigkeit ist ausschließlich für Entwickler; das Addon benötigt weder Python noch andere Addons. Zur Client-Abnahme siehe [Abnahme und Umsetzung](WOW4E_AH_Trader/Tests/CLIENT_ACCEPTANCE.md).

## Abgrenzung

Der ursprüngliche Turtle-WoW-Code bleibt erhalten. Der Forever-Port liegt ausschließlich im Ordner `WOW4E_AH_Trader`.
