# NotchIsland — lista zadań dla agentów

Zasady:
- Bierz PIERWSZE nieodhaczone zadanie oznaczone Twoim agentem, którego wszystkie zależności są odhaczone `[x]`.
- Jedno zadanie = jedna gałąź `feat/<id>-<krótka-nazwa>` = jeden PR.
- Po skończeniu: build bez warningów, testy zielone, odhacz zadanie tutaj (`[ ]` → `[x]`), commit, `gh pr create`.
- Nie rób zadań drugiego agenta ani zadań z niespełnionymi zależnościami. Brak dostępnego zadania → napisz, co blokuje, i zakończ.
- Zasady kodu: CLAUDE.md / AGENTS.md. Kontekst: docs/PLAN.md.

---

## Etap 1 — MVP

### [x] 1.1–1.4 · Claude Code · zależy od: —
```
Zbuduj szkielet aplikacji NotchIsland — własnej Dynamic Island dla MacBooka z notchem.
Rób po kolei, po każdym kroku build i commit.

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

### [x] 1.5 · Codex · zależy od: 1.1–1.4
```
W Services/NowPlaying/ jest (albo utwórz) protokół NowPlayingProvider. Zaimplementuj
AppleScriptNowPlayingProvider dla Spotify (com.spotify.client) i Apple Music (com.apple.Music):
- odczyt: tytuł, wykonawca, album, okładka (Spotify: artwork url; Music: raw data),
  czas trwania, pozycja, stan odtwarzania; polling co 1 s tylko gdy coś gra
- sterowanie: play/pause, next, previous, seek(to:)
- NIGDY nie uruchamiaj aplikacji: najpierw sprawdź NSRunningApplication po bundle id
- dodaj NSAppleEventsUsageDescription do Info.plist przez project.yml
- skrypty wykonuj poza main thread; wynik publikuj na @MainActor
Napisz testy parsowania z mockowanym wykonawcą skryptów. Nie ruszaj innych folderów.
```

### [x] 1.6 · Claude Code · zależy od: 1.1–1.4
```
Dodaj submodule ungive/mediaremote-adapter do Vendor/. Zbuduj MediaRemoteAdapter.framework
i dołącz go razem z mediaremote-adapter.pl do bundla (Resources).
Zaimplementuj MediaRemoteAdapterProvider: uruchamia /usr/bin/perl ze skryptem i komendą
`stream`, parsuje JSON z stdout, wysyła komendy sterujące. Restart procesu po crashu
(backoff), zamknięcie przy wyjściu z aplikacji.
FallbackNowPlayingProvider: używa adaptera; gdy ten nie zwróci danych przez 5 s albo
wywali się 3 razy, przełącza się na AppleScriptNowPlayingProvider i loguje powód
(jeśli 1.5 nie jest jeszcze scalone, użyj protokołu i podłącz AppleScript po merge).
Dodaj przełącznik w ustawieniach: Auto / Tylko AppleScript.
```

### [x] 1.7 · Codex · zależy od: 1.5
```
Stwórz Modules/Music/MusicModule implementujący IslandModule.
Dane bierz z NowPlayingProvider (wstrzyknięty protokół, mock do podglądów).
- compactLeading: okładka 20×20, rx 5; compactTrailing: 4 animowane słupki
  (pseudo-wizualizer, bez przechwytywania audio; zatrzymane przy pauzie)
- expanded: okładka 64×64, tytuł + wykonawca (marquee przy długich), przyciski
  prev / play-pause / next (SF Symbols), pasek postępu z przeciąganiem i czasami
- aktywność: priorytet średni, przy zmianie utworu compact rozszerza się na 2 s
- #Preview dla każdego widoku z mockiem
Zarejestruj moduł jedną linią w ModuleRegistry.swift.
```

### [x] 1.8 · Codex · zależy od: 1.1–1.4
```
PowerService: IOKit IOPSNotificationCreateRunLoopSource, wystawia @Observable stan
(procent, ładowanie, podłączony zasilacz, czas do pełna).
BatteryModule: po podłączeniu zasilacza aktywność wysokiego priorytetu na 3 s:
zielona ikona baterii z animacją wypełnienia + procent. Przy 20% i 10% bez zasilacza
ostrzeżenie na 3 s. Expanded: szczegóły. Testy logiki progów z mockiem serwisu.
Zarejestruj moduł jedną linią w ModuleRegistry.swift.
```

### [x] 1.9 · Codex · zależy od: 1.1–1.4
```
Dodaj .github/workflows/build.yml: runner macos-15, brew install xcodegen,
xcodegen generate, xcodebuild build + test (bez podpisywania: CODE_SIGNING_ALLOWED=NO).
Cache DerivedData. Uruchamiaj na push i pull_request.
```

---

## Etap 2 — v0.2

### [x] 2.1–2.2 · Claude Code · zależy od: 1.7, 1.8
```
Zbuduj Services/MediaKeys/:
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

### [ ] 2.3 · Codex · zależy od: 2.1–2.2
```
Modules/HUD/HUDModule: subskrybuje zdarzenia z MediaKeyService.
Aktywność najwyższego priorytetu na 1,5 s (każda kolejna zmiana przedłuża).
compactLeading: ikona SF Symbol (speaker.wave.0–3 / speaker.slash / sun.max);
compactTrailing: pasek 80×6 z animowaną wartością. #Preview z mockiem.
Zarejestruj moduł w ModuleRegistry.swift.
```

### [ ] 2.4 · Codex · zależy od: 1.7, 1.8
```
CalendarService: EventKit, requestFullAccessToEvents i requestFullAccessToReminders
dopiero przy włączeniu modułu; klucze NSCalendarsFullAccessUsageDescription
i NSRemindersFullAccessUsageDescription. Nasłuchuj EKEventStoreChanged. CalendarModule:
- 10 min przed wydarzeniem: aktywność średniego priorytetu „Za X min: tytuł” do startu
- w trakcie spotkania: kropka w kolorze kalendarza + czas do końca
- expanded: dzisiejsze wydarzenia (godzina, tytuł, kolor) + niezakończone przypomnienia
  z odhaczaniem; kliknięcie wydarzenia otwiera Kalendarz
Pomijaj wydarzenia całodniowe w alertach. Testy wyboru „następnego wydarzenia”.
Zarejestruj moduł w ModuleRegistry.swift.
```

### [ ] 2.5 · Codex · zależy od: 1.7, 1.8
```
TimerModule: timer własny + Pomodoro (25/5, co 4. przerwa 15, wartości edytowalne).
Stan przeżywa zwinięcie wyspy; liczony z dat, nie z tików.
compact: ikona + pozostały czas (monospacedDigit). expanded: start/pauza/reset, presety,
numer cyklu. Koniec: dźwięk systemowy + UNUserNotificationCenter + aktywność wysokiego
priorytetu na 5 s. Testy przejść stanów Pomodoro. Zarejestruj moduł w ModuleRegistry.swift.
```

### [x] 2.6 · Claude Code · zależy od: 1.7, 1.8
```
SettingsStore (@Observable, UserDefaults) + okno Settings w SwiftUI:
zakładki Ogólne (start przy logowaniu – placeholder, opóźnienie hovera, pokazuj na
ekranach bez notcha), Moduły (lista z przełącznikami i przeciąganiem kolejności =
priorytet), Muzyka (Auto / Tylko AppleScript), O aplikacji. Wyłączenie modułu zatrzymuje
jego serwisy. Moduły czytają ustawienia tylko przez SettingsStore.
```

---

## Etap 3 — v0.3

### [ ] 3.1 · Claude Code · zależy od: 2.1–2.2, 2.6
```
Modules/Shelf/ShelfModule:
- Gdy użytkownik przeciąga plik i kursor zbliży się do notcha (globalny monitor
  NSEvent .leftMouseDragged + NSPasteboard(name: .drag)), panel przestaje przepuszczać
  kliki i wyspa rozwija się w strefę upuszczania. Po opuszczeniu strefy wraca.
- Przechowuj security-scoped bookmarks w Application Support; półka przeżywa restart.
- Expanded: siatka miniatur (QLThumbnailGenerator), przeciąganie pliku na zewnątrz
  (NSItemProvider), menu: Pokaż w Finderze, AirDrop (NSSharingService), Usuń z półki.
- compactTrailing: licznik plików, gdy półka nie jest pusta.
Przetestuj ręcznie z Finderem, Safari (obraz) i pulpitem.
```

### [ ] 3.2 · Codex · zależy od: 2.6
```
SystemStatsService (próbkowanie co 2 s, tylko gdy moduł widoczny albo ma aktywny alert):
CPU z host_processor_info (różnica tików), RAM z host_statistics64 (active + wired +
compressed), sieć z getifaddrs (bajty/s na aktywnym interfejsie). MonitorModule:
compact = CPU %, expanded = 3 mini-wykresy ostatnich 60 s (Swift Charts) + wartości.
Alert 5 s, gdy CPU > 90% przez 30 s. Testy obliczeń różnic na danych z fixture.
Zarejestruj moduł w ModuleRegistry.swift.
```

### [ ] 3.3 · Codex · zależy od: 2.6
```
WeatherService: Open-Meteo forecast API (current=temperature_2m,weather_code; hourly na 6 h),
bez klucza. Lokalizacja: CoreLocation (dokładność ~3 km, NSLocationUsageDescription) albo
miasto wpisane w ustawieniach (Open-Meteo geocoding). Mapowanie weather_code → SF Symbols,
°C domyślnie. Cache ostatniej odpowiedzi; odświeżanie co 30 min i po wybudzeniu z uśpienia.
WeatherModule: compact = ikona + temperatura, expanded = 6 kolumn godzinowych.
Testy dekodowania JSON z fixture. Zarejestruj moduł w ModuleRegistry.swift.
```

### [ ] 3.4 · Claude Code · zależy od: 2.6
```
Dodaj start przy logowaniu przez SMAppService.mainApp z przełącznikiem w Ustawieniach.
Zrób wspólny onboarding uprawnień: przy włączaniu modułu, który potrzebuje uprawnienia
(Dostępność, Kalendarz, Automatyzacja, Lokalizacja), pokaż krótkie wyjaśnienie i dopiero
wtedy poproś system o zgodę. Stan uprawnień widoczny w Ustawieniach → Moduły.
```

### [ ] 3.5 · Codex · zależy od: 3.1, 3.2, 3.3, 3.4
```
Przygotuj wydanie open source:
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

### [ ] 3.6 · Claude Code · zależy od: 3.5
```
Sprofiluj aplikację w Instruments (Time Profiler, Leaks, Energy Log) w trzech scenariuszach:
spoczynek, odtwarzanie muzyki, rozwinięta wyspa. Cel: CPU < 1% w spoczynku, < 5% przy
muzyce, zero wycieków. Napraw znalezione problemy i zrób review całego kodu pod kątem
zasad z CLAUDE.md. Wyniki zapisz w docs/PERFORMANCE.md.
```
