# Wydajność

Pomiary do zadania 3.6, wykonane 3 grudnia 2026 na MacBooku z Apple Silicon i macOS 26.6.

## Jak mierzono

Na tym Macu nie ma pełnego Xcode, więc zamiast Instruments użyto narzędzi systemowych na wydaniowej aplikacji z CI (Release, podpis ad hoc):

- **CPU i energia:** `top -l 61 -s 1 -stats pid,cpu,power,mem` na procesie aplikacji i procesie `perl` adaptera mediaremote. Wynik to średnia z 60 próbek co 1 s, po 10–15 s rozgrzewki.
- **Wycieki:** `leaks <pid>`, a dla stosów alokacji aplikacja była uruchomiona z `MallocStackLogging=1`.
- **Moduły:** domyślne, czyli Bateria, Muzyka i Półka. HUD, Kalendarz, Monitor i Pogoda są domyślnie wyłączone.

Wersje po poprawkach mierzono na tej samej aplikacji z CI z podmienionym plikiem wykonywalnym (build release przez SwiftPM, ponownie podpisany ad hoc z tymi samymi uprawnieniami).

## Wyniki

| Scenariusz | Cel | Przed | Po poprawkach |
| --- | --- | --- | --- |
| Spoczynek (wyspa zwinięta, nic nie gra) | < 1% | 0,00% CPU, 19 MB | bez zmian |
| Muzyka (wyspa compact, YouTube w Safari) | < 5% | 4,28% CPU | 1,14% CPU |
| Muzyka + rozwinięta wyspa (kursor na notchu) | — | 0,63% CPU | — |
| Proces adaptera (`perl`) we wszystkich scenariuszach | — | 0,00% CPU | — |
| Wycieki | 0 | 2 nasze (224 B) + cykle XPC systemu | 0 naszych |

## Znalezione problemy i poprawki

1. **Wizualizer muzyki kosztował ok. 3 punkty procentowe CPU.** `TimelineView` przeliczał widok 24 razy na sekundę przez cały czas grania. Paradoksalnie rozwinięta wyspa (bez wizualizera) była tańsza od compact.
   - Pierwsza próba, czyli nowe wysokości co 0,3 s z animacją SwiftUI, dała 5,30%: animacja SwiftUI liczy klatki w procesie z częstotliwością ekranu (do 120 Hz).
   - Ostatecznie słupki są warstwami `CALayer` z animacjami Core Animation, które liczy serwer renderowania. Wynik: 1,14%.
   - Na pauzie animacje są usuwane, więc nic nie działa.
2. **Wyciek przy odczycie zgody na Automatyzację.** `NSAppleEventDescriptor(bundleIdentifier:)` gubi 112 bajtów przy każdym wywołaniu (wyciek w Foundation). Odczyt dzieje się przy każdej aktywacji aplikacji i otwarciu ustawień. Zastąpiony ręcznym `AECreateDesc` i `AEDisposeDesc`.
3. **Cykle XPC `com.apple.linkd.autoShortcut` / App Intents** (ok. 290 obiektów, 14–19 KB, stała liczba) tworzy cykl życia aplikacji SwiftUI w systemie. To nie jest nasz kod i liczba nie rośnie w czasie.

## Przegląd zasad z CLAUDE.md

- **Polling:** żaden nie jest częstszy niż co 1 s.
  - Co 1 s: pozycja utworu tylko podczas grania, AppleScript tylko w trybie zapasowym podczas grania, Dostępność tylko w trakcie czekania na zgodę.
  - Co 2 s: Monitor, tylko gdy jest widoczny.
  - Co 30 min: Pogoda.
- **Timery przy zwiniętej wyspie:** licznik Minutnika (`TimelineView` co 1 s) i odliczanie Kalendarza (co 60 s) działają tylko wtedy, gdy ich widok jest na ekranie. Monitor próbkuje tylko wtedy, gdy jest widoczny albo trwa alert.
- **Ruch myszy:** globalny monitor zdarzeń zmienia stan wyspy tylko przy przejściu przez krawędź obszaru wyspy, nie przy każdym ruchu.
- **Serwisy:** każdy ma protokół, implementację i mock: NowPlaying, MediaKeys, Power, Calendar, Stats, Weather, Shelf (persystencja), uprawnienia.
- **Uprawnienia:** o zgodę pytamy dopiero przy włączaniu modułu (wspólny onboarding). Odchylenie: Minutnik pyta o powiadomienia przy pierwszym starcie odliczania.

## Po przeprojektowaniu wyspy

- **Spoczynek z nowym modułem Zdarzenia systemowe:** 0,54% CPU przy aktywnym używaniu Maca. `sample` pokazał, że wątki czekają, a jedyną pracą są globalne zdarzenia ruchu myszy. Schowek jest sprawdzany co 1 s, bo macOS nie wysyła powiadomień o zmianie schowka. To jedno porównanie licznika zmian i jedyny stały timer przy zwiniętej wyspie.
- **Wizualizer:** pięć słupków z animacjami klatek kluczowych Core Animation. Na pauzie słupki płynnie znikają i nie zostają po nich kropki.

## Czego nie zmierzono

- Instruments (Time Profiler, Energy Log), bo nie ma Xcode. Zastępcze pomiary są wyżej.
- Dłuższy pomiar wycieków przy wielokrotnym rozwijaniu wyspy i zmianach utworów.
- Moduły domyślnie wyłączone (HUD, Kalendarz, Monitor, Pogoda) pod obciążeniem.
