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
- Jak dodać moduł: docs/ARCHITECTURE.md.
