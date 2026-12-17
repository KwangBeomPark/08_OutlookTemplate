*Przeczytaj w innych językach: [English](INSTALL.md), [한국어](INSTALL.ko.md), [Polski](INSTALL.pl.md)*

# Instalacja Outlook Template

Outlook Template wypełnia **szkic przekazania** w nowym Outlooku dla Windows — odbiorców, DW i treść
wiadomości — na podstawie menu otwieranego skrótem `Win + Shift + Z`. Nigdy nie naciska „Wyślij”.

## 1. Pobieranie

1. Otwórz stronę [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases).
2. W najnowszym wydaniu pobierz plik `App08_OutlookTemplate-Setup_v<wersja>.exe`.

Instalator i aplikacja są podpisane cyfrowo. Uprawnienia administratora nie są potrzebne.

## 2. Instalacja

1. Uruchom pobrany plik.
2. **Wybierz język instalatora**: 한국어, English lub Polski. Na początku wybrany jest język systemu Windows —
   English, jeśli Windows używa innego języka; przy aktualizacji — język użyty poprzednio.
   Przy pierwszej instalacji jest to również **język interfejsu aplikacji**. Można go później zmienić (krok 5).
3. Wybierz opcje:
   - **Utwórz skrót na pulpicie** (domyślnie wyłączone).
   - **Uruchamiaj przy starcie systemu Windows** — dotyczy tylko pierwszej instalacji; później zmienisz to w menu w zasobniku.
4. Zakończ. Jeśli pole **Uruchom Outlook Template** jest zaznaczone (domyślnie), aplikacja uruchomi się i będzie
   widoczna w **obszarze powiadomień (zasobniku)**; w przeciwnym razie uruchom ją z menu Start.

Do przekazywania potrzebny jest **nowy Outlook** dla Windows. **Excel nie jest wymagany** — klasyczny Excel przydaje się tylko wtedy, gdy chcesz zmieniać ustawienia w wyeksportowanym pliku Excela.

Aplikacja instaluje się w `%LOCALAPPDATA%\Programs\OutlookTemplate`. Twoje ustawienia są w folderze `UserSetting`.

## 3. Pierwsze uruchomienie — wpisz jeden adres odbiorcy

1. Okno ustawień otworzy się samo, a komórka **Adresy Do** w jedynym przykładowym menu (**Przekaż › Domyślne**)
   będzie gotowa do wpisywania.
2. Wpisz adres e-mail odbiorcy i naciśnij Enter.
3. Kliknij **Zastosuj**. Aplikacja pokaże, co się zmieni — odpowiedz **Tak**.
4. Wypróbuj: zaznacz wiadomość w nowym Outlooku, naciśnij `Win + Shift + Z` → **Przekaż › Domyślne**. Sprawdź szkic przed wysłaniem.

Okno można zamknąć bez wpisywania; będzie się otwierać przy każdym uruchomieniu, dopóki nie podasz adresu.
Przy następnym uruchomieniu po podaniu adresu aplikacja zapyta **jeden raz**, czy codziennie sprawdzać nowe wersje. Można to później zmienić w **ℹ Informacje · Aktualizacje**.

## 4. Menu, odbiorcy i treści

Kliknij prawym przyciskiem ikonę w zasobniku → **⚙ Edytuj ustawienia (menedżer)**.

- Karta **Układ menu**: kliknij komórkę dwukrotnie, aby ją zmienić. **Dodaj** dodaje wiersz, a **Dodaj poziom** — menu dla dwóch lub trzech naciśnięć `Z`.
- Karta **Grupy odbiorców**: jeśli kilka menu trafia do tych samych osób, połącz je w grupę. Gdy ktoś się zmieni, poprawiasz to tylko tutaj.
- Karta **Treści e-maili**: utwórz treść przyciskiem **Dodaj treść**, kliknij **Zastosuj** na karcie **Układ menu**, a potem ją uzupełnij (możesz skopiować sformatowany tekst z Outlooka i go zaimportować).
- Zmiany działają dopiero po kliknięciu **Zastosuj**. Poprzednie ustawienia trafiają do kopii automatycznej (przywrócisz je na karcie **Ogólne**).

### Użycie cudzych ustawień lub przekazanie własnych

- **Aby przekazać**: **Eksport ustawień…** → **Udostępnij komuś** tworzy jeden plik (`.otset`). Zawiera adresy e-mail i tekst treści, więc przekazuj go tylko osobom, które mogą je zobaczyć.
- **Aby otrzymać**: **Import ustawień…** → wybierz plik. Aplikacja pokaże, co się zmieni, i zapyta. Po odpowiedzi **Tak** bieżące ustawienia zostaną **w całości** zastąpione tymi z pliku.
  Wiersze uruchamiające program są importowane jako wyłączone. Język interfejsu i szybkość przekazywania się nie zmieniają.

### Wiele zmian naraz w Excelu

**Eksport ustawień…** → **Edytuj w Excelu** → zmień, **zapisz i zamknij Excela** → wybierz ten plik przyciskiem **Import ustawień…**.
Jeśli coś jest nie tak, nic się nie zmienia, a komunikat wskazuje arkusz i wiersz.

## 5. Zmiana języka interfejsu

Okno ustawień → karta **Ogólne** → **Język (Language)** → wybierz *Automatycznie (Windows)*, 한국어, English lub
Polski → **Zapisz ustawienia**. Aplikacja zapyta, czy uruchomić się ponownie; nowy język pojawi się po ponownym uruchomieniu.

Niektóre rzadkie komunikaty techniczne istnieją tylko po koreańsku i angielsku. W polskim interfejsie wyświetlają się **po angielsku**.

## 6. Aktualizacje

Zasobnik → **ℹ Informacje · Aktualizacje** → **Sprawdź teraz** / **Pobierz i zainstaluj**. (Gdy zostanie znaleziona
nowa wersja, ta pozycja menu zmieni się na **⬆ Zainstaluj nową wersję v…**.) Instalator jest sprawdzany
(rozmiar, SHA-256, podpis) przed uruchomieniem; aplikacja zamknie się i uruchomi ponownie sama. Aktualizacja nigdy nie zmienia folderu `UserSetting`.

**Przejście z wersji 1.5.2 lub starszej**: Twoje ustawienia pozostają bez zmian, a edytujesz je teraz w oknie ustawień.
Aplikacja nie używa już pliku `AppSetting.xlsx`, ale też go nie usuwa. Jeśli zapisano w nim zmiany, których jeszcze nie zaimportowano, wybierz go raz przyciskiem **Import ustawień…**.

## 7. Odinstalowanie

Windows **Ustawienia → Aplikacje → Zainstalowane aplikacje → Outlook Template → Odinstaluj**. Folder `UserSetting`
**zostaje zachowany**: ponowna instalacja **do tego samego folderu** odnajdzie Twoje ustawienia — łącznie z ich
językiem interfejsu, który ma wtedy pierwszeństwo przed językiem instalatora. Usuń go ręcznie, jeśli nie są już potrzebne.

## Rozwiązywanie problemów

| Co widzisz | Co zrobić |
|---|---|
| `Win + Shift + Z` nic nie robi | Sprawdź, czy ikona jest w zasobniku. Jeśli ustawienia zawierają błąd, aplikacja nie rejestruje skrótu — informuje, co jest nie tak, i proponuje otwarcie okna ustawień. |
| Tekst trafia do niewłaściwego pola szkicu | Ustawienia → **Ogólne**: zwiększ czas oczekiwania kroku, który działa źle, albo ustaw szybkość wprowadzania na *Safe*. |
| „nadal działa lub nie można go zastąpić” podczas instalacji | Zamknij aplikację z zasobnika (**× Zakończ**) i uruchom instalator ponownie. |
| Menu nie przekazuje, bo grupa wymaga adresu | Jego grupa nie ma jeszcze adresu. Kliknij przycisk w komunikacie albo dodaj adres na karcie **Grupy odbiorców** i kliknij **Zastosuj**. |
| Interfejs jest w złym języku | Zmień go zgodnie z krokiem 5. Pierwsza instalacja używa języka instalatora; aktualizacja zachowuje obecne ustawienie. |
