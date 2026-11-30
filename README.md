# UNSEEN – Audio-AR Prototyp

iPhone in die Hosentasche, AirPods rein, spielen. Native iOS-App (Swift/SwiftUI), keine Assets, alle Sounds werden prozedural erzeugt.

Der Prototyp deckt Phase 0/1 aus dem Konzept ab: head-getrackter 3D-Sound, blinde Steuerung aus der Tasche, Safety-Pause, relative Outdoor-Welt mit groben GPS-Triggern. Multiplayer, Fitness-Pacer, RoomPlan und der Creator-Teil sind bewusst noch draußen.

## Starten

Voraussetzungen: Mac mit Xcode 26+, iPhone mit iOS 26+ (UI nutzt Liquid Glass), AirPods mit Head-Tracking (AirPods Pro, AirPods 3/4, AirPods Max; Beats Fit Pro geht meist auch).

1. `Unseen.xcodeproj` öffnen
2. Target **Unseen** › Signing & Capabilities › Team auswählen (ggf. Bundle-ID `dev.unseen.prototype` auf was Eigenes ändern)
3. iPhone anstecken, Run
4. Beim ersten Start Zugriff auf Bewegung erlauben, Standort wird erst bei der Echo-Jagd abgefragt

Falls das Projekt nicht aufgeht: `brew install xcodegen && xcodegen` im Repo-Root erzeugt es aus `project.yml` neu.

Wichtig: Wenn im Kontrollzentrum (Lautstärke lange drücken) „Stereo räumlich“ an ist, für diese App ausschalten. Die App rendert den 3D-Sound selbst, sonst wird doppelt räumlich gerechnet.

## Spielmodi

**Spazieren** (draußen, Hauptmodus)
Dauer einstellen (z. B. 20 min), UNSEEN baut über Apples Fußgänger-Routing (MapKit, kein API-Key) eine Runde ab deinem Standort und wieder zurück. Vorschau auf der Karte, „Neue Runde“ würfelt eine andere Richtung. Führung wahlweise:
- Stimme: Abzweigungen werden angesagt, falsch gelaufen = „Du bist vom Weg abgekommen, der Weg ist links von dir, etwa 30 Meter“ bzw. „Falsche Richtung, dreh bitte um“
- Klänge: ein weicher Leit-Klang kommt immer ~25 m voraus aus der Wegrichtung. Bist du falsch, wird daraus ein dumpfer, weicher Fehlerton – räumlich aus der Richtung, wo der Weg liegt (läufst du verkehrt herum: von hinten). Wieder richtig = wieder der normale Klang
- Beides
1× drücken sagt Restzeit und nächste Abzweigung. Simulation läuft die Runde virtuell ab, mit „Abweichen“ und „Umdrehen“ zum Testen der Fehlerführung.

**Lauschen** (drinnen, im Stehen oder Sitzen, kein GPS)
Ein Irrlicht – helles Glitzer-Klimpern – schwirrt irgendwo um dich. Kopf drehen, bis es genau vor dir klingt, dann einmal auf den AirPod drücken. Ein leiser Ticker (plus Taptic) wird schneller, je näher du dran bist. Das tiefe Fauchen ist ein Schatten: nicht fangen, vorbeiziehen lassen, sonst kostet es ein Leben. Ab Level 3 bewegen sich die Irrlichter.

**Echo-Jagd** (draußen, gehend)
Fünf Echos (Glockentöne, jedes eine eigene Tonhöhe) werden 25–60 m um dich verteilt. Hingehen, wo sie klingen; je näher, desto schneller pingen sie. Innerhalb von ca. 9 m wird eingesammelt. Für drinnen gibts einen Simulationsmodus: Auf dem Screen „Gehen“ tippen, dann läufst du virtuell in Blickrichtung.

**Richtungstest**
Spielt ein Irrlicht fest 90° rechts. Kopf nach rechts drehen, dann muss es nach vorne wandern. Wandert es nach hinten: Einstellungen › „Richtung umkehren“.

## Steuerung aus der Tasche

| Eingabe | Lauschen | Echo-Jagd |
|---|---|---|
| AirPod 1× drücken | fangen | Sonar + Ansage zum nächsten Echo |
| AirPod 2× drücken | Blick zentrieren | neu ausrichten (geradeaus gehen) |
| AirPod 3× drücken | Pause | Pause |
| 2× aufs iPhone klopfen | fangen | Sonar (nur im Stehen) |

In der Pause: 1× drücken = weiter. Werden die AirPods getrennt oder kommt ein Anruf, pausiert das Spiel sofort.

Beim Spielstart bleibt der Bildschirm an, bis er verdeckt wird. In der Tasche schaltet der Näherungssensor das Display aus, die App bleibt aber aktiv: Haptik und Klopfen funktionieren weiter, und Berührungen durch den Stoff werden ignoriert. Beenden geht nur über langes Drücken auf dem Screen, damit es in der Tasche nicht aus Versehen passiert.

## Wie es funktioniert

```
AirPods (CMHeadphoneMotionManager) ─┐
                                     ├─> PoseStore (Kopf-Yaw + Offset = Blickrichtung) ─> AVAudioEnvironmentNode (HRTF)
GPS (CoreLocation) ─> ENU-Ebene ─────┘          ^                                          ^
                                                 │ Kompass / GPS-Kurs richten aus          │
AirPod-Tasten (MPRemoteCommandCenter) ─┐         │                                         │
Klopfen (CMMotionManager) ─────────────┴─> GameSession ─> ListenGame / HuntGame ─> Voices, Cues, Sprache, Taptic
```

- **Kopf**: Die Yaw der AirPods hat einen beliebigen Nullpunkt und driftet. Die Blickrichtung ist `offset − yaw`. Der Offset kommt aus Zentrieren (Lauschen), Kompass-Kalibrierung (iPhone flach halten, geradeaus schauen) oder aus dem GPS-Kurs beim Geradeausgehen. Während des Gehens wird er langsam am Kurs nachgezogen. Ohne AirPods-Daten nimmt die Echo-Jagd den GPS-Kurs als Blickrichtung.
- **Audio**: `AVAudioEngine` + `AVAudioEnvironmentNode` mit `HRTFHQ`, fester Pool von 10 Mono-Voices. Draußen wird die Welt für den Klang skaliert (60 m ≈ 9 m), sonst wären weit entfernte Echos unhörbar. GPS-Sprünge werden weich eingeblendet. Sprache duckt die Spielwelt.
- **Tasten**: Die App ist eine nicht mixbare `.playback`-Session und dadurch die Now-Playing-App. Die AirPod-Presses kommen als Play/Pause, Next und Previous an. Das ist der offizielle Weg, Hardware-Tasten werden nicht abgefangen.
- **Klopfen**: Ruck-Detektor auf `userAcceleration` bei 100 Hz, zwei kurze Spitzen im Abstand von 0,1–0,55 s.
- **Datenschutz**: Es wird keine Route gespeichert, nur der Startpunkt im RAM. Am Session-Ende wird die Ortung sofort gestoppt.

## Code

```
Unseen/
  App/UnseenApp.swift          Einstieg
  Core/Geo.swift               ENU, Winkel, Richtungsansagen   (rein, getestet)
  Core/HeadingFusion.swift     Yaw → Blickrichtung, Kurs-Ausrichtung  (rein, getestet)
  Core/KnockDetector.swift     Doppelklopfen  (rein, getestet)
  Core/PoseStore.swift         threadsicherer Kopf-/Positionszustand
  Core/HeadTracker.swift       AirPods-Motion
  Core/LocationTracker.swift   GPS + Kompass
  Core/PocketController.swift  AirPod-Tasten, Now Playing, Klopfen
  Core/AppSettings.swift       Einstellungen
  Audio/SpatialAudioEngine.swift  3D-Audio-Schicht (PHASE könnte hier später dahinter)
  Audio/SoundBank.swift        prozedurale Sounds
  Audio/Announcer.swift        Sprachansagen (de-DE)
  Audio/Haptics.swift          Taptic-Vokabular
  Game/AppModel.swift          verdrahtet alles
  Game/GameSession.swift       Loop, Pause, Safety, Pocket-Modus
  Game/ListenGame.swift        Modus „Lauschen“
  Game/HuntGame.swift          Modus „Echo-Jagd“
  UI/…                         Home, Spiel-Screen, Einstellungen, Kompass
UnseenTests/                   Unit-Tests für Geo, Fusion, Klopfen
```

## Bekannte Grenzen / ehrlich gesagt

- Der Code wurde ohne Xcode geschrieben (Linux-Umgebung) und ist noch nicht kompiliert. Rechne beim ersten Build mit ein, zwei Kleinigkeiten.
- Die Yaw-Richtung der AirPods ist nicht überall gleich dokumentiert, deshalb gibt es den Richtungstest und den Umkehr-Schalter.
- Remote-Commands kommen nur an, solange UNSEEN die Now-Playing-App ist. Startest du nebenbei Musik, sind die Tasten weg.
- Wird das iPhone aktiv gesperrt (Seitentaste), laufen Audio und GPS im Hintergrund weiter, Taptic aber nicht. Head-Tracking im Hintergrund hängt von der iOS-Version ab.
- Die Echos werden blind um dich verteilt und können in Hecken, Teichen oder auf Straßen landen. Dafür gibt es „Neu verteilen“. Nur auf offenen, sicheren Flächen spielen.
- Die Klopf-Schwelle ist geschätzt und muss am Gerät feinjustiert werden (Einstellungen › Klopf-Empfindlichkeit).

## Nächste Schritte

1. Auf echter Hardware validieren: Yaw-Vorzeichen, Latenz, Klopfschwelle, Remote-Commands mit verschiedenen AirPods
2. PHASE gegen AVAudioEngine vergleichen (Verdeckung, Okklusion, Raumklang)
3. Geschriebenes Szenario statt Zufallsplatzierung: kleines deklaratives Format für Emitter/Trigger/Dialog (Vorstufe zum Creator-Schema)
4. Fitness-Pacer als dritten Modus (Kadenz-Cues über CMPedometer)
