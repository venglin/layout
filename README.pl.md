# Layout

Aplikacja w pasku menu macOS, która zapisuje pozycje okien razem z biurkami (Spaces)
i przywraca je na żądanie.

[English version](README.md)

## Funkcje

- zapis wszystkich okien ze wszystkich biurek i monitorów: aplikacja, tytuł, pozycja,
  rozmiar, numer biurka, monitor, minimalizacja, „na wszystkich biurkach”;
- przywracanie: okna wracają na swoje biurka i do zapisanych pozycji;
- dopasowanie okien po aplikacji i tytule (działa też po restarcie aplikacji),
  w tej samej sesji także po identyfikatorze okna;
- opcjonalne uruchamianie aplikacji, których brakuje;
- globalne skróty `⌃⌥⌘1…9` przywracają pierwsze 9 układów;
- okno zarządzania: podgląd okien pogrupowanych po biurkach, zmiana nazwy, kolejność,
  nadpisywanie, usuwanie pojedynczych okien z układu, dziennik;
- CLI do skryptów (Skróty, Raycast, skhd);
- interfejs po polsku i angielsku: domyślnie według języka systemu, do zmiany
  w Ustawienia › Ogólne › Język.

## Instalacja

Pobierz `Layout-<wersja>.zip` z
[Releases](https://github.com/venglin/layout/releases), rozpakuj i przenieś
`Layout.app` do `/Applications`. To wersja uniwersalna (Apple silicon i Intel)
i wymaga macOS 14 lub nowszego.

Aplikacja nie jest notaryzowana przez Apple, więc Gatekeeper zablokuje pierwsze
uruchomienie. Otwórz ją raz i kliknij **Otwórz mimo to** w Ustawieniach systemowych ›
Prywatność i ochrona albo usuń flagę kwarantanny:

```sh
xattr -dr com.apple.quarantine /Applications/Layout.app
```

## Budowanie

Potrzebne Xcode (Swift 6). Projekt to pakiet SwiftPM, więc można go też otworzyć
w Xcode (`open Package.swift`).

```sh
make app        # build/Layout.app (uniwersalna)
make run        # buduje i uruchamia
make install    # kopiuje do /Applications i uruchamia
make release    # build/Layout-<wersja>.zip
```

### Uprawnienia

Przy pierwszej akcji aplikacja poprosi o dostęp do **Dostępności**
(Ustawienia systemowe › Prywatność i ochrona › Dostępność). Bez tego nie da się
odczytać ani przesunąć okien innych aplikacji.

Domyślnie aplikacja jest podpisywana ad-hoc. Wtedy macOS po każdym przebudowaniu
traktuje ją jak nową aplikację i uprawnienie trzeba nadać od nowa
(`make reset-permissions`, a potem nadać ponownie). Żeby tego uniknąć, utwórz raz
lokalny certyfikat do podpisywania. Makefile wykryje go sam:

```sh
scripts/create-signing-cert.sh
make reset-permissions install
```

### Przenoszenie między biurkami

macOS nie ma publicznego API do przenoszenia okien między biurkami. Layout próbuje
po kolei:

1. prywatnego API SkyLight („compat workspace”, bez wyłączania SIP),
2. `SLSMoveWindowsToManagedSpace` (starsze wersje macOS),
3. symulacji tego, co robi człowiek: chwyta pasek tytułu okna i naciska `⌃→`/`⌃←`.
   Działa zawsze, ale widać przełączanie biurek. Wymaga włączonych skrótów
   „Przejdź o jedno biurko w lewo/prawo” w Ustawieniach systemowych › Klawiatura ›
   Skróty klawiszowe › Mission Control (są włączone domyślnie).

Metodę można wymusić w ustawieniach.

### Ikona i tłumaczenia

- Ikonę rysuje `scripts/make-icon.swift`; `make icon` generuje
  `Resources/AppIcon.icns` (i podgląd `AppIcon.png`).
- Kod używa angielskich tekstów jako kluczy. Polskie tłumaczenia są w
  `scripts/gen-strings.py`; `make strings` generuje `Resources/*.lproj/Localizable.strings`.
  Po dodaniu nowego tekstu w kodzie dopisz go do słownika `PL` w tym skrypcie.

## CLI

```sh
/Applications/Layout.app/Contents/MacOS/Layout --list
/Applications/Layout.app/Contents/MacOS/Layout --save "Praca"
/Applications/Layout.app/Contents/MacOS/Layout --restore "Praca"
/Applications/Layout.app/Contents/MacOS/Layout --dump     # diagnostyka
```

Uwaga: przy uruchamianiu z terminala uprawnienie Dostępności musi mieć terminal.

## Dane

Układy leżą w `~/Library/Application Support/Layout/layouts.json`.

## Ograniczenia

- Okna aplikacji pełnoekranowych są pomijane.
- Brakujących biurek nie da się utworzyć programowo. Okno trafia wtedy na ostatnie
  istniejące biurko danego monitora, a w raporcie pojawia się ostrzeżenie.
- Jeśli monitora z zapisu nie ma, okna trafiają na monitor główny, przycięte do
  jego rozmiaru.

## Licencja

MIT, zobacz [LICENSE](LICENSE).
