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

Do edycji skoroszytu ustawień potrzebny jest **Excel w wersji klasycznej** (Microsoft 365 / Office), a do przekazywania — **nowy Outlook** dla Windows.

Aplikacja instaluje się w `%LOCALAPPDATA%\Programs\OutlookTemplate`. Twoje ustawienia są w folderze `UserSetting`.

## 3. Pierwsze uruchomienie

- Aplikacja zapyta **jeden raz**, czy codziennie sprawdzać nowe wersje. Każda odpowiedź jest w porządku;
  można to zmienić w **ℹ Informacje · Aktualizacje**.
- Ustawienia zawierają **dane przykładowe** (adresy `@corp.example`). Zastąp je własnymi, zanim zaczniesz przekazywać prawdziwe wiadomości (krok 4).

## 4. Menu, odbiorcy i treści

1. Kliknij prawym przyciskiem ikonę w zasobniku → **⚙ Edytuj ustawienia (menedżer)**.
2. Kliknij **Edytuj w Excelu**. Za pierwszym razem aplikacja zapyta, czy utworzyć skoroszyt — odpowiedz **Tak**.
   Otworzy się skoroszyt `AppSetting.xlsx`: układ menu, grupy odbiorców, treści e-maili.
3. Wprowadź zmiany, **zapisz i zamknij Excela**, a potem kliknij **Importuj z Excela**. Aplikacja pokaże, co się zmieni,
   i zapyta, zanim cokolwiek przyjmie. Jeśli coś jest nie tak, nic się nie zmienia, a komunikat wyjaśnia problem (przy błędnej komórce — arkusz i wiersz).
4. Treści wiadomości przygotuj na karcie **Treści e-maili** (możesz też skopiować sformatowany tekst z Outlooka i go zaimportować).
5. Wypróbuj: zaznacz wiadomość w Outlooku, naciśnij `Win + Shift + Z`, wybierz pozycję menu. Sprawdź szkic przed wysłaniem.

## 5. Zmiana języka interfejsu

Okno ustawień → karta **Ogólne** → **Język (Language)** → wybierz *Automatycznie (Windows)*, 한국어, English lub
Polski → **Zapisz ustawienia**. Aplikacja zapyta, czy uruchomić się ponownie; nowy język pojawi się po ponownym uruchomieniu.

Niektóre rzadkie komunikaty techniczne istnieją tylko po koreańsku i angielsku. W polskim interfejsie wyświetlają się **po angielsku**.

## 6. Aktualizacje

Zasobnik → **ℹ Informacje · Aktualizacje** → **Sprawdź teraz** / **Pobierz i zainstaluj**. (Gdy zostanie znaleziona
nowa wersja, ta pozycja menu zmieni się na **⬆ Zainstaluj nową wersję v…**.) Instalator jest sprawdzany
(rozmiar, SHA-256, podpis) przed uruchomieniem; aplikacja zamknie się i uruchomi ponownie sama. Aktualizacja nigdy nie zmienia folderu `UserSetting`.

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
| Interfejs jest w złym języku | Zmień go zgodnie z krokiem 5. Pierwsza instalacja używa języka instalatora; aktualizacja zachowuje obecne ustawienie. |
