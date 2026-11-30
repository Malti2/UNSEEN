# UNSEEN – App-Konzept

Stand: Montag, 30. November 2026 · Entwurf

## 1. Kurzfassung

UNSEEN ist ein Audio-Spiel für iPhone und AirPods. Die eigene Stadt ist die Spielwelt: Figuren, Signale und Missionen hängen an echten Orten und sind nur zu hören. Gespielt wird mit dem iPhone in der Tasche.

Das Hauptspiel ist eine **offene Welt**. Du bewegst dich frei durch deine Stadt und stößt auf ortsgebundene Missionen, zum Beispiel Story-Aufträge, Lauf-Missionen oder Erkundungen. Die Missionen startest du dort, wo sie passieren. Kleinere, abgeschlossene Modi wie „Lauschen“ und „Echo-Jagd“ aus dem Prototyp bleiben als Arcade- bzw. Trainingsbereich erhalten.

## 2. Säulen

1. **Deine Stadt ist die Map.** Es gibt keine erfundene Karte: Parks, Plätze, Brücken und Wege sind die Level.
2. **Hören statt Hinschauen.** Der Bildschirm dient nur zum Planen. Gespielt wird blind, mit 3D-Sound, Sprache und Taptic.
3. **Bewegung ist Gameplay.** Gehen, Joggen und Stehenbleiben sind die eigentlichen Spielaktionen, Fitness passiert nebenbei.
4. **Sicherheit vor Spannung.** Kein Inhalt lockt auf Straßen, in fremde Grundstücke oder in Hektik an gefährlichen Stellen.

## 3. Setting (Vorschlag)

**„Die Stadt hinter der Stadt.“** Unter der normalen Stadt liegt eine unsichtbare Schicht aus Signalen, Echos und Stimmen. Die meisten Menschen hören sie nicht, du schon. Fraktionen aus dieser Schicht kämpfen um Einfluss in den Stadtteilen und brauchen jemanden, der sich draußen frei bewegt: Kurier, Späher, Vermittler.

Warum das passt:
- Der Titel ergibt sich daraus („Unseen“).
- Alles darf künstlich und fremd klingen. Es gibt keine Polizei, Sirenen oder Autos, die mit echten Gefahren verwechselt werden können (siehe Spec, Abschnitt 4.3).
- Es trägt Story, Fraktionen und Spannung wie in GTA, ohne Gewalt oder Verfolgung über Straßen.
- Es funktioniert in jeder Stadt, weil die Schicht überall „darunter“ liegt.

Alternativen zur Diskussion: Agenten- bzw. Spionage-Setting oder Mystery/Horror light.

## 4. App-Struktur

| Bereich | Zweck | Bildschirm |
|---|---|---|
| **Stadt** (Hauptspiel) | offene Welt, Missionen, freies Streifen | Karte nur zum Planen, Start in den Pocket-Modus |
| **Arcade** | kurze Runden ohne Story: Lauschen, Echo-Jagd, später mehr | Start, Highscores |
| **Profil** | Fortschritt, Ruf, Kilometer, freigeschaltete Fähigkeiten | Übersicht |
| **Einstellungen** | Audio, Steuerung, Sicherheit, Datenschutz | – |
| *später:* **Werkstatt** | eigene Missionen bauen und teilen (Creator-Plattform aus der Spec) | Editor |

Eine typische Sitzung: App öffnen, auf der Karte sehen, welche Missionen in der Nähe sind, „Rausgehen“ antippen, iPhone in die Tasche stecken und den Rest nur noch hören.

## 5. Die offene Welt

### 5.1 Wie die Welt entsteht

- **Kartendaten aus OpenStreetMap**, vorab für die jeweilige Region geladen und offline nutzbar.
- Daraus werden **Zonen** berechnet:
  - **Spielzonen:** Parks, Fußwege, Plätze, Uferwege. Hier dürfen Missionen spawnen.
  - **Ruhezonen:** Straßen, Kreuzungen, Bahngleise, Baustellen. Hier gibt es keine Interaktion, nur leise Ambience, und Tempo-Missionen pausieren.
  - **Sperrzonen:** Privatgrundstücke, Schulen, Friedhöfe, Krankenhäuser, Gewässer. Hier spawnt nie etwas.
- Über die Zonen legt sich eine **Bezirksstruktur**: Jeder Stadtteil hat eine eigene Geräuschkulisse, eine dominante Fraktion und eigene Figuren.

### 5.2 Was zwischen den Missionen passiert („Streifen“)

- **Funk:** ein fiktiver Sender mit DJ-Figur, Gerüchten aus der Schicht und Hinweisen auf Missionen. Deine eigene Musik lässt sich auf Wunsch darunter mischen.
- **Signale in der Nähe:** Missionsstarts sind als leises, räumliches Motiv hörbar. Gehst du darauf zu, wird es deutlicher, und ein Druck auf den AirPod nimmt die Mission an.
- **Anrufe:** Figuren melden sich per „Anruf“ mit Auftrag, Story-Beat oder Warnung. Die Anrufe lassen sich jederzeit ablehnen.
- **Zufällige Begegnungen:** kurze Ereignisse von 30–90 Sekunden, etwa ein Echo, das man verfolgen kann, ein Fund oder ein Fremder mit einer Frage.

## 6. Missionen

### 6.1 Start

Missionen sind **ortsgebunden**. Es gibt drei Wege, eine zu starten:
1. **Hingehen:** Du läufst auf ein Signal in der Nähe zu und nimmst die Mission dort an.
2. **Auftrag:** Eine Figur ruft an und nennt einen Treffpunkt.
3. **Planen:** Du wählst auf der Karte eine Mission aus, und das Spiel führt dich per Audio-Kompass zum Startpunkt.

Vor dem Start nennt eine kurze Ansage Dauer, Strecke, Intensität (gehen oder joggen) und gegebenenfalls Hinweise zur Umgebung.

### 6.2 Missionstypen

| Typ | Ablauf | Bewegung |
|---|---|---|
| **Story** | handgeschriebene Kapitel mit Dialogen, Entscheidungen und festen Orten | gehen |
| **Kurier** | etwas von A nach B bringen, unterwegs Zwischenziele | joggen, Zeitfenster großzügig |
| **Signal folgen** | ein Echo bewegt sich vor dir her, du hältst Abstand (Tempo-Mission) | joggen, Intervall möglich |
| **Beschatten** | einer Stimme unauffällig folgen: nicht zu nah, nicht verlieren | gehen |
| **Späher** | in einem Gebiet versteckte Signale aufspüren (vgl. Echo-Jagd) | gehen |
| **Rätsel am Ort** | Hinweise kombinieren, die an echten Orten hängen (Brücke, Turm, Brunnen) | gehen, stehen |
| **Lauschposten** | stehen bleiben und Stimmen aus allen Richtungen orten (vgl. Lauschen) | stehen |
| **Tägliche** | eine kurze Mission pro Tag in deiner Nähe, für eine Serie | variabel |

### 6.3 Lauf-Missionen

Joggen ist ein Kernpfeiler und kein Nebenmodus:
- Vor dem Start wählst du Dauer (10, 20 oder 30 Minuten), Intensität und optional Intervalle. Die Mission passt Route und Takt daran an.
- Der Pacer aus der Spec ist Teil der Fiktion: Das verfolgte Signal oder der Takt des Funkgeräts gibt das Tempo vor.
- Tempo-Abschnitte liegen nur in durchgehenden Spielzonen, also Parks und Uferwegen. Vor jeder Ruhezone wird das Tempo zurückgenommen, und die Story pausiert so lange.
- Am Ende kommt die Auswertung: Strecke, Zeit, Intervalle, Ruf-Gewinn. Optional wird das Training in Apple Health gespeichert.

### 6.4 Ablauf einer Mission (Beispiel „Kurier“)

1. Anruf: „Ich brauch was von der alten Brücke. Schnell, bevor die anderen es mitkriegen.“
2. Der Audio-Kompass führt zur Brücke. Dort holst du das Paket per Druck auf den AirPod ab.
3. Ein Zielsignal am anderen Ende des Parks erscheint, außerdem ein Störsignal, dem du ausweichen musst.
4. Zwischenstopp: Kurzer Dialog mit Wahl (1× drücken = A, 2× = B), die Wahl beeinflusst den Ruf bei zwei Fraktionen.
5. Übergabe, Belohnung, ein Story-Beat im Funk.

## 7. Fortschritt

- **Ruf** pro Fraktion schaltet Missionen, Figuren und Story-Zweige frei.
- **Bezirke:** Wer in einem Stadtteil aktiv ist, bekommt dort mehr Einfluss und neue Inhalte.
- **Fähigkeiten statt Ausrüstung:** größere Sonar-Reichweite, ein Funkscanner (Missionen von weiter weg hören), ein „Echo-Gedächtnis“ (zuletzt gehörte Signale wiederholen).
- **Statistik:** Kilometer, Zeit draußen, Serien. Bewusst ohne Ranglisten nach Tempo, damit niemand rast.

## 8. Steuerung

Übernommen aus dem Prototyp und um Dialoge erweitert:

| Eingabe | Bedeutung |
|---|---|
| AirPod 1× | annehmen / Aktion / Antwort A |
| AirPod 2× | Sonar bzw. Kompass zum Ziel / Antwort B |
| AirPod 3× | Pause und Sicherheitsmenü |
| 2× aufs iPhone klopfen | Aktion (nur im Stehen) |
| Kopf drehen | orten, zielen, Richtung wählen |

Sprachsteuerung bleibt optional und ist für keine Aktion zwingend.

## 9. Sicherheit und Datenschutz

- Missionen spawnen nur in Spielzonen. Ruhe- und Sperrzonen werden aus den Kartendaten berechnet und können manuell nachgepflegt werden.
- Es gibt keine Klänge, die Sirenen, Hupen, Ampelsignalen oder Alarmen ähneln.
- Tempo und Zeitdruck gibt es nur in Parks und auf Wegen ohne Querverkehr. Nähert sich eine Ruhezone, pausiert die Mission automatisch.
- Eine Taste reicht für Pause. AirPods raus oder ein Anruf pausieren sofort.
- Draußen wird der Transparenzmodus empfohlen, die Lautstärke ist begrenzt.
- Es wird keine Route dauerhaft gespeichert. Gespeichert wird nur der Fortschritt, also welche Mission erledigt ist, nicht wo du gelaufen bist. Die optionale Health-Übergabe läuft auf dem Gerät.
- Nachts oder bei schlechtem GPS gibt es eingeschränkte Missionstypen (Lauschposten statt Tempo).

## 10. Technik

Die Basis steht bereits im Prototyp: Head-Tracking, 3D-Audio, Pocket-Steuerung, GPS-Welt, Safety-Pause. Neu dazu kommen:

1. **Missions-Format:** eine deklarative JSON-Beschreibung aus Orten (fest oder relativ), Emittern, Triggern (Nähe, Blickrichtung, Zeit, Tempo), Dialogen mit Auswahl und Zielen, dazu eine Zustandsmaschine. Dasselbe Format wird später zur Grundlage der Werkstatt (Spec, Abschnitt 9.2).
2. **Welt-Pipeline:** OSM-Extrakt pro Region, daraus Zonen und Spawn-Punkte, als Offline-Paket.
3. **Mission-Director:** wählt anhand von Position, Zonen, Tageszeit und Fortschritt passende Missionen aus und platziert prozedurale Missionen auf sicheren Wegen.
4. **Speicherstand:** lokal, mit Sync später optional.
5. **Story-Audio:** Hauptfiguren mit echten Sprecher-Aufnahmen, Nebenfiguren und Funk-Füller per TTS.
6. **Backend** erst ab Community-Features: Missions-Katalog, Werkstatt, Moderation.

## 11. Roadmap

| Meilenstein | Inhalt | Ziel |
|---|---|---|
| **M1 · Missions-Engine** | JSON-Format, Director, 3 handgebaute Missionen in einem Park | Missionen fühlen sich gut an |
| **M2 · Laufen** | Lauf-Missionen, Pacer, Intervall-Setup, Auswertung, Health | Joggen macht Bock |
| **M3 · Welt** | OSM-Pipeline, Zonen, prozedurale Nebenmissionen, Funk | spielt sich überall |
| **M4 · Story Akt 1** | Fraktionen, Ruf, ein Bezirk komplett, Sprecher | erste echte Kampagne |
| **M5 · Werkstatt** | Editor, Teilen, Moderation | Community-Inhalte |

Arcade (Lauschen, Echo-Jagd) läuft parallel weiter und dient als Testfeld für neue Mechaniken.

## 12. Offene Fragen

- Setting final: „Stadt hinter der Stadt“, Agenten oder Mystery?
- Handgebaute Story nur für ausgewählte Städte oder Story-Kapitel, die sich generisch an beliebige Parks anpassen?
- Sprecher: deutsch zuerst, englisch später?
- Monetarisierung: Story-Akte kaufen, Abo oder einmalig?
- Wie viel Karte zeigt die App? Nur Missionsmarker oder gar nichts („blind mode“) als Option?
