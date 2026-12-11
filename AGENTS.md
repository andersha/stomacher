# AGENTS

- Dette er en SwiftUI-prototype for å tegne bringeduk-mønstre på et rutenett.
- Følg eksisterende SwiftUI-/modellstruktur: visninger i `Stomacher/Views`, dokument- og appstate i `Stomacher/Models`, PDF-eksport i `Stomacher/Export`.
- Appen har en hjelpefunksjon i UI-et. Når funksjoner, verktøy eller arbeidsflyter legges til, endres eller fjernes, skal hjelpeteksten oppdateres samtidig.
- Gjennomgangen ved første oppstart (`Stomacher/Views/TourOverlay.swift`) bruker de faktiske knappenavnene og antar at «?» ligger ytterst til høyre i toppmenyen. Oppdater stegtekstene når sidepanelet, toppmenyen eller statuslinjen endres.
- Prosjektet bruker XcodeGen. `project.yml` er kilden; ikke endre byggeinnstillinger direkte i `project.pbxproj`.
- Verifiser med generisk iOS-build, ikke CoreSimulator: `./build.sh` (regenererer prosjektet og bygger uten signering).
- `./release.sh` laster opp til TestFlight. Ikke kjør den uten at Anders ber om det.

- Ikke bruk `-sdk iphonesimulator` som standard i Codex; CoreSimulator er ofte utilgjengelig og gir falske feil.
- Bevar `.stom`-formatet bakoverkompatibelt når dokumentmodellen endres.
