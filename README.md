<div align="center">
  <img src="assets/images/tinta_icon.png" alt="Tinta Napló" width="104" height="104" />
  <h1>Tinta Napló</h1>
  <p>Az e-KRÉTA, amiről mindig is álmodoztál.</p>
  <p>Gyors, nyílt forráskódú e-KRÉTA kliens, rengeteg funkcióval, diákoknak, Androidra, iOS-re és Wear OS-re.</p>
  <p>
    <a href="https://tintanaplo.hu">Weboldal</a> ·
    <a href="https://github.com/mlnlbrt10/tinta-naplo/releases/latest">Letöltés (APK / IPA)</a> ·
    <a href="https://github.com/mlnlbrt10/tinta-naplo/issues">Hibabejelentés</a>
  </p>
</div>

> [!IMPORTANT]
> **A Tinta Napló nem azonos a Tintával.**
> A Tinta egy másik, független alternatív KRÉTA-kliens, amely 2026 októbere óta elérhető, más fejlesztőtől. A két alkalmazás nem kapcsolódik egymáshoz, és nem ugyanaz a kódjuk.
> * A Tinta oldala: [tinta.pacuka.hu](https://tinta.pacuka.hu/)
> * A Tinta hibáit és kérdéseit ott jelentsd be, ne itt.

---

## Miért válts a Tinta Naplóra?

Nem egy lomha, túlzsúfolt felület, hanem egy gyors natív társ Androidra, iOS-re és Wear OS-re, amivel minden reggel spórolsz pár percet és egy csomó idegeskedést.

### Mindennapok, reggeltől a hazaútig
* **Átlátható napi és heti órarend:** Teremszám, tanár és pontos csengetési rend egy tiszta nézetben, elmaradt és helyettesített órák jelölésével.
* **Határidők rögtön elöl:** A közelgő számonkérések és házi feladatok automatikusan határidő szerint rendezve jelennek meg a főoldalon, szűrhető hírfolyammal.
* **Beépített MenetrendGO:** Helyi és helyközi menetrend közvetlenül az alkalmazásból, valós idejű késésfigyeléssel és lépésről lépésre átszállási tervvel, hogy reggel időben beérj a suliba, kicsöngetés után pedig azonnal lásd a járatod.
* **Tanév rendje az appban:** Szünetek, munkanap-áthelyezések és fontos dátumok egy helyen, saját iskolai menetrend importálásával.
* **Naptár szinkronizálás:** Szinkronizáld az órarendedet és a sulis eseményeket a saját naptáradba, hogy minden programod egy helyen legyen.

### Jegyek, Ösztöndíj & Jegy Széria
* **Súlyozott átlagok egy helyen:** Azonnali átlaghatás minden új jegynél, Aura Glow kiemelés a friss értékelésekre, és okos rendezés javítandó vagy legjobb eredmény szerint.
* **Beépített ösztöndíj kalkulátor:** Szakirányú és ágazati ösztöndíjsávok támogatása, várható havi összeggel és személyre szabott javaslatokkal, hogy pontosan lásd, hány ötös kell a következő sávhoz.
* **Jegy Széria & Szériamentő:** Tartsd életben a pozitív jegysorozatodat globális vagy tantárgyankénti szabályokkal, és gyűjts szériamentőket minden hiányzás és késés nélküli iskolai hét után.
* **Szellemjegyek & hiányzások:** Próba-jegyek hozzáadása az átlagszámításhoz, valamint tantárgyankénti és napi bontású hiányzás-áttekintés.

### Lezárt képernyő & Wear OS
* **Live Activity & élő értesítések:** Kövesd az aktuális órát, a hátralévő időt és a következő termet valós időben az állapotsoron, a lezárt képernyőn, Samsung Now Baron vagy iOS Dynamic Islanden és Live Activityn keresztül.
* **Wear OS társapp:** Külön okosórás alkalmazás a csuklódra, amivel két óra között azonnal látod a következő tanórát és termet, telefon elővétele nélkül.
* **Kezdőképernyős widgetek:** Gyors áttekintés az aktuális és a következő óráról közvetlenül a főképernyőről.

### Tedd magadévá & Biztonság
* **Teljes testreszabhatóság:** Material 3 vagy Liquid Glass kinézet, valódi OLED fekete téma, egyedi jegy- és appszínek, ikonok, élő háttér, gesztusvezérlés és személyes üdvözlő üzenetek.
* **Karácsonyi mód:** Téli fenyőzöld-bordó színvilág, ünnepi ikonok és reaktív havazás egyetlen kapcsolóval.
* **Adataid kizárólag a Te kezedben maradnak:** Nincs köztes szerver és nincs adatgyűjtés. A belépési adataid és jegyeid közvetlenül a készüléked és a hivatalos e-KRÉTA szerverek között mozognak.
* **Alkalmazáson belüli frissítés:** Új kiadás esetén az alkalmazás belülről értesít, és egy koppintással elérheted a legfrissebb verziót.

---

## Letöltés és telepítés

A legfrissebb kiadásokat közvetlenül elérheted a [tintanaplo.hu](https://tintanaplo.hu) oldalról (amely automatikusan felismeri a készülékedet), vagy a [GitHub Releases](https://github.com/mlnlbrt10/tinta-naplo/releases/latest) felületről:

* **Android:** Töltsd le a `tinta-naplo-android-*.apk` fájlt, engedélyezd az ismeretlen forrásból származó alkalmazások telepítését, majd nyisd meg az APK-t.
* **iOS (iPhone / iPad):** Töltsd le a `tinta-naplo-ios-*.ipa` fájlt, és telepítsd az általad használt sideload eszközzel (például AltStore, SideStore vagy Sideloadly segítségével).
* **Wear OS:** Telepítsd a `tinta-naplo-wearos-*.apk` csomagot az órádra, majd párosítsd a telefonos alkalmazással.

---

## Fordítás forráskódból

Szükséges hozzá a Flutter SDK, valamint a célplatformnak megfelelő fejlesztői környezet (Android SDK / JDK vagy Xcode).

```bash
git clone https://github.com/mlnlbrt10/tinta-naplo.git
cd tinta-naplo
flutter pub get

# Android APK
flutter build apk --release

# iOS IPA (macOS + Xcode szükséges)
flutter build ipa --release

# Wear OS APK
cd android && ./gradlew :wear:assembleRelease
```

---

## Jogi nyilatkozat & Licenc

* **Független fejlesztés:** A **Tinta Napló** egy teljes mértékben független, nem hivatalos kliensalkalmazás. Nem áll semmilyen kapcsolatban az e-KRÉTA rendszerrel, az eKRÉTA Informatikai Zrt.-vel, sem annak hivatalos fejlesztőivel vagy üzemeltetőivel, és nem minősül hivatalos terméknek. Az alkalmazás „jelen állapotában” (*as-is*), bármiféle garancia nélkül érhető el.
* **Licenc:** A projekt a [Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)](https://creativecommons.org/licenses/by-nc-sa/4.0/) licenc alatt áll (csak nem kereskedelmi célra használható fel és módosítható, a forrás megjelölésével és azonos licenc alatt történő továbbadással).
* **Köszönetnyilvánítás:** Az ikonok designját a [Firka (QwIT)](https://firka.app/) inspirálta, a menetrend-integrációhoz pedig a [MenetrendGO](https://github.com/matepazy/menetrend-go) (*matepazy*) nyújt alapot.
* **Felhasznált kód:** A `kreta_api` modul a [Firka](https://github.com/QwIT-Development/firka) (QwIT-Development) `kreta_api` modulján alapul, amely a CC BY-NC-SA 4.0 licenc alatt áll. Részletek: [`kreta_api/NOTICE`](kreta_api/NOTICE).
