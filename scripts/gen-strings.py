#!/usr/bin/env python3
"""Writes Resources/{en,pl}.lproj/Localizable.strings. English text is the key."""
import pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent

# CLI help is a multi-line literal; take it verbatim from the source.
main = (root / "Sources/Layout/Main.swift").read_text()
m = re.search(r'print\(String\(localized: """\n(.*?)\n\s*"""\)\)', main, re.S)
help_en = "\n".join(l[12:] for l in m.group(1).split("\n"))
help_pl = """Layout — zapis i przywracanie układu okien i biurek

  Layout                     uruchamia aplikację w pasku menu
  Layout --list              lista zapisanych układów
  Layout --save NAZWA        zapisuje bieżący układ (zastępuje układ o tej nazwie)
  Layout --restore NAZWA     przywraca układ
           [--only APLIKACJA] tylko okna tej aplikacji
  Layout --dump              diagnostyka: monitory, biurka, okna"""

PL = {
    # Model
    "Windows restored: %lld": "Przywrócono okna: %lld",
    ", moved between desktops: %lld": ", przeniesiono między biurkami: %lld",
    ", missing: %lld": ", brak: %lld",
    ", problems: %lld": ", problemy: %lld",
    # SpaceMover
    "Automatic (API, then drag)": "Automatycznie (API, potem przeciąganie)",
    "Private API only (no desktop switching)": "Tylko prywatne API (bez przełączania biurek)",
    "Drag simulation only": "Tylko symulacja przeciągania",
    "%@ “%@”: private API did not move the window": "%1$@ „%2$@”: prywatne API nie przeniosło okna",
    "Could not switch desktops with Ctrl+←/→ — check System Settings › Keyboard › Keyboard Shortcuts › Mission Control":
        "Nie udało się przełączyć biurka skrótem Ctrl+←/→ — sprawdź Ustawienia systemowe › Klawiatura › Skróty klawiszowe › Mission Control",
    "%@ “%@”: cannot tell which desktop the window is on": "%1$@ „%2$@”: nie wiem, na którym biurku jest okno",
    "%@ “%@”: the window is on a different display than the target desktop": "%1$@ „%2$@”: okno jest na innym monitorze niż docelowe biurko",
    "Ctrl+←/→ does not switch desktops — enable these shortcuts in System Settings › Keyboard › Keyboard Shortcuts › Mission Control":
        "Ctrl+←/→ nie przełącza biurek — włącz te skróty w Ustawieniach systemowych › Klawiatura › Skróty klawiszowe › Mission Control",
    "%@ “%@”: dragging did not move the window (unusual title bar?)": "%1$@ „%2$@”: przeciąganie nie przeniosło okna (pasek tytułu w nietypowym miejscu?)",
    "%@ “%@”: could not grab the title bar": "%1$@ „%2$@”: nie udało się chwycić paska tytułu",
    # LayoutEngine
    "Not running: %@": "Aplikacja nie jest uruchomiona: %@",
    "Skipping full-screen window: %@ “%@”": "Pomijam okno pełnoekranowe: %1$@ „%2$@”",
    "Saved windows: %lld (displays: %lld)": "Zapisano okna: %1$lld (monitory: %2$lld)",
    "Accessibility permission missing": "Brak uprawnień Dostępności",
    "Accessibility permission missing — cannot move windows": "Brak uprawnień Dostępności — nie mogę przesuwać okien",
    "Not found: %@ “%@”": "Nie znaleziono: %1$@ „%2$@”",
    "Desktop %lld does not exist on that display — %@ goes to desktop %lld": "Brak biurka %1$lld na monitorze — %2$@ trafia na biurko %3$lld",
    "%@ “%@”: could not move to desktop %lld": "%1$@ „%2$@”: nie udało się przenieść na biurko %3$lld",
    "%@ “%@”: the app refused to change size/position": "%1$@ „%2$@”: aplikacja nie pozwoliła zmienić rozmiaru/pozycji",
    "Launching %@": "Uruchamiam %@",
    "Could not launch %@: %@": "Nie udało się uruchomić %1$@: %2$@",
    # WindowCatalog
    "%@: windows on other desktops %lld/%lld (%@s)": "%1$@: okna na innych biurkach %2$lld/%3$lld (%4$@ s)",
    # AppModel
    "Save error: %@": "Błąd zapisu: %@",
    "Accessibility permission required (System Settings › Privacy & Security › Accessibility)":
        "Potrzebne uprawnienie Dostępności (Ustawienia systemowe › Prywatność i ochrona › Dostępność)",
    "Layout %lld": "Układ %lld",
    "Save current window layout": "Zapisz bieżący układ okien",
    "Overwrite layout “%@” with the current window arrangement?": "Nadpisać układ „%@” bieżącym ułożeniem okien?",
    "Overwrite": "Nadpisz",
    "Cancel": "Anuluj",
    "Save": "Zapisz",
    "Saving…": "Zapisywanie…",
    "Restoring “%@”…": "Przywracanie „%@”…",
    "— Restoring “%@” —": "— Przywracanie „%@” —",
    "Could not change launch at login: %@": "Nie udało się zmienić uruchamiania przy logowaniu: %@",
    "Layout name:": "Nazwa układu:",
    "Restart Layout to apply the language change?": "Uruchomić Layout ponownie, aby zmienić język?",
    "Restart Now": "Uruchom ponownie",
    "Later": "Później",
    # Views
    "⚠️ Grant Accessibility Permission…": "⚠️ Nadaj uprawnienia Dostępności…",
    "Save Current Layout…": "Zapisz bieżący układ…",
    "Restore": "Przywróć",
    "Overwrite with Current Layout": "Nadpisz bieżącym układem",
    "Manage Layouts…": "Zarządzaj układami…",
    "Quit Layout": "Zakończ Layout",
    "Layouts": "Układy",
    "Settings": "Ustawienia",
    "Log": "Dziennik",
    "Show Log File": "Pokaż plik dziennika",
    "Copy All": "Kopiuj wszystko",
    "Rename…": "Zmień nazwę…",
    "Delete": "Usuń",
    "Save Current Layout": "Zapisz bieżący układ",
    "Select a Layout": "Wybierz układ",
    "Save the current window arrangement, then restore it with one click or the ⌃⌥⌘1…9 shortcuts.":
        "Zapisz bieżące ułożenie okien, a potem przywracaj je jednym kliknięciem lub skrótem ⌃⌥⌘1…9.",
    "Rename Layout": "Zmień nazwę układu",
    "All Desktops": "Wszystkie biurka",
    "Desktop %lld": "Biurko %lld",
    "Unknown Desktop": "Biurko nieznane",
    "Display": "Monitor",
    "Windows: %lld · updated %@": "Okna: %1$lld · zaktualizowano %2$@",
    "Remove from Layout": "Usuń z układu",
    "(untitled)": "(bez tytułu)",
    "Minimized": "Zminimalizowane",
    "Permissions": "Uprawnienia",
    "Accessibility access: granted": "Dostęp do funkcji Dostępności: przyznany",
    "Accessibility access: not granted": "Dostęp do funkcji Dostępności: brak",
    "Open Settings…": "Otwórz ustawienia…",
    "Restoring": "Przywracanie",
    "Launch missing apps": "Uruchamiaj aplikacje, których brakuje",
    "Restore minimized state": "Przywracaj minimalizację okien",
    "Return to the previous desktop afterwards": "Wróć na poprzednie biurko po przywróceniu",
    "Moving between desktops": "Przenoszenie między biurkami",
    "Dragging requires the “Move left a space” / “Move right a space” (⌃← / ⌃→) shortcuts to be enabled in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.":
        "Przeciąganie wymaga włączonych skrótów „Przejdź o jedno biurko w lewo/prawo” (⌃← / ⌃→) w Ustawieniach systemowych › Klawiatura › Skróty klawiszowe › Mission Control.",
    "General": "Ogólne",
    "Language": "Język",
    "System": "Systemowy",
    "Global shortcuts ⌃⌥⌘1…9 restore layouts": "Skróty globalne ⌃⌥⌘1…9 przywracają układy",
    "Launch at login": "Uruchamiaj przy logowaniu",
    "Layouts file": "Plik z układami",
    "Layout — Window Layouts": "Layout — układy okien",
    # CLI
    help_en: help_pl,
    "%lld. %@  (windows: %lld)": "%1$lld. %2$@  (okna: %3$lld)",
    "Please provide a name": "Podaj nazwę",
    "This process has no Accessibility permission": "Ten proces nie ma uprawnień Dostępności",
    "No such app in this layout": "W tym układzie nie ma takiej aplikacji",
    "No such layout": "Nie ma takiego układu",
    "Unknown option %@, see --help": "Nieznana opcja %@, zobacz --help",
}

def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")

def write(path, pairs):
    path.write_text("".join(f'"{esc(k)}" = "{esc(v)}";\n' for k, v in pairs), encoding="utf-8")

write(root / "Resources/pl.lproj/Localizable.strings", sorted(PL.items()))
# English is the development language: keys are the English text.
write(root / "Resources/en.lproj/Localizable.strings", [])
print(f"pl: {len(PL)} strings")
