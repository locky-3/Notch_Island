# NotchIsland — plan projektu

Dec 3, 2026 · @locky

## Cel i zakres

NotchIsland to natywna aplikacja macOS, która zamienia notch MacBooka Pro w interaktywną wyspę z 8 modułami. Powstaje w 3 etapach (MVP → v0.2 → v0.3) i trafia jako open source na GitHub.

| Decyzja | Wybór |
| --- | --- |
| System | macOS 15+, Apple Silicon. Na ekranie bez notcha pokazujemy wirtualną „pigułkę” u góry |
| Język i UI | Swift 6, SwiftUI w oknie AppKit (`NSPanel`) |
| Tryb aplikacji | Agent w pasku menu (`LSUIElement`), bez ikony w Docku |
| Projekt Xcode | Generowany przez XcodeGen z `project.yml`. Agenci nie edytują `.pbxproj` |
| Źródło muzyki | mediaremote-adapter, a gdy zawiedzie: AppleScript (Spotify, Apple Music) |
| Pogoda | Open-Meteo: darmowe, bez klucza API |
| Sandbox | Bez App Sandbox (event tap, AppleScript). Dystrybucja tylko poza Mac App Store |
| Licencja i wydanie | MIT, GitHub Releases (.dmg), bez notaryzacji |

| Moduł | Compact (obok notcha) | Expanded (rozwinięta wyspa) | Etap |
| --- | --- | --- | --- |
| Muzyka | Mini okładka + animowane słupki | Okładka, tytuł, wykonawca, play/pause/next/prev, pasek postępu z przewijaniem | MVP |
| Bateria | Ikona + % przez 3 s po podłączeniu ładowarki | Stan, czas do pełna, źródło zasilania | MVP |
| HUD głośności/jasności | Pasek zamiast systemowego okienka | — | v0.2 |
| Kalendarz | „Za 10 min: Spotkanie” | Dzisiejsze wydarzenia + przypomnienia | v0.2 |
| Timer/Pomodoro | Odliczanie | Start/pauza, presety 25/5 i własne | v0.2 |
| Półka na pliki | Licznik plików | Lista plików, przeciąganie na zewnątrz, AirDrop | v0.3 |
| Monitor systemu | CPU % | CPU, RAM, sieć wysyłanie/pobieranie | v0.3 |
| Pogoda | Temperatura + ikona | Prognoza na najbliższe godziny | v0.3 |

## Architektura

Wyspa to jedno okno nad notchem. Moduły zgłaszają aktywności, a view model wybiera tę o najwyższym priorytecie i pokazuje ją obok notcha.

&#91;embedded content: architektura NotchIsland · 5 warstw\]

Dane płyną od dołu do góry. Serwis czyta API systemu, moduł zamienia dane na aktywność, a view model decyduje, co widać.

### Stany wyspy

- **collapsed**: czarny kształt notcha, nic się nie dzieje
- **compact**: notch poszerza się na boki, z lewej i prawej strony pokazuje aktywność (np. okładka + słupki)
- **expanded**: rozwija się po najechaniu kursorem i pokazuje pełny widok modułu. Gdy aktywnych jest kilka modułów, u góry są zakładki

### Priorytety aktywności (od najwyższego)

1. HUD głośności i jasności (1,5 s)
2. Koniec timera, podłączenie ładowarki, niski stan baterii, alert CPU (3–5 s)
3. Spotkanie za 10 minut lub mniej
4. Zmiana utworu (2 s), potem ciągła aktywność muzyki
5. Trwający timer, licznik półki

Krótkie aktywności przerywają ciągłe. Gdy znikną, wraca ciągła aktywność o najwyższym priorytecie.

## Struktura repozytorium i pliki dla agentów

Każdy moduł ma własny folder. Dzięki temu Codex i Claude Code pracują równolegle i nie ruszają tych samych plików. Projekt Xcode generuje XcodeGen, więc nowy plik w folderze trafia do builda automatycznie.

```text
NotchIsland/
├── project.yml                  # XcodeGen; .xcodeproj jest w .gitignore
├── CLAUDE.md                    # zasady dla Claude Code
├── AGENTS.md                    # te same zasady dla Codexa
├── NotchIsland/
│   ├── App/                     # NotchIslandApp, AppDelegate, MenuBarController
│   ├── Window/                  # NotchPanel, NotchWindowController, NotchGeometry
│   ├── Island/                  # IslandView, IslandShape, IslandViewModel, Activity
│   ├── Modules/
│   │   ├── IslandModule.swift   # protokół — zmienia go tylko Claude Code
│   │   ├── ModuleRegistry.swift # lista modułów (1 linia na moduł)
│   │   ├── Music/  Battery/  HUD/  Calendar/
│   │   └── Timer/  Shelf/  SystemMonitor/  Weather/
│   ├── Services/                # NowPlaying/, Power/, MediaKeys/, Calendar/, Stats/, Weather/
│   ├── Settings/                # SettingsView, SettingsStore
│   └── Resources/               # Assets, Info.plist, entitlements, mediaremote-adapter
├── NotchIslandTests/
├── Vendor/mediaremote-adapter/  # git submodule
├── scripts/                     # build-release.sh, make-dmg.sh
├── docs/                        # PLAN.md (ten dokument), screenshoty, GIF-y
└── .github/workflows/           # build.yml, release.yml
```

Treść `CLAUDE.md` i `AGENTS.md` (identyczna; `AGENTS.md` może być symlinkiem):

```markdown
# NotchIsland — zasady dla agentów

- Swift 6, strict concurrency. Kod UI zawsze @MainActor. Stan przez @Observable.
- macOS 15+. Bez zewnętrznych zależności bez zgody (wyjątek: mediaremote-adapter).
- Projekt: XcodeGen. Po dodaniu plików: `xcodegen generate`. Nigdy nie edytuj .pbxproj.
- Build: `xcodebuild -scheme NotchIsland -configuration Debug build`
- Testy: `xcodebuild -scheme NotchIsland test`
- Każdy moduł żyje w Modules/<Nazwa>/ i implementuje IslandModule.
- Serwis systemowy = protokół + implementacja + mock do testów i podglądów.
- Nie zmieniaj IslandModule.swift, IslandViewModel.swift ani plików innego modułu.
  Potrzebujesz zmiany wspólnego API → opisz ją w PR zamiast ją robić.
- Uprawnienia (Dostępność, Kalendarz, Automatyzacja, Lokalizacja) proś dopiero,
  gdy użytkownik włączy moduł.
- Polling nie częściej niż co 1 s. Gdy wyspa jest zwinięta, zatrzymuj zbędne timery.
- Commity: Conventional Commits (feat(music): ..., fix(window): ...).
- Przed zakończeniem: build bez warningów + przechodzące testy.
```

Codex odpalaj lokalnie na Macu (Codex CLI albo rozszerzenie w IDE). Zadania Codexa w chmurze działają na Linuksie bez Xcode, więc nie zbudują aplikacji na macOS.

## Podział pracy: Codex vs Claude Code

Claude Code buduje fundamenty i trudne integracje z systemem. Codex robi odizolowane moduły na gotowym protokole, testy, CI i dokumentację. Ty testujesz na Macu i scalasz PR-y.

| Obszar | Claude Code | Codex |
| --- | --- | --- |
| Szkielet, okno nad notchem, animacje | ✔ |  |
| Protokół modułów, view model, priorytety | ✔ |  |
| Ryzykowne API: MediaRemote, CGEventTap, drag & drop w NSPanel | ✔ |  |
| Moduły z jasnym API: bateria, kalendarz, timer, monitor, pogoda |  | ✔ |
| UI modułów według wzorca z modułu Muzyka |  | ✔ |
| Testy jednostkowe, CI, skrypty release, README |  | ✔ |
| Review PR-ów drugiego agenta | ✔ (PR-y Codexa) | ✔ (PR-y Claude Code, `/review`) |

Workflow dla każdego zadania:

1. Utwórz osobną gałąź i worktree, żeby agenci nie wchodzili sobie w drogę: `git worktree add ../ni-battery -b feat/battery`.
2. Otwórz agenta w tym folderze i wklej prompt z tabeli etapu.
3. Agent kończy zadanie buildem bez warningów i testami. Potem robi commit i otwiera PR (`gh pr create`).
4. Drugi agent robi review PR-a. Ty uruchamiasz aplikację i sprawdzasz efekt wizualny.
5. Scalasz do `main`, usuwasz worktree (`git worktree remove ../ni-battery`).

Zasady równoległości:

- Wspólne pliki (`IslandModule.swift`, `IslandViewModel.swift`, `project.yml`) zmienia tylko Claude Code, na `main`, przed rozdaniem zadań.
- Rejestracja modułu to 1 linia w `ModuleRegistry.swift`. Ewentualny konflikt przy merge rozwiązujesz w 10 sekund.
- Naraz maksymalnie 2–3 gałęzie: jedna Claude Code, 1–2 Codexa.

## Etap 1 — MVP: szkielet, muzyka, bateria

Po MVP wyspa siedzi nad notchem, rozwija się po najechaniu, pokazuje i steruje muzyką oraz reaguje na podłączenie ładowarki. Zadania 1.1–1.4 robi Claude Code po kolei. Dopiero potem 1.5–1.9 idą równolegle.

| # | Zadanie | Agent | Zależy od | Gotowe, gdy |
| --- | --- | --- | --- | --- |
| 1.1 | Projekt XcodeGen, agent w pasku menu, CLAUDE.md/AGENTS.md | Claude Code | — | Aplikacja startuje bez ikony w Docku, ma menu „Zakończ” |
| 1.2 | NotchPanel + NotchGeometry | Claude Code | 1.1 | Czarny kształt idealnie zakrywa notch; działa po zmianie monitora |
| 1.3 | IslandShape, IslandView, stany i animacje | Claude Code | 1.2 | Hover rozwija wyspę sprężynowo, zjazd kursora ją zwija |
| 1.4 | Protokół IslandModule, ModuleRegistry, kolejka aktywności | Claude Code | 1.3 | Moduł-atrapa pokazuje się w compact i expanded |
| 1.5 | AppleScriptNowPlayingProvider (Spotify, Music) | Codex | 1.4 | Testy z mockiem przechodzą; nie uruchamia Spotify, jeśli jest zamknięty |
| 1.6 | MediaRemoteAdapterProvider + FallbackNowPlayingProvider | Claude Code | 1.4 | YouTube w Safari widoczny na wyspie; po usunięciu adaptera działa AppleScript |
| 1.7 | MusicModule: widoki compact i expanded | Codex | 1.5 | Okładka, tytuł, sterowanie, pasek postępu z przewijaniem |
| 1.8 | PowerService + BatteryModule | Codex | 1.4 | Po podłączeniu ładowarki animacja z % na 3 s |
| 1.9 | GitHub Actions: build + testy na macOS | Codex | 1.1 | Zielony check na każdym PR |

### Prompty

**1.1–1.4 · Claude Code**

```text
Zbuduj szkielet aplikacji NotchIsland — własnej Dynamic Island dla MacBooka z notchem.
Przeczytaj docs/PLAN.md i CLAUDE.md. Rób po kolei, po każdym kroku build i commit.

1. XcodeGen (project.yml), Swift 6, macOS 15+, LSUIElement=YES, bez App Sandbox.
   MenuBarExtra z pozycjami: Ustawienia…, Zakończ.
2. NotchPanel: NSPanel borderless + nonactivatingPanel, przezroczyste tło, poziom nad
   paskiem menu, collectionBehavior: canJoinAllSpaces, stationary, fullScreenAuxiliary.
   NotchGeometry liczy rect notcha z NSScreen.auxiliaryTopLeftArea/RightArea
   i safeAreaInsets.top; ekran bez notcha → wirtualna pigułka 200×32 na środku.
   Reaguj na NSApplication.didChangeScreenParametersNotification.
   Kliki poza kształtem wyspy mają przechodzić do aplikacji pod spodem.
3. IslandShape (notch z zaokrąglonymi dolnymi rogami i wklęsłymi górnymi),
   IslandViewModel (@Observable) ze stanami collapsed / compact / expanded,
   animacja .spring(response: 0.4, dampingFraction: 0.8). Hover z opóźnieniem 150 ms.
4. Protokół IslandModule: id, nazwa, priorytet, isEnabled, compactLeading/compactTrailing
   (widoki obok notcha), expandedView, oraz strumień aktywności (Activity: moduł,
   priorytet, czas trwania albo „ciągła”). View model wybiera aktywność o najwyższym
   priorytecie. Dodaj DemoModule do testu i testy jednostkowe kolejki.
Na koniec opisz w docs/ARCHITECTURE.md, jak dodać nowy moduł.
```

**1.5 · Codex**

```text
Przeczytaj AGENTS.md i docs/ARCHITECTURE.md.
W Services/NowPlaying/ jest protokół NowPlayingProvider. Zaimplementuj
AppleScriptNowPlayingProvider dla Spotify (com.spotify.client) i Apple Music
(com.apple.Music):
- odczyt: tytuł, wykonawca, album, okładka (Spotify: artwork url; Music: raw data),
  czas trwania, pozycja, stan odtwarzania; polling co 1 s tylko gdy coś gra
- sterowanie: play/pause, next, previous, seek(to:)
- NIGDY nie uruchamiaj aplikacji: najpierw sprawdź NSRunningApplication po bundle id
- dodaj NSAppleEventsUsageDescription do Info.plist przez project.yml
- skrypty wykonuj poza main thread; wynik publikuj na @MainActor
Napisz testy parsowania z mockowanym wykonawcą skryptów. Nie ruszaj innych folderów.
```

**1.6 · Claude Code**

```text
Dodaj submodule ungive/mediaremote-adapter do Vendor/. Zbuduj MediaRemoteAdapter.framework
i dołącz go razem z mediaremote-adapter.pl do bundla (Resources).
Zaimplementuj MediaRemoteAdapterProvider: uruchamia /usr/bin/perl ze skryptem i komendą
`stream`, parsuje JSON z stdout, wysyła komendy sterujące. Restart procesu po crashu
(backoff), zamknięcie przy wyjściu z aplikacji.
FallbackNowPlayingProvider: używa adaptera; gdy ten nie zwróci danych przez 5 s albo
wywali się 3 razy, przełącza się na AppleScriptNowPlayingProvider i loguje powód.
Dodaj przełącznik w ustawieniach: Auto / Tylko AppleScript.
```

**1.7 · Codex**

```text
Przeczytaj AGENTS.md. Stwórz Modules/Music/MusicModule implementujący IslandModule.
Dane bierz z FallbackNowPlayingProvider (wstrzyknięty protokół, mock do podglądów).
- compactLeading: okładka 20×20, rx 5; compactTrailing: 4 animowane słupki
  (pseudo-wizualizer, bez przechwytywania audio; zatrzymane przy pauzie)
- expanded: okładka 64×64, tytuł + wykonawca (marquee przy długich), przyciski
  prev / play-pause / next (SF Symbols), pasek postępu z przeciąganiem i czasami
- aktywność: priorytet średni, przy zmianie utworu compact rozszerza się na 2 s
- #Preview dla każdego widoku z mockiem
Zarejestruj moduł jedną linią w ModuleRegistry.swift.
```

**1.8 · Codex**

```text
Przeczytaj AGENTS.md. PowerService: IOKit IOPSNotificationCreateRunLoopSource,
wystawia @Observable stan (procent, ładowanie, podłączony zasilacz, czas do pełna).
BatteryModule: po podłączeniu zasilacza aktywność wysokiego priorytetu na 3 s:
zielona ikona baterii z animacją wypełnienia + procent. Przy 20% i 10% bez zasilacza
ostrzeżenie na 3 s. Expanded: szczegóły. Testy logiki progów z mockiem serwisu.
```

**1.9 · Codex**

```text
Dodaj .github/workflows/build.yml: runner macos-15, brew install xcodegen,
xcodegen generate, xcodebuild build + test (bez podpisywania:
CODE_SIGNING_ALLOWED=NO). Cache DerivedData. Uruchamiaj na push i pull_request.
```

## Etap 2 — v0.2: HUD, kalendarz, timer, ustawienia

Po v0.2 wyspa zastępuje systemowe okienko głośności i jasności, przypomina o spotkaniach i odlicza Pomodoro. HUD to najtrudniejszy moduł, bo przechwytuje klawisze przez CGEventTap i wymaga uprawnienia Dostępności. Dlatego robi go Claude Code.

| # | Zadanie | Agent | Zależy od | Gotowe, gdy |
| --- | --- | --- | --- | --- |
| 2.1 | MediaKeyService: CGEventTap na klawisze głośności i jasności + onboarding Dostępności | Claude Code | MVP | Systemowe okienko się nie pokazuje, głośność się zmienia |
| 2.2 | VolumeController (CoreAudio) + BrightnessController (DisplayServices) | Claude Code | 2.1 | Zmiana o 1/16, Shift+Option = drobny krok, wyciszenie działa |
| 2.3 | HUDModule: pasek głośności/jasności obok notcha | Codex | 2.2 | Pasek pojawia się na 1,5 s, animuje zmianę |
| 2.4 | CalendarService (EventKit) + CalendarModule | Codex | MVP | 10 min przed spotkaniem pokazuje „Za 10 min: …”; expanded = lista na dziś |
| 2.5 | TimerModule + Pomodoro | Codex | MVP | Odliczanie w compact, dźwięk i powiadomienie na końcu |
| 2.6 | Okno ustawień: moduły on/off, priorytety, opóźnienie hovera | Claude Code | MVP | Każdy moduł da się wyłączyć; ustawienia przetrwają restart |

### Prompty

**2.1–2.2 · Claude Code**

```text
Przeczytaj CLAUDE.md. Zbuduj Services/MediaKeys/:
- MediaKeyService: CGEventTap (kCGSessionEventTap, typ NX_SYSDEFINED, subtype 8),
  rozpoznaje klawisze głośności góra/dół/mute i jasności góra/dół.
  Gdy HUDModule jest włączony: zjada event, sam zmienia wartość i emituje zdarzenie.
  Gdy wyłączony albo brak uprawnienia: przepuszcza event bez zmian.
- Onboarding: AXIsProcessTrustedWithOptions + okno z instrukcją i przyciskiem
  do Ustawień systemowych → Prywatność → Dostępność. Wykrywaj nadanie bez restartu.
- Tap wyłączony przez system (timeout) → włącz ponownie.
- VolumeController: CoreAudio, domyślne urządzenie wyjściowe, VirtualMainVolume + mute;
  śledź zmianę urządzenia (słuchawki, AirPods).
- BrightnessController: DisplayServices (prywatne, ładowane dynamicznie przez dlopen).
  Brak symbolu → nie zjadaj eventu jasności, tylko pokaż HUD po zmianie systemowej.
Kroki 1/16, z Shift+Option 1/64. Testy logiki kroków.
```

**2.3 · Codex**

```text
Przeczytaj AGENTS.md. Modules/HUD/HUDModule: subskrybuje zdarzenia z MediaKeyService.
Aktywność najwyższego priorytetu na 1,5 s (każda kolejna zmiana przedłuża).
compactLeading: ikona SF Symbol (speaker.wave.0–3 / speaker.slash / sun.max);
compactTrailing: pasek 80×6 z animowaną wartością. #Preview z mockiem.
```

**2.4 · Codex**

```text
Przeczytaj AGENTS.md. CalendarService: EventKit, requestFullAccessToEvents i
requestFullAccessToReminders dopiero przy włączeniu modułu; klucze
NSCalendarsFullAccessUsageDescription i NSRemindersFullAccessUsageDescription.
Nasłuchuj EKEventStoreChanged. CalendarModule:
- 10 min przed wydarzeniem: aktywność średniego priorytetu „Za X min: tytuł” do startu
- w trakcie spotkania: kropka w kolorze kalendarza + czas do końca
- expanded: dzisiejsze wydarzenia (godzina, tytuł, kolor) + niezakończone przypomnienia
  z odhaczaniem; kliknięcie wydarzenia otwiera Kalendarz
Pomijaj wydarzenia całodniowe w alertach. Testy wyboru „następnego wydarzenia”.
```

**2.5 · Codex**

```text
Przeczytaj AGENTS.md. TimerModule: timer własny + Pomodoro (25/5, co 4. przerwa 15,
wartości edytowalne). Stan przeżywa zwinięcie wyspy; liczony z dat, nie z tików.
compact: ikona + pozostały czas (monospacedDigit). expanded: start/pauza/reset, presety,
numer cyklu. Koniec: dźwięk systemowy + UNUserNotificationCenter + aktywność wysokiego
priorytetu na 5 s. Testy przejść stanów Pomodoro.
```

**2.6 · Claude Code**

```text
Przeczytaj CLAUDE.md. SettingsStore (@Observable, UserDefaults) + okno Settings w SwiftUI:
zakładki Ogólne (start przy logowaniu – placeholder, opóźnienie hovera, pokazuj na
ekranach bez notcha), Moduły (lista z przełącznikami i przeciąganiem kolejności =
priorytet), Muzyka (Auto / Tylko AppleScript), O aplikacji. Wyłączenie modułu zatrzymuje
jego serwisy. Moduły czytają ustawienia tylko przez SettingsStore.
```

## Etap 3 — v0.3: półka, monitor, pogoda, wydanie

Po v0.3 projekt jest kompletny i wydany na GitHubie jako v1.0.0 z plikiem .dmg. Drag & drop na wyspę robi Claude Code, bo wymaga rozwinięcia wyspy w trakcie przeciągania nad panelem, który normalnie przepuszcza kliki.

| # | Zadanie | Agent | Zależy od | Gotowe, gdy |
| --- | --- | --- | --- | --- |
| 3.1 | ShelfModule: upuszczanie plików na wyspę, przeciąganie na zewnątrz, AirDrop | Claude Code | v0.2 | Plik upuszczony na notch zostaje na półce po restarcie |
| 3.2 | SystemStatsService + MonitorModule | Codex | v0.2 | CPU/RAM/sieć zgodne z Monitorem aktywności (±5%) |
| 3.3 | WeatherService (Open-Meteo) + WeatherModule | Codex | v0.2 | Temperatura w compact, prognoza 6 h w expanded, odświeżanie co 30 min |
| 3.4 | Start przy logowaniu (SMAppService) + wspólny onboarding uprawnień | Claude Code | v0.2 | Przełącznik działa; uprawnienia proszone przy włączaniu modułu |
| 3.5 | Release: skrypt .dmg, workflow na tag, README, LICENSE | Codex | 3.1–3.4 | Tag `v1.0.0` tworzy GitHub Release z .dmg |
| 3.6 | Profilowanie (Instruments), finalne review całości | Claude Code | 3.1–3.5 | CPU < 1% w spoczynku, brak wycieków pamięci |

### Prompty

**3.1 · Claude Code**

```text
Przeczytaj CLAUDE.md. Modules/Shelf/ShelfModule:
- Gdy użytkownik przeciąga plik i kursor zbliży się do notcha (globalny monitor
  NSEvent .leftMouseDragged + NSPasteboard(name: .drag)), panel przestaje przepuszczać
  kliki i wyspa rozwija się w strefę upuszczania. Po opuszczeniu strefy wraca.
- Przechowuj security-scoped bookmarks w Application Support; półka przeżywa restart.
- Expanded: siatka miniatur (QLThumbnailGenerator), przeciąganie pliku na zewnątrz
  (NSItemProvider), menu: Pokaż w Finderze, AirDrop (NSSharingService), Usuń z półki.
- compactTrailing: licznik plików, gdy półka nie jest pusta.
Przetestuj ręcznie z Finderem, Safari (obraz) i pulpitem.
```

**3.2 · Codex**

```text
Przeczytaj AGENTS.md. SystemStatsService (próbkowanie co 2 s, tylko gdy moduł widoczny
albo ma aktywny alert): CPU z host_processor_info (różnica ticków), RAM z
host_statistics64 (active + wired + compressed), sieć z getifaddrs (bajty/s na
aktywnym interfejsie). MonitorModule: compact = CPU %, expanded = 3 mini-wykresy
ostatnich 60 s (Swift Charts) + wartości. Alert 5 s, gdy CPU > 90% przez 30 s.
Testy obliczeń różnic na danych zapisanych w fixture.
```

**3.3 · Codex**

```text
Przeczytaj AGENTS.md. WeatherService: Open-Meteo forecast API
(current=temperature_2m,weather_code; hourly na 6 h), bez klucza. Lokalizacja:
CoreLocation (dokładność ~3 km, NSLocationUsageDescription) albo miasto wpisane w
ustawieniach (Open-Meteo geocoding). Mapowanie weather_code → SF Symbols, °C domyślnie.
Cache ostatniej odpowiedzi; odświeżanie co 30 min i po wybudzeniu z uśpienia.
WeatherModule: compact = ikona + temperatura, expanded = 6 kolumn godzinowych.
Testy dekodowania JSON z fixture.
```

**3.5 · Codex**

```text
Przeczytaj AGENTS.md. Przygotuj wydanie open source:
- scripts/build-release.sh: xcodebuild archive + export (podpis ad-hoc "-")
- scripts/make-dmg.sh: create-dmg z tłem i skrótem do Applications
- .github/workflows/release.yml: na tag v*.*.* buduje .dmg i tworzy GitHub Release
  z changelogiem z Conventional Commits
- README.md: GIF z docs/, lista funkcji, wymagania (macOS 15+, notch opcjonalny),
  instalacja (przeciągnij do Applications; aplikacja nie jest notaryzowana → prawy klik
  → Otwórz albo `xattr -dr com.apple.quarantine /Applications/NotchIsland.app`),
  uprawnienia i po co każde, budowanie ze źródeł, podziękowania dla mediaremote-adapter
- LICENSE (MIT), CONTRIBUTING.md, szablony issue (bug, feature)
```

Zadania 3.4 i 3.6 nie potrzebują osobnego promptu. Wystarczy jedno zdanie, np. „Dodaj start przy logowaniu przez SMAppService.mainApp i przełącznik w ustawieniach” albo „Sprofiluj aplikację w Instruments (Time Profiler, Leaks) i napraw to, co znajdziesz”.

## Ryzyka, testowanie i Definition of Done

Największe ryzyka projektu to prywatne API Apple (MediaRemote, DisplayServices) i uprawnienia TCC. Każde z nich ma zaplanowany plan awaryjny.

| Ryzyko | Skutek | Plan awaryjny |
| --- | --- | --- |
| Apple od macOS 15.4 blokuje MediaRemote dla aplikacji bez uprawnień | Brak danych o muzyce z przeglądarek | mediaremote-adapter ([repo](https://github.com/ungive/mediaremote-adapter)), a gdy padnie: AppleScript dla Spotify i Music |
| Aplikacja bez stałego podpisu traci uprawnienia po każdym buildzie | Co build trzeba od nowa nadawać Dostępność | Podpisuj lokalne buildy certyfikatem „Apple Development” z darmowego konta Apple ID |
| DisplayServices (jasność) to prywatne API | Jasność przestaje się zmieniać | Nie przechwytuj klawiszy jasności, tylko pokazuj HUD po zmianie systemowej |
| Aplikacje pełnoekranowe i Spaces | Wyspa znika albo zasłania treść | `fullScreenAuxiliary` + opcja „ukryj w pełnym ekranie” |
| Zużycie CPU przez polling i animacje | Bateria schodzi szybciej | Polling ≥ 1 s, zatrzymywanie serwisów niewidocznych modułów, profilowanie w 3.6 |
| Brak notaryzacji | Gatekeeper ostrzega przy pierwszym uruchomieniu | Instrukcja w README; później opcjonalnie konto deweloperskie (99 USD/rok) |

Testowanie:

- **Testy jednostkowe** (agenci): kolejka priorytetów, NotchGeometry na mockowanych ekranach, parsowanie AppleScript, adaptera i Open-Meteo, Pomodoro, progi baterii, obliczenia CPU/RAM.
- **Testy ręczne** (Ty, po każdym PR): wbudowany ekran + zewnętrzny monitor, pełny ekran, zmiana Space, uśpienie i wybudzenie, Spotify / Apple Music / YouTube w Safari i Chrome.

Definition of Done dla każdego etapu:

- [ ] Build bez warningów w Swift 6 strict concurrency, testy zielone w CI
- [ ] Działa na wbudowanym ekranie z notchem i na monitorze bez notcha
- [ ] CPU < 1% w spoczynku, < 5% podczas odtwarzania muzyki
- [ ] Każdy moduł da się wyłączyć, a wyłączony nie zużywa zasobów
- [ ] O uprawnienie aplikacja prosi dopiero przy włączeniu modułu
- [ ] README zaktualizowany: nowy GIF i lista funkcji
