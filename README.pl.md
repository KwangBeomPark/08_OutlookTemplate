*Przeczytaj w innych językach: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: Automatyzacja szablonów e-mail, odbiorców Do/DW i treści wiadomości

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template - Architektura techniczna i silnik akceptacji e-mail">
</p>

> **Predefiniowani odbiorcy Do/DW · Gotowe szablony treści HTML · Szybkie przygotowanie wiadomości**

**Outlook Template** to praktyczne narzędzie desktopowe ułatwiające szybkie i bezbłędne przygotowywanie cyklicznych wiadomości e-mail, raportów i wniosków akceptacyjnych w programie Microsoft Outlook.

W codziennej pracy pracownicy wielokrotnie wprowadzają te same listy odbiorców, ryzykując pominięcie ważnych osób w DW lub błędy w treści. Program pozwala wcześniej zdefiniować listy odbiorców Do, DW oraz sformatowane szablony HTML. Za pomocą prostego skrótu (Win + Shift + Z) zarówno autor, jak i współpracownicy mogą błyskawicznie przygotować poprawną wiadomość w środowisku New Outlook oraz klasycznym Outlooku.

## ⚡ Główne funkcje

1. **Obsługa oparta na skrótach klawiszowych (`Win + Shift + Z`)**:
   - `Win + Shift + Z` (1. naciśnięcie): Błyskawiczne otwarcie menu akceptacji 1. etapu.
   - Przytrzymaj `Win + Shift` i naciśnij `Z` ponownie: Przełącz na menu akceptacji 2. etapu.
   - Zwolnij klawisze modyfikujące, aby wyświetlić natywne menu podręczne przy kursorze myszy, sterowane strzałkami lub cyframi.
2. **Automatyczne przesyłanie jednym kliknięciem (optymalizacja pod New Outlook)**:
   - Automatycznie uzupełnia odbiorców `Do`, deduplikuje odbiorców `DW` oraz wstawia sformatowaną treść akceptacji HTML do aktywnego okna wersji roboczej programu Outlook.
3. **Menedżer konfiguracji dla użytkowników biznesowych (`ManagerWindow`)**:
   - Cztery zakładki — menu akceptacji, grupy odbiorców, treści HTML oraz ustawienia tego komputera — z pełnym cofaniem zmian. Nic nie trafia na dysk, dopóki nie klikniesz Zapisz, a przy błędzie walidacji nie zapisuje się nic.
   - **Bezpieczna praca z Excelem**: Edytuj tabele w Excelu, zapisz i wczytaj ponownie. Każdy wiersz, który się zmieni, zostaje pokazany *przed* zatwierdzeniem — łącznie ze zmianą kolejności, usuniętymi przez Excel kolumnami dodanymi ręcznie i apostrofem, który Excel czasem dopisuje na początku.
   - **Historia kopii zapasowych**: Wybierz wcześniejszą wersję z listy i zobacz dokładnie, co zostanie cofnięte. Zestaw, w którym brakuje którejkolwiek z czterech tabel, jest odrzucany zamiast przywracany połowicznie.
   - **Treści HTML**: Wbudowany edytor, podgląd w przeglądarce i przechwytywanie formatowania skopiowanego ze szkicu Outlooka jednym kliknięciem.
   - **Test przesunięcia Tab**: Wypełnia szkic rozpoznawalnymi znacznikami, dzięki czemu wiadomo, ile naciśnięć Tab wymaga dany układ Outlooka — bez zgadywania.
4. **Elastyczne typy akcji**:
   - `Forward`: Automatyczne przygotowanie wiadomości i wysyłka do odbiorców.
   - `PasteSnippet`: Wklejanie sformatowanego szablonu HTML ze schowka.
   - `OpenUrl`: Otwieranie dedykowanych stron/portali workflow.
   - `RunCommand`: Wykonywanie lokalnych poleceń lub skryptów.
5. **Trwałość danych użytkownika (`UserSetting`)**:
   - Wszystkie pliki konfiguracyjne CSV są przechowywane w profilu użytkownika: `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting`.
   - Dane nie są usuwane podczas aktualizacji ani odinstalowywania programu (`uninsneveruninstall`).
6. **Atomowy zapis konfiguracji**:
   - Atomowa wymiana plików przez API Windows z `FlushFileBuffers` zapobiega uszkodzeniom danych.
   - Pusty folder ustawień jest zawsze wypełniany domyślnymi plikami z pakietu i nic innego do niego nie zapisuje. Wersja 1.1.0 zawierała przez chwilę import starego pliku INI (v0.5), który uruchamiał się przed kopiowaniem domyślnych plików, błędnie odczytywał stary format i zostawiał konfigurację uniemożliwiającą start — w 1.1.1 został usunięty.
7. **Automatyczne aktualizacje (domyślnie wyłączone)**:
   - Dwa kanały, jeden mechanizm: wydania GitHub (`GitHub`, publiczne repozytorium nie wymaga tokenu) albo folder na dysku firmowym (`LocalShare`). Dopóki ich nie włączysz, nic nie jest sprawdzane. Łańcuch weryfikacji — rozmiar, SHA-256, podpis Authenticode — jest dla obu **identyczny**.
   - Pobrany instalator musi być podpisany przez **tego samego wydawcę co uruchomiona aplikacja**. W kodzie nie ma żadnego odcisku certyfikatu, a zmiana wydawcy wstrzymuje automatyczne aktualizacje do czasu ręcznej instalacji.
   - Token tylko do odczytu jest potrzebny wyłącznie dla prywatnego repozytorium. Przechowywany jest wyłącznie w Menedżerze poświadczeń systemu Windows — nigdy w kodzie, pliku wykonywalnym, konfiguracji ani w zasobach wydania.
   - Sprawdzanie przebiega w tle i z opóźnieniem, a instalację zawsze wybiera użytkownik. Aktualizacja nie zapisuje niczego w `UserSetting`.

---

## 🚀 Pobieranie i instalacja

**Outlook Template** jest dystrybuowany jako standardowy instalator użytkownika Windows (**`App08_OutlookTemplate_Setup_vX.Y.Z.exe`**), który **nie wymaga uprawnień administratora (UAC)**.

- **Oficjalny instalator**: `App08_OutlookTemplate_Setup_v<version>.exe` (dostępny w zakładce [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) wraz z plikami manifestu i sum kontrolnych).
- **Instalacja bez praw admina**: Instaluje się w `%LOCALAPPDATA%\Programs\OutlookTemplate` i tworzy skróty na pulpicie oraz w menu Start.
- **Ochrona danych**: Aktualizacja aplikacji nie nadpisuje skonfigurowanych szablonów ani książki adresowej.

---

## 📄 Licencja

Projekt jest objęty licencją MIT. Szczegóły w pliku [LICENSE](LICENSE).
