# NotchIsland

Natywna wyspa dla macOS. Pokazuje informacje i szybkie akcje obok notcha, a po najechaniu rozwija widok modułu. Na ekranie bez notcha jest opcjonalną pigułką u góry.

![Animowany podgląd wyspy z przykładowym utworem](docs/notchisland-demo.gif)

*Podgląd widoków z przykładowymi danymi.*

## Funkcje

- **Muzyka** — okładka, sterowanie odtwarzaniem i przewijanie utworu. MediaRemote obsługuje także przeglądarki, a AppleScript jest dostępny dla Spotify i Muzyki.
- **Bateria** — poziom naładowania, alert po podłączeniu zasilacza i ostrzeżenia przy 20% oraz 10%.
- **Głośność i jasność** — animowany wskaźnik po użyciu klawiszy funkcyjnych.
- **Kalendarz** — zapowiedzi spotkań, czas do końca i odhaczanie przypomnień.
- **Minutnik i Pomodoro** — start z paska menu, na wyspie tylko odliczanie z pauzą i stopem; Pomodoro samo przechodzi między fazami.
- **Zdarzenia systemowe** — krótkie animacje: uruchomienie aplikacji, podłączenie AirPods i słuchawek, odblokowanie ekranu, skopiowanie tekstu, obrazu, pliku albo hasła (bez pokazywania treści), kamera i mikrofon w użyciu.
- **Półka** — upuszczanie plików przy notchu i szybki dostęp po ponownym uruchomieniu.
- **Monitor systemu** — CPU, RAM i ruch sieciowy z wykresami z ostatniej minuty.
- **Pogoda** — temperatura i sześć godzin prognozy Open-Meteo dla wybranego miasta lub przybliżonej lokalizacji.

W ustawieniach można włączać i porządkować moduły, zmienić opóźnienie rozwijania wyspy oraz włączyć start przy logowaniu.

## Instalacja

Wymagany jest **macOS 15 lub nowszy oraz Mac z Apple Silicon**. Notch jest opcjonalny.

1. Pobierz plik `.dmg` z [GitHub Releases](https://github.com/locky-3/Notch_Island/releases).
2. Otwórz obraz i przeciągnij **NotchIsland** do **Applications**.
3. Uruchom aplikację z folderu **Applications**. Ustawienia są dostępne z ikony na pasku menu.

Aplikacja ma podpis ad hoc i jest dystrybuowana bez notaryzacji. Jeżeli Finder oferuje **Otwórz** w menu kontekstowym aplikacji, można użyć tej opcji. W macOS 15 i nowszych po próbie uruchomienia użyj **Ustawienia systemowe → Prywatność i ochrona → Otwórz mimo to**, jeśli ufasz pobranemu wydaniu. [Instrukcja Apple](https://support.apple.com/pl-pl/102445)

Dla aplikacji pobranej z oficjalnego wydania możesz też usunąć atrybut kwarantanny wyłącznie z tej kopii:

```sh
xattr -dr com.apple.quarantine /Applications/NotchIsland.app
```

## Uprawnienia

| Uprawnienie | Zastosowanie |
| --- | --- |
| Dostępność | HUD przechwytuje klawisze głośności i jasności po włączeniu modułu. |
| Kalendarze | Wyświetla wydarzenia i odlicza czas do spotkań. |
| Przypomnienia | Wyświetla otwarte zadania i zapisuje ich odhaczenie. |
| Automatyzacja | Tryb AppleScript odczytuje i steruje odtwarzaniem w działającym Spotify lub Muzyce. |
| Lokalizacja | Pogoda może wysłać przybliżone współrzędne do Open-Meteo. Wpisanie miasta zastępuje odczyt lokalizacji Maca. |
| Powiadomienia | Minutnik może pokazać baner po zakończeniu odliczania. |

## Budowanie ze źródeł

Zainstaluj Xcode obsługujące Swift 6 oraz XcodeGen. Uruchom poniższe polecenia w katalogu repozytorium.

```sh
git submodule update --init --recursive
brew install xcodegen
xcodegen generate
xcodebuild -scheme NotchIsland -configuration Debug build
xcodebuild -scheme NotchIsland test
```

Użyj schematu `NotchIsland`, jeśli uruchamiasz aplikację z Xcode. Pliki projektu są generowane z `project.yml`.

## Licencja i podziękowania

Kod NotchIsland jest dostępny na licencji [MIT](LICENSE). Dziękujemy autorom [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), udostępnianego na licencji [BSD 3-Clause](Vendor/mediaremote-adapter/LICENSE). Dane pogodowe dostarcza [Open-Meteo](https://open-meteo.com/).

Zobacz [zasady współtworzenia](CONTRIBUTING.md) i [opis architektury](docs/ARCHITECTURE.md).
