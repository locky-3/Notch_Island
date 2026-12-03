# Współtworzenie NotchIsland

1. Sklonuj repozytorium z submodułami lub uruchom `git submodule update --init --recursive` w istniejącym klonie.
2. Utwórz gałąź dla jednej zmiany. Projekt Xcode generuj przez `xcodegen generate`.
3. Przed otwarciem PR-a uruchom build i testy zgodnie z [README](README.md). Przy zmianach interfejsu dołącz zrzut lub nagranie oraz opisz sprawdzony scenariusz.
4. Zapisuj commity w formacie Conventional Commits, np. `feat(timer): add a five-minute preset`. Notatki do wydania bazują na tych komunikatach.

Informacje o modułach i integracji z usługami systemowymi są w [opisie architektury](docs/ARCHITECTURE.md).

## Wydanie

Do przygotowania lokalnego obrazu zainstaluj pełne Xcode, XcodeGen oraz `create-dmg`. Podaj wersję i wybierz nowy katalog wyjściowy dla każdej próby.

```sh
brew install xcodegen create-dmg
scripts/build-release.sh 1.0.0 build/release/1.0.0
scripts/make-dmg.sh build/release/1.0.0/NotchIsland.app build/release/NotchIsland-v1.0.0.dmg
```

Po przejściu CI sprawdź obraz na Macu z Apple Silicon. Tag `v1.0.0` uruchamia workflow, który testuje źródła, buduje obraz i publikuje go w GitHub Releases. Tag z sufiksem, np. `v1.0.0-rc.1`, tworzy wydanie wstępne.
