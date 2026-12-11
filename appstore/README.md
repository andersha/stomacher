# App Store-utgivelse

Alt materialet til App Store-siden ligger her. Tekstene følger mappeoppsettet til fastlane `deliver`, men fastlane trengs ikke: lim dem inn i App Store Connect.

- `metadata/no/` og `metadata/en-US/`: navn (maks 30 tegn), undertittel (30), nøkkelord (100), promotekst (170), beskrivelse (4000) og «Nytt i denne versjonen».
- `personvern.md`: utkast til personvernerklæring. Fyll inn klammene og legg den ut på en offentlig nettside.
- `screenshots/` (ikke i git): lages med `./screenshots.sh`.

## Skjermbilder

```sh
./screenshots.sh                      # alle .stom-filer i eksempler/
./screenshots.sh mønster1.stom ...    # bestemte filer
```

Skriptet bygger appen for simulator, åpner hvert mønster i 13" iPad og 6,9" iPhone og tar tre bilder per mønster (oversikt, med sidepanel og nærbilde) pluss hjelpesiden. Bildene er JPEG uten alfakanal i størrelsene App Store krever (2064 x 2752 og 1320 x 2868). App Store skalerer dem ned til mindre skjermer. Maks 10 bilder per enhet; velg de beste. Bruk gjerne 2–3 ulike mønstre for variasjon.

Appen tar imot startargumentene bare i Debug-bygg (`-screenshotFile`, `-screenshotZoom`, `-screenshotSidebar`, `-screenshotHelp`), så de følger ikke med i App Store-bygget.

## Sjekkliste

Ferdig i koden:

- [x] App-ikon 1024 x 1024 uten alfakanal (Xcode lager resten av størrelsene)
- [x] Personvernmanifest `Stomacher/PrivacyInfo.xcprivacy`: ingen sporing, ingen innsamlede data, begrunnelser for UserDefaults og fildatoer
- [x] Eksportsamsvar: `ITSAppUsesNonExemptEncryption = NO`, så App Store Connect slutter å spørre om kryptering
- [x] Bygges med Xcode 27 / iOS 27 SDK (krav: iOS 26 SDK eller nyere)
- [x] Ulagrede endringer lagres når appen går i bakgrunnen
- [x] iPhone åpner på lerretet (før var lerretet utilgjengelig på iPhone)

Gjøres i App Store Connect (bare Anders):

- [ ] Personvern-URL (påkrevd): legg ut `personvern.md`, f.eks. på GitHub Pages
- [ ] Støtte-URL (påkrevd): en enkel side eller e-postlenke
- [ ] App-personvern («nutrition label»): velg **Data Not Collected**
- [ ] Aldersgrense: svar «nei» på alt i spørreskjemaet, som gir 4+
- [ ] Kategori: primær **Grafikk og design** (eller Livsstil). `project.yml` sier i dag *education*, det påvirker ikke App Store-kategorien
- [ ] Pris og tilgjengelighet: gratis eller betalt, og hvilke land
- [ ] Opphavsrett, f.eks. «2026 Anders Abrahamsen»
- [ ] EU-forhandlerstatus (DSA): erklær om du er næringsdrivende eller ikke
- [ ] Kontaktinfo til gjennomgangen. Appen har ingen innlogging, så demokonto trengs ikke
- [ ] Sjekk at navnet «Bringeduk – mønsterdesign» er ledig
- [ ] Versjonsnummer: vurder 1.0.0 for første offentlige versjon (`./release.sh 1.0.0`)
- [ ] Velg et TestFlight-bygg på versjonen og send til gjennomgang
