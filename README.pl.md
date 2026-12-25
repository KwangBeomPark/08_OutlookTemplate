*Przeczytaj w innych językach: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: Szkice przekazania z gotowymi odbiorcami Do/DW i treścią

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template: szkice przekazania z klawiatury dla nowego Outlooka i Outlooka w sieci Web w Edge">
</p>

> **Predefiniowani odbiorcy Do/DW · Gotowe szablony treści HTML · Szybkie przygotowanie wiadomości**

**Outlook Template** to narzędzie dla systemu Windows, które pomaga szybko i bezbłędnie przygotowywać cykliczne wiadomości, raporty i wnioski akceptacyjne w programie Microsoft Outlook.

W codziennej pracy wielokrotnie wpisuje się te same listy odbiorców, łatwo pominąć ważne osoby w DW albo skopiować niewłaściwą treść. Program pozwala wcześniej zdefiniować odbiorców Do, DW oraz sformatowane treści HTML. Jednym skrótem (`Win + Shift + Z`) przygotowuje w **nowym Outlooku** lub w **Outlooku w sieci Web w Edge** szkic przekazania zaznaczonej wiadomości z właściwymi odbiorcami i treścią. **Program nigdy nie wysyła poczty — sprawdzasz szkic i sam klikasz Wyślij.**

> Interfejs programu jest dostępny po **polsku**, angielsku i koreańsku (zob. punkt 8). Nazwy przycisków podano tak, jak wyglądają w polskim interfejsie. Instrukcja instalacji krok po kroku: [docs/INSTALL.pl.md](docs/INSTALL.pl.md).

## ⚡ Główne funkcje

1. **Obsługa z klawiatury (`Win + Shift + Z`)**:
   - `Win + Shift + Z` (1. naciśnięcie): otwiera menu akceptacji 1. etapu.
   - Przytrzymaj `Win + Shift` i naciśnij `Z` ponownie: przejście do menu 2. etapu i kolejnych, które zdefiniujesz.
   - Zwolnij klawisze modyfikujące, aby wyświetlić menu podręczne, sterowane strzałkami lub cyframi.
2. **Szkice przekazania dla nowego Outlooka i Outlooka w sieci Web w Edge**:
   - Otwiera przekazanie zaznaczonej wiadomości i uzupełnia odbiorców `Do`, deduplikowanych odbiorców `DW` oraz treść HTML. Temat i UDW pozostają bez zmian; klawisze wysyłania nigdy nie są naciskane.
   - W Outlooku w sieci Web w Edge program podczas wypełniania sprawdza kartę poczty i każde pole, a gdy nie może ich potwierdzić, zatrzymuje się. Raz ustaw w Outlooku w sieci Web styl skrótów klawiaturowych **Outlook** ([jak](docs/INSTALL.pl.md)).
   - Klasyczny Outlook i inne przeglądarki nie są obsługiwane.
3. **Ustawienia edytuje się w programie (zasobnik → ⚙ Edytuj ustawienia (menedżer))**:
   - Na kartach **Układ menu** i **Grupy odbiorców** kliknij komórkę dwukrotnie, zmień ją i naciśnij **Zastosuj**. Excel nie jest potrzebny.
   - Wszystko jest sprawdzane, a zmieniane wiersze i menu, w których zmieniają się odbiorcy, są pokazywane *przed* podmianą. Błędne komórki są czerwone i dopóki ich nie poprawisz, nic nie zostanie zastosowane.
   - **Udostępnianie**: **Eksport ustawień…** → **Udostępnij komuś** zapisuje menu, adresy grup i treści w jednym pliku (`.otset`). Druga osoba wybiera go przyciskiem **Import ustawień…**. Import zastępuje cały jej komplet ustawień; poprzedni pozostaje w kopii automatycznej.
   - **Excel do wielu zmian naraz**: **Eksport ustawień…** → **Edytuj w Excelu** tworzy plik `.xlsx`; zmień go, zapisz i zamknij, a potem wybierz przyciskiem **Import ustawień…**. Komórki mają format tekstowy, więc `1-2` i zera wiodące nie giną; dodane kolumny są zachowywane; formuły są odrzucane.
   - Wiersze **uruchamiające program** są importowane jako wyłączone (chyba że to samo polecenie jest już włączone w ustawieniach tego komputera).
   - Cztery tabele są podmieniane razem. Jeśli zostanie to przerwane, program dokończy zmianę przy następnym uruchomieniu, zanim użyje ustawień.
   - **Automatyczna kopia i przywracanie** (**Przywróć wcześniejszy układ menu, grupy odbiorców i treści e-maili**, na karcie **Ogólne**): przed każdą zmianą kopia tworzy się sama (przechowywanych jest 10 ostatnich); wybierz ją i zobacz, co zostanie cofnięte, zanim ją zatwierdzisz.
   - **Treści HTML** także edytuje się w programie: wbudowany edytor, podgląd w przeglądarce i import formatowania skopiowanego z Outlooka (lub zwykłego tekstu skopiowanego z dowolnego miejsca) jednym kliknięciem.
   - **Przekazywanie krok po kroku**: karta **Ogólne** w oknie ustawień pokazuje makro w kolejności działania (otwarcie przekazania → Do → DW → treść → schowek), jeden wiersz na krok z naciskanym klawiszem i własnym czasem oczekiwania — poprawia się tylko krok, który zawodzi.
4. **Typy akcji**:
   - `forward`: szkic przekazania z odbiorcami i treścią.
   - `pastesnippet`: wkleja sformatowany fragment HTML w miejscu kursora.
   - `openurl`: otwiera odnośnik http/https.
   - `runcommand`: uruchamia lokalne polecenie — za każdym razem pokazuje je i pyta o zgodę. Taki wiersz można utworzyć, a jego polecenie zmienić, tylko przez Excela.
5. **Trwałość danych użytkownika (`UserSetting`)**:
   - Ustawienia znajdują się w `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting`: cztery tabele czytane przez program (`*_current.tsv`), treści HTML i `settings.ini`.
   - Nie są usuwane podczas aktualizacji ani odinstalowywania (`uninsneveruninstall`).
6. **Bezpieczny zapis**:
   - Pliki tymczasowe + `FlushFileBuffers` + atomowa podmiana przez API Windows zapobiegają częściowo zapisanym plikom.
   - Nowa instalacja zaczyna się od **jednego** przykładowego wiersza menu. Adres jest pusty, a okno ustawień otwiera się na tej komórce. Jeśli masz plik ustawień (`.otset`) od współpracownika, możesz go zaimportować zamiast wpisywać adres.
7. **Automatyczne aktualizacje (domyślnie wyłączone)**:
   - Aktualizacje pochodzą z wydań GitHub tego repozytorium. Jest publiczne, więc nie potrzeba tokenu ani żadnej konfiguracji. Pobrany instalator jest sprawdzany kolejno: rozmiar, SHA-256, podpis Authenticode — i nie zostanie zainstalowany, jeśli którykolwiek test zawiedzie.
   - Pobrany instalator musi być podpisany przez **tego samego wydawcę co uruchomiona aplikacja**. Program nie przechowuje odcisku certyfikatu, a zmiana wydawcy wstrzymuje automatyczne aktualizacje do czasu ręcznej instalacji.
   - Sprawdzanie przebiega w tle i z opóźnieniem, a instalację zawsze wybiera użytkownik. Aktualizacja nie zapisuje niczego w `UserSetting`.
   - Okno **ℹ Informacje · Aktualizacje** w menu zasobnika pokazuje wersję, sposób użycia skrótu, którą grupę menu otwiera każde naciśnięcie Z w Twoich ustawieniach oraz folder ustawień; poniżej stan aktualizacji, przyciski **Sprawdź teraz**, **Pobierz i zainstaluj**, **Otwórz stronę wydań** i jedno pole wyboru: **Sprawdzaj automatycznie raz dziennie**. „Sprawdź teraz” działa także wtedy, gdy codzienne sprawdzanie jest wyłączone.
   - Gdy pierwsze menu ma już adres, program przy następnym uruchomieniu raz pyta, czy sprawdzać nowe wersje (niezależnie od odpowiedzi nie pyta ponownie). Gdy jest nowa wersja, zmienia się tylko napis w menu zasobnika — żadne okno się nie pojawia.
   - Instalacja zamyka program, uruchamia instalator z samym paskiem postępu i **ponownie uruchamia program**. Jeśli okno ustawień jest otwarte, program poprosi o jego zamknięcie. Aktualizacja nie zmienia ustawienia autostartu.
8. **Język interfejsu: polski, angielski, koreański**:
   - Okno ustawień → karta **Ogólne** → **Język (Language)** → *Automatycznie (Windows)*, 한국어, English lub Polski → **Zapisz ustawienia**. Program zapyta, czy uruchomić się ponownie; nowy język pojawi się po ponownym uruchomieniu.
   - Przy pierwszej instalacji językiem programu staje się język wybrany w instalatorze. Aktualizacja zachowuje bieżące ustawienie.
   - Kilka rzadkich komunikatów technicznych wyświetla się w polskim interfejsie **po angielsku**.
   - Nie są tłumaczone: nazwy arkuszy i kolumn w pliku Excela, zapisane nazwy akcji (`forward` itd.), szybkości wprowadzania (Fast · Balanced · Safe · Custom) i nazwy klawiszy (`Ctrl + F`).

---

## 🚀 Pobieranie i instalacja

**Outlook Template** jest dystrybuowany jako standardowy instalator użytkownika Windows (**`App08_OutlookTemplate-Setup_vX.Y.Z.exe`**), który **nie wymaga uprawnień administratora (UAC)**.

- **Oficjalny instalator**: `App08_OutlookTemplate-Setup_v<version>.exe`, dostępny w zakładce [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) wraz z `build-manifest.json` i `SHA256SUMS.txt`. Instalator i program są podpisane cyfrowo.
- **Instalacja bez praw administratora**: instaluje się w `%LOCALAPPDATA%\Programs\OutlookTemplate` i tworzy skrót w menu Start (skrót na pulpicie jest opcjonalny).
- **Ochrona danych**: aktualizacja zachowuje ustawienia, treści i kopie automatyczne.
- **Instrukcja krok po kroku**: [docs/INSTALL.pl.md](docs/INSTALL.pl.md) — pobieranie, wybór języka, pierwsze ustawienia, zmiana języka, aktualizacje i odinstalowanie.

---

## 📄 Licencja

Projekt jest objęty licencją MIT. Szczegóły w pliku [LICENSE](LICENSE).
