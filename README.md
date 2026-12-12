# Stomacher (Bringeduk)

SwiftUI-app for å tegne bringeduk-mønstre på et rutenett. Appen kjører på iPad og iPhone (iOS 17 eller nyere), og som iPad-app på Mac med Apple Silicon.

## Kom i gang

1. **Lag eller åpne et mønster.** Trykk Ny, eller Åpne og velg et av Eksemplene, og tegn med verktøyene i sidepanelet.
2. **Beskytt og sy.** Slå på Beskytt når mønsteret er ferdig, så det ikke endres ved et uhell. Da dukker Sy opp: trykk Start, velg hjørne og bruk Neste rute og Neste linje mens du broderer eller perler. Fremdriften lagres.
3. **Skriv ut.** Eksporter profesjonell PDF gir mønsteret på papir med fargekart og symboler.

## Funksjoner

### Arbeidsflate
- Stor scroll- og zoombar arbeidsflate, standard 180 x 120 ruter, med justerbar bredde og høyde.
- Justerbar ruteblokk for kraftigere hjelpelinjer (hver 2. til 20. rute).
- Teknikkvalg for perler, korssting og plattsøm.
- Navn og fritekst-beskrivelse lagres sammen med mønsteret.

### Verktøy
- Flytt (ark eller selve mønsteret), tegn, fyll inn, visk, ytterkant, marker, pipette og bytt farge.
- Fyll inn fyller et lukket område og ber om bekreftelse når over 100 ruter endres.
- Egen ytterkant for mønsteret, tegnet for hånd eller laget med Finn automatisk fra de tegnede rutene. Uten ytterkant brukes hele rutenettet.
- Skjul ubrukt område utenfor ytterkanten i arbeidsflaten og PDF-eksport.
- Angre og gjør om (inntil 30 steg).
- Apple Pencil-modus der bare pennen redigerer, mens finger brukes til flytting og klyp-zoom. Double-tap på pennen bytter mellom tegn og visk.

### Markering og generering
- Marker med rektangel som standard, eller bytt til enkeltruter.
- Kopier, klipp ut, lim inn og dra markeringen til et nytt sted.
- Speil horisontalt/vertikalt, roter 90 grader og bygg et fullt kvadrat fra markert 1/4. Ruter som havner utenfor ytterkanten, tas ikke med.
- Generer fra markering: speil til par, roter til rosett og fliselegg med valgfri speiling av annenhver kolonne eller rad.

### Farger
- Fargepalett med symboler for utskrift.
- Velg standardpaletten eller lag egne paletter med fargekart, HEX/RGB/HSL/HSV/CMYK-koder og søk i DMC-farger.
- Bytt én farge med en annen i hele mønsteret.

### Sying
- Beskytt mønsteret mot redigering.
- Sy-modus: start fra et valgfritt hjørne, gå rute for rute eller linje for linje. Passerte ruter gråes ut og fremdriften lagres i filen.
- Autolås kan slås av, slik at skjermen holdes våken mens du syr.

### Filer og utskrift
- Lagre, Lagre som, Send til og Åpne `.stom`-filer (JSON), med dokumentliste og forhåndsvisning.
- Filer lagres i appens iCloud Drive-mappe når iCloud er tilgjengelig, ellers lokalt i `Documents/Stomacher`.
- Autosave hvert annet minutt og når appen går i bakgrunnen, ved ulagrede endringer: rett til mønsterets egen fil, eller til en ny fil med unikt navn etter tittelen hvis mønsteret ikke er lagret før. Autosave skriver aldri over en fil som inneholder et annet mønster (sjekkes på mønsterets id). Åpne viser filer fra både iCloud-mappen og de lokale mappene, også iCloud-filer som ikke er lastet ned ennå.
- Quick Look: utvidelsene StomacherThumbnail (miniatyr) og StomacherPreview (forhåndsvisning) viser .stom-filer som mønster i Filer i stedet for tekst. De tegner med `PatternPDFExporter.drawPreview`.
- Tester: `./build.sh test` kjører enhetstestene (StomacherTests) i iPad-simulatoren.
- PDF-eksport med forside, fargekart, symbolforklaring, oversikt og sideinndelt mønsterrutenett.

Appen har også en innebygd hjelpeside (spørsmålstegnet øverst) som beskriver alle verktøyene.

## Prosjektstruktur

- `Stomacher/Views`: SwiftUI-visninger (inspektør, lerret, hjelp, dokumentliste).
- `Stomacher/Models`: dokumentmodell, `.stom`-format, appstate (`PatternStore`), paletter og mønstergenerering.
- `Stomacher/Export`: PDF-eksport.
- `eksempler/`: eksempelmønstre (ikke i git), brukes av `screenshots.sh`.
- `appstore/`: materiale til App Store-siden.

## Bygg

Prosjektet bruker [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). `project.yml` er kilden til prosjektoppsettet, så endringer i byggeinnstillinger gjøres der og ikke direkte i Xcode. Skriptene under genererer Xcode-prosjektet på nytt hver gang.

```sh
./build.sh          # sjekk-bygg for iOS uten signering, trenger ingen simulator
./build.sh sim      # bygg og start appen i en iPad-simulator
open Stomacher.xcodeproj
```

For å kjøre på iPad trengs et utviklerteam med iCloud-tilgang (se `Stomacher/Stomacher.entitlements`).

## App Store

Tekster, personvernerklæring, sjekkliste og skjermbilder ligger i `appstore/` (se `appstore/README.md`). `./screenshots.sh` lager skjermbildene i iPad- og iPhone-simulator.

## TestFlight

`./release.sh [ny-versjon]` bygger og laster opp et testbygg: den starter appen i simulatoren (du bekrefter ut fra skjermbildet), arkiverer et signert release-bygg og laster det opp til App Store Connect etter at du har bekreftet. Bygget dukker opp i TestFlight. Skriptet sender aldri noe til App Store-gjennomgang.

- Versjonen settes i `project.yml`; byggnummeret er et tidsstempel, så det øker alltid.
- Signering og opplasting bruker Apple-kontoen som er logget inn i Xcode (Settings > Accounts); ingen API-nøkkel trengs.
- `SKIP_SIM=1` hopper over simulatoren, `SKIP_UPLOAD=1` stopper etter at `.ipa` er laget i `build/ipa`.

Engangsoppsett: logg inn i Xcode med kontoen som har tilgang til teamet. `release.env` er valgfri (se `release.env.example`, f.eks. `SIM_DEVICE`). Appen må finnes i App Store Connect med bundle-ID `no.abrahamsen.stomacher`.
