# NotchIsland — architektura

Wyspa to jedno okno (`NotchPanel`) nad notchem. Moduły zgłaszają **aktywności**, a `IslandViewModel` wybiera tę o najwyższym priorytecie i pokazuje jej widoki obok notcha. Kontekst i plan: [PLAN.md](PLAN.md). Zasady kodu: [CLAUDE.md](../CLAUDE.md).

```text
Serwis (API systemu) → Moduł (IslandModule) → ActivityUpdate → IslandViewModel (ActivityQueue) → IslandView
```

## Warstwy

| Folder | Co tu jest |
| --- | --- |
| `App/` | `NotchIslandApp` (menu w pasku menu, okno Ustawień), `AppDelegate` (start okna wyspy) |
| `Window/` | `NotchPanel` (panel nad paskiem menu), `NotchGeometry` (położenie notcha albo pigułki 200×32), `NotchWindowController` (pozycja, przepuszczanie kliknięć, hover), `MouseTracker` |
| `Island/` | `IslandShape`, `IslandView`, `IslandViewModel`, `IslandMetrics`, `Activity`, `ActivityQueue` |
| `Modules/` | `IslandModule.swift` (protokół + `ActivityChannel`), `ModuleRegistry.swift`, foldery modułów |
| `Services/` | Serwisy systemowe: protokół + implementacja + mock |
| `Settings/` | `SettingsStore` (ustawienia w `UserDefaults`), `SettingsView` (okno z zakładkami) |

### Stany wyspy

- **collapsed**: czarny kształt notcha. Nie ma żadnej aktywności.
- **compact**: jest aktywność. Notch poszerza się z każdej strony o `compactWidth(for:)` modułu (domyślnie `IslandMetrics.compactSideWidth`, czyli 40 pt; np. Bateria przy ładowaniu ma 92 pt na napis „Ładowanie”), a po bokach pokazuje `compactLeading` i `compactTrailing`. Odstępy od krawędzi ustawia moduł.
- **expanded**: wyspa rozwija się po najechaniu kursorem (domyślnie 150 ms) i zwija od razu po zjechaniu. Jak w Dynamic Island pokazuje tylko to, co jest używane, bez zakładek: `expandedView()` modułu bieżącej aktywności, a gdy aktywność już minęła, modułu ostatniej. Jeśli żaden moduł nie miał aktywności, hover nie rozwija wyspy.

- **alert**: krótka aktywność, dla której moduł zwraca `presentsExpanded(_:) == true`, wysuwa się od razu (bez najechania) jako mała karta pod notchem w rozmiarze `expandedSize`, jak alerty Dynamic Island („AirPods połączone”). Tak pokazują się uruchomienie aplikacji, słuchawki i schowek. Gdy aktywność wygasa, karta zwija się bez odbicia.

Wygląd: tło zawsze czarne, tekst biały, kolor tylko jako akcent (np. wizualizer w kolorze okładki). Treść wchodzi z rozmycia i lekkiego powiększenia (`AnyTransition.islandContent`), wyspa animuje się sprężyną z lekkim odbiciem (`IslandViewModel.animation`). Przyciski na wyspie używają `.buttonStyle(.island(size:))`: duży obszar kliknięcia, podświetlenie pod kursorem, sprężyste wciśnięcie. Akcja, której wynik przychodzi z opóźnieniem (np. pauza w odtwarzaczu), powinna od razu zmienić stan w module, jak `MusicModule.pendingState`.

Panel leży w stałej przestrzeni SkyLight nad biurkami (`Window/IslandSpace.swift`), więc nie odjeżdża z pulpitem przy przełączaniu biurek. Na biurku aplikacji pełnoekranowej (film, YouTube, Netflix) wyspa znika (ustawienie „Ukrywaj na pełnym ekranie”), z wyjątkiem paska głośności i jasności.

Kliknięcia przechodzą do aplikacji pod spodem, dopóki kursor nie jest nad kształtem wyspy. Kontroler przełącza wtedy `ignoresMouseEvents`.

### Wybór aktywności (`ActivityQueue`)

1. Wyższy `ActivityPriority`: `.highest` (HUD) > `.high` (alerty) > `.medium` (muzyka, spotkanie) > `.low` (timer, półka).
2. Przy tym samym priorytecie aktywność czasowa (`.timed`) przed ciągłą (`.continuous`), czyli krótkie przerywają ciągłe.
3. Moduł wyżej na liście w Ustawieniach → Moduły (`SettingsStore.modulePriority`).
4. Nowsza.

Aktywność czasowa znika sama, a jej ponowne zgłoszenie z tym samym kluczem liczy czas od nowa. Wtedy wraca ciągła aktywność o najwyższym priorytecie. View model trzyma tylko jeden timer, do najbliższego wygaśnięcia, i nie ma go wcale, gdy aktywności czasowych brak.

## Ustawienia (`Settings/SettingsStore.swift`)

`SettingsStore.shared` (`@Observable`, zapis w `UserDefaults`) jest jedynym miejscem, z którego wyspa i moduły czytają ustawienia. Moduł nie sięga do `UserDefaults` sam.

- **Moduły:** `IslandViewModel.setModules` rejestruje moduły w store. Kolejność z listy (przeciąganie) wyznacza priorytet przy remisie aktywności. Wyłączenie modułu działa od razu: view model obserwuje store, woła `stop()` i usuwa aktywności modułu. Ponowne włączenie woła `start()`.
- **Ogólne:** opóźnienie hovera (0–600 ms) oraz ukrywanie pigułki na ekranach bez notcha (`NotchWindowController`). Start przy logowaniu (`LaunchAtLogin`, `SMAppService.mainApp`) bierze stan z systemu, nie z `UserDefaults`.
- **Muzyka:** `nowPlayingSourceMode`; `FallbackNowPlayingProvider` przełącza się po zmianie od razu.
- **Nowe ustawienie modułu:** dodaj właściwość w `SettingsStore` (z `didSet` zapisującym do `defaults`) i kontrolkę w `SettingsView`. W testach używaj `SettingsStore(defaults:)` z osobnym `UserDefaults`.

## Przeciąganie plików na wyspę (Półka)

1. **Rozpoznanie przeciągania:** `FileDragMonitor` (`Window/`) słucha globalnie `leftMouseDown/Dragged/Up` i porównuje licznik zmian schowka `.drag`. Za przeciąganie plików uznaje tylko taki ruch, w którym schowek zmienił się podczas tego kliknięcia i zawiera typ przyjmowany przez moduł. Stara zawartość schowka się nie liczy.
2. **Strefa upuszczania:** gdy kursor z plikiem podjedzie do notcha (±80×50 pt), `NotchWindowController` przestaje przepuszczać kliknięcia, a `IslandViewModel.setFileDragNear(true)` rozwija wyspę na module z protokołem `IslandFileDropTarget`. Po oddaleniu się (z marginesem 24 pt) albo po puszczeniu przycisku wyspa wraca.
3. **Upuszczenie:** `IslandHostingView` przyjmuje je tylko nad kształtem wyspy i przekazuje schowek do `IslandFileDropTarget.acceptDrop(from:)`.
4. **Półka:** `ShelfDropReader` czyta schowek w tej kolejności: adresy plików, potem file promises (np. obraz z Safari), potem sam obraz zapisany jako PNG. `ShelfStore` trzyma bookmarki (security-scoped, gdy system pozwala, inaczej zwykłe) w `~/Library/Application Support/NotchIsland/Shelf/shelf.json`, a pliki utworzone przez półkę w `Shelf/Files/`. Usunięcie z półki kasuje tylko te własne kopie.

## Muzyka: skąd biorą się dane

`FallbackNowPlayingProvider` (`Services/NowPlaying/`) to provider, którego używa moduł Muzyka. Implementuje `NowPlayingProvider`, tak jak oba źródła pod spodem:

| Źródło | Co widzi | Jak działa |
| --- | --- | --- |
| `MediaRemoteAdapterProvider` | Każdą aplikację, także Safari i Chrome | `/usr/bin/perl mediaremote-adapter.pl <framework> stream`. Linie JSON (pełny stan, potem diffy) składa `MediaRemoteAdapterParser`. Po awarii restart z backoffem 0,5 s → 30 s. Sterowanie: `send 2/4/5`, `seek <µs>` |
| `AppleScriptNowPlayingProvider` | Spotify i Muzyka | AppleScript tylko do działającego procesu. Odpytywanie co 1 s, wyłącznie gdy coś gra |

Reguła przełączania w trybie „Automatycznie”: jeśli adapter nie przyśle żadnej linii w ciągu 5 s albo padnie 3 razy z rzędu, przełączamy się na AppleScript i logujemy powód (`log stream --predicate 'subsystem == "com.notchisland.NotchIsland"'`). Ustawienie „Tylko AppleScript” (Ustawienia → Muzyka, klucz `nowPlayingSourceMode`) działa od razu.

`Vendor/mediaremote-adapter` to submoduł git. Klonuj z `--recursive` albo uruchom `git submodule update --init`, a w CI użyj `actions/checkout` z `submodules: true`. Target `MediaRemoteAdapter` w `project.yml` buduje framework ze źródeł (bez CMake). Framework jest osadzony w `Contents/Frameworks`, ale **nie** linkowany, a skrypt leży w `Contents/Resources`. Gdy którejś części brakuje, provider zgłasza `.unavailable` i od razu działa AppleScript.

## Klawisze głośności i jasności (`Services/MediaKeys/`)

`SystemMediaKeyService.shared` (protokół `MediaKeyServicing`, atrapa `MockMediaKeyService`) przechwytuje klawisze specjalne przez `CGEventTap` (sesja, NX_SYSDEFINED, subtype 8).

- **Start i stop:** moduł HUD wywołuje `start()` przy włączeniu i `stop()` przy wyłączeniu. Bez `start()` tapa nie ma, a wszystkie klawisze obsługuje system.
- **Pierwszy `start()` bez uprawnienia Dostępności:** pokazuje okno z instrukcją. Nadanie uprawnienia wykrywa bez restartu (powiadomienie systemowe, a w zapasie sprawdzanie co 1 s, tylko podczas oczekiwania).
- **Zdarzenia dla HUD:** `events()` daje każdemu subskrybentowi własny `AsyncStream<HUDEvent>`, czyli `.volume(level:isMuted:)` albo `.brightness(level:)`. Wartości są w skali 0…1.
- **Kiedy zdarzenie jest zjadane** (rozstrzyga `MediaKeyHandler`): tylko gdy umiemy zmienić wartość sami. Urządzenie bez regulacji głośności (np. HDMI) albo brak DisplayServices oznacza, że zdarzenie idzie do systemu. Przy jasności HUD dostaje wtedy wartość odczytaną 150 ms po zmianie systemowej.
- **Kroki:** 1/16 skali, z Shift+Option 1/64, z przyciąganiem do siatki (`LevelStep`). Głośniej przy wyciszeniu najpierw wyłącza wyciszenie.
- **Kontrolery:** `CoreAudioVolumeController` obsługuje `VirtualMainVolume` i `Mute` domyślnego wyjścia oraz śledzi zmianę urządzenia. `DisplayServicesBrightnessController` używa prywatnego frameworka ładowanego przez `dlopen` i działa tylko na wbudowanym ekranie.
- **Uprawnienia przy buildach:** buildy podpisane ad-hoc tracą uprawnienie Dostępności po każdej zmianie binarki. Do pracy nad HUD podpisuj certyfikatem „Apple Development” (zob. `project.yml`).

## Jak dodać nowy moduł

Przykład: moduł `Battery`. Pełny działający wzór to `Modules/Demo/DemoModule.swift`.

1. **Serwis** (jeśli moduł czyta dane z systemu): `Services/Power/` z protokołem `PowerService`, implementacją i mockiem do testów oraz podglądów. Nie zaczynaj nasłuchu w `init`, tylko w `start()`.

2. **Moduł**: `Modules/Battery/BatteryModule.swift`.

   ```swift
   import SwiftUI

   @MainActor
   @Observable
   final class BatteryModule: IslandModule {
       let id = "battery"            // unikalny, stały
       let name = "Bateria"
       let systemImage = "battery.100percent"
       // Włączenie i kolejność ustawia użytkownik (SettingsStore), nie moduł.

       @ObservationIgnored private let activities = ActivityChannel(moduleID: "battery")
       var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

       private let service: any PowerService
       init(service: any PowerService = SystemPowerService()) { self.service = service }

       func start() {
           // uruchom serwis, a przy zdarzeniu zgłoś aktywność:
           // activities.show("charging", priority: .high, lifetime: .timed(.seconds(3)))
       }

       func stop() {
           // zatrzymaj serwis i timery; aktywności modułu view model usuwa sam
       }

       func compactLeading(for activity: Activity) -> some View {
           Image(systemName: "battery.100percent.bolt").foregroundStyle(.green)
       }

       func compactTrailing(for activity: Activity) -> some View {
           Text("80%").font(.caption2).foregroundStyle(.white)
       }

       func expandedView() -> some View {
           BatteryExpandedView(module: self)
       }
   }
   ```

   - `activity.key` mówi, którą aktywność rysujesz (np. `"charging"` albo `"lowBattery"`).
   - Ciągłą aktywność kończysz przez `activities.end("key")`, a wszystkie naraz przez `activities.endAll()`.
   - Pola compact mają szerokość `IslandMetrics.compactSideWidth` i wysokość notcha. Widok expanded dostaje obszar pod notchem z gotowymi marginesami.
   - Wyspa jest zawsze czarna: widoki compact i expanded działają w `colorScheme` `.dark`, więc `.primary` jest jasne.
   - Dodaj `#Preview` dla widoków z mockiem serwisu.

3. **Rejestracja**: jedna linia w `Modules/ModuleRegistry.swift`:

   ```swift
   modules.append(BatteryModule())
   ```

4. **Uprawnienia**: zadeklaruj je w module, np. `let permissions: [AppPermission] = [.calendars, .reminders]`. Taki moduł startuje wyłączony. Gdy użytkownik go włączy w Ustawieniach → Moduły, pojawia się wyjaśnienie (`AppPermission.explanation`), potem systemowe pytanie, a na końcu `start()`. Stan zgód jest widoczny przy module.
   - Klucze `NS…UsageDescription` dodaje się w `project.yml` (`targets.NotchIsland.info.properties`), nie w `Info.plist`. Bez klucza status to `.unavailable` i o zgodę nie pytamy, bo EventKit zamknąłby aplikację.
   - W `start()` nie proś o zgodę drugi raz. Jeśli jej brakuje, moduł ma działać w ograniczonym zakresie albo nic nie pokazywać.
   - Moduł działający też bez zgody (np. Muzyka, gdzie AppleScript jest tylko zapasem) ustawia `isEnabledByDefault = true`.
   - Oczekiwane deklaracje: HUD `[.accessibility]`, Kalendarz `[.calendars, .reminders]`, Pogoda `[.location]` (tylko gdy nie wpisano miasta).

5. **Projekt i weryfikacja**:

   ```sh
   xcodegen generate
   xcodebuild -scheme NotchIsland -configuration Debug build
   xcodebuild -scheme NotchIsland test
   ```

   Testy piszemy w Swift Testing (`import Testing`, `@testable import NotchIsland`) w `NotchIslandTests/`. Logikę modułu (progi, wybór zdarzeń) testuj na mocku serwisu.

### Czego nie zmieniać w zadaniu modułu

`IslandModule.swift`, `IslandViewModel.swift`, `ActivityQueue.swift` i pliki innych modułów należą do wspólnego API. Jeśli potrzebujesz w nich zmiany, opisz ją w PR.
