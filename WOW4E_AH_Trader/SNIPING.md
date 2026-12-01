# Sniping

Öffnen: Reiter **Sniping** oder `/aht sniping`. Am geöffneten AH startet **AH scannen** den bestehenden vollständigen Übersichtsscan. Alle erfassten Itemvarianten werden bewertet, unabhängig von Berufen, Bestand oder Beobachtungslisten. Die Trefferliste hat kein Top-50-Limit. Über **Mehr → Kandidaten detailliert prüfen** oder `/aht scan details` erhalten bis zu 50 Sniping-Kandidaten bevorzugt eine separate Detailprüfung; übrige Treffer bleiben sichtbar. Der Übersichtsscan hängt diese Einzelabfragen nicht automatisch an. Ein Scan kann durch den Client, das 100-Seiten-Limit oder einen Abbruch unvollständig sein; der Scanstatus zeigt das an.

## Anzeige und Bedienung

- **Kauf/Stk:** zuletzt beobachtetes günstigstes Angebot. Angebote sind standardmäßig höchstens eine Stunde alt. Keine Zusage, dass die Auktion noch verfügbar ist.
- **Ziel/Stk:** vorsichtige Schätzung eines Wiederverkaufspreises anhand abgeschlossener Beobachtungstage, abzüglich mindestens eines Kupfers Unterbietung.
- **Rabatt:** Abstand des Kaufpreises zum historischen Vergleichswert. Standardmäßig mindestens 20 %.
- **Potenzial/Stk:** Zielpreis minus AH-Verkaufsabzug minus Kaufpreis, nur bei erfolgreichem Verkauf zum geschätzten Zielpreis. Mindestens der eingestellte Mindestgewinn. Verlorene Kautionen bei Fehlschlägen kommen hinzu. Der Hover zeigt die bestehenden Kautions-/Fehlversuchsszenarien; fehlende Clientwerte bleiben unbekannt.
- **Konfidenz:** Bewertung der historischen Preisgrundlage von 0 bis 95/100, **keine statistisch kalibrierte Verkaufswahrscheinlichkeit**. Angebotsdaten belegen weder Nachfrage noch echte Verkäufe oder Verkaufsdauer. Auch viele stabile Angebote können unverkäuflich sein.
- **Tage / Alter:** unabhängige historische Beobachtungstage und Alter des aktuellen Angebots. Hover und Detailbereich zeigen zusätzlich effektiv gewichtete Tage, Verlaufstrend und historische Stützung.

Standardmäßig wird nach Konfidenz absteigend sortiert. Spaltenüberschriften sortieren, Rechtsklick filtert. Die Schaltflächen oberhalb der Liste filtern Konfidenz und Rabatt. Suche, Sortierung und Filter werden für diesen Reiter getrennt gespeichert. Rabattfilter können die eingestellte Grundschwelle weiter erhöhen.

**Mehr → Einstellungen** enthält Mindestrabatt, maximales Sniping-Preisalter und die gemeinsame Halbwertszeit der Historie (jeweils Sekunden: 3600 = eine Stunde, 604800 = sieben Tage). Änderungen wirken auf vorhandene Daten. Es werden keine Marktdaten gelöscht.

Auswahl → **Kaufchance** öffnet den vorhandenen Kaufdialog mit frischen Listings, Mengen-/Preisprüfung und Spielerbestätigung. Ein günstiger Stückpreis bedeutet nicht, dass eine Itemauktion teilbar ist. Ganze Stapel werden weiterhin vollständig eingeplant. Shift+Linksklick öffnet die AH-Suche. Sniping startet keine automatischen Käufe oder wiederholten Scanschleifen.

## Preis- und Konfidenzmodell

Verwendet werden ausschließlich eigene Tageswerte der exakten Markt-/Itemvariante im aktiven Realmpool, standardmäßig aus maximal 30 zurückliegenden Kalendertagen. Wie die bestehende Speicherung bildet AHT Tagesgrenzen anhand der Zeitstempel in 86400-Sekunden-Schritten. Mindestens zwei abgeschlossene Beobachtungstage sind erforderlich; heutige Scans beeinflussen ihren eigenen historischen Vergleich nicht. Mehrere Scans am selben Tag erhöhen die Zahl unabhängiger Tage nicht. Externe Cachepreise erzeugen weiterhin keine Tageswerte und dienen nicht als aktuelle Sniping-Angebote.

Ein Tageswert erhält Gewicht `2 ^ (-Alter / Halbwertszeit)`. Nach sieben Tagen hat er standardmäßig halbes, nach 14 Tagen ein Viertel seines ursprünglichen Gewichts. Effektive Tage sind die Summe dieser Gewichte.

Der Vergleichspreis ist das Minimum aus gewichtetem historischem Median, gewichtetem Median der letzten sieben abgeschlossenen Tage und jüngstem abgeschlossenen Tageswert. Bei einem fallenden, altersgewichteten Logpreistrend wird zusätzlich dessen Schätzung für heute als Obergrenze verwendet. Historische Extremwerte werden für die Trendberechnung auf das gewichtete 10./90. Perzentil begrenzt. Ein aufsteigender Trend hebt das Ziel nicht spekulativ an. Einzelne alte Hochpreise oder ein gerade erfolgter Preisrückgang sollen dadurch keine künstlichen Schnäppchen erzeugen.

Konfidenz steigt mit effektiv gewichteten Beobachtungstagen und der beobachteten Zeitspanne. Sie sinkt bei breiter historischer Preisstreuung, fallendem Trend, alten Vergleichsdaten oder älterem aktuellem Angebot. Die **historische Stützung** ist der gewichtete Anteil vergangener Tagespreise, deren Erlös nach AH-Abzug über dem heutigen Kaufpreis lag. Sie ist ein Preisvergleich, keine beobachtete Verkaufsquote. Die Konfidenz kombiniert diese Faktoren multiplikativ und ist bei 95 begrenzt; ausreichende Historie allein beweist keinen Wiederverkauf.

Nach einem erfolgreich abgeschlossenen vollständigen Übersichtsscan verschwinden dort nicht mehr gesehene Items aus den Sniping-Treffern, während ihre Historie erhalten bleibt. Eine erneute eigene Beobachtung kann sie wieder aktivieren. Teilscans behaupten keine Abwesenheit. Vor jedem Kauf bleibt deshalb die aktuelle Detailprüfung erforderlich.

## Verifikation

`Tests/Sniping.lua` prüft unabhängige Tage, Altersgewichtung, Trendwechsel, einzelne Preisspitzen, Volatilität, Datenalter, externe Quellen, AH-Abzug und Unterbietung, Itemvarianten, mehr als 50 Treffer, vollständige/teilweise Scans sowie UI-Filter und Kauf-/Scan-Anbindung. Ausführung über `Tests/RunBehavior.py` mit Lua 5.1. Echte Clientdarstellung und reale Verkäuflichkeit werden dadurch nicht bestätigt.
