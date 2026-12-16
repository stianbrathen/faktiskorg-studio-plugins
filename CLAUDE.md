# faktiskorg-studio-plugins

Statisk plugin-register for Faktisk Studio. Serveres via `raw.githubusercontent.com` — ingen backend.

## Viktig: repoet er offentlig

Alt her kan lastes ned av hvem som helst. **Lisensierte fonter (Neue Haas Grotesk / Haas Grot Text) skal aldri inn i en bundle** — hent dem fra Macen med `local()` i CSS. `release-plugin.sh` stopper bundler med innebygd font. Historikken ble skrevet om 16.12.2026 for å fjerne NHG fra some-bilde 0.1.1–0.1.2: gamle kloner (bl.a. `~/faktiskorg-studio-plugins`) skal ikke brukes til push. De gamle commitene `7879bc9` og `dd9c7bd` kunne fortsatt hentes via SHA hos GitHub; fjerning er bedt om i GitHub Support-sak #5160606 (16.12.2026).

## Repo-oversikt

- **`registry.json`** — Sannhetskilden for hvilke plugins Studio kan installere. Studio poll-er denne.
- **`build-bundle.js`** — Script som pakker en plugin-mappe fra Studio-repoen til én JSON-fil.
- **`verify-registry.js`** — Sjekker at registry og bundles er konsistente (kjør etter push).
- **`release-plugin.sh`** — Automatiserer hele release-flyten (sync-shared → build → registry-update → commit → push → verify).
- **`plugins/<id>/<versjon>/bundle.json`** — Bundlet plugin, referert via `bundleUrl` i registry.json.
- **`plugins/<id>/`** — Alle versjoner av hver plugin i separate mapper.

## Delte filer på tvers av plugins

Kanonisk kilde for delte filer (feks `embed-tokens.js`) ligger i `../Faktisk Studio/plugins/_shared/`. Se den mappens README.md.

`release-plugin.sh` synker automatisk før hver bundling. Kan også kjøres manuelt:
```bash
node ../Faktisk\ Studio/plugins/_shared/sync-shared.js
```

## KRITISK REGEL

**registry.json OG bundle.json må pushes SAMMEN. ALLTID.** Bundle uten registry-oppføring betyr Studio ser ingen oppdatering.

Vi har opplevd flere uker der bundles ble pushet men registry.json ble glemt lokalt. Sjekk alltid `git status` og `git diff registry.json` før commit. Bekreft push via curl til raw-URL etterpå.

## Plugins som bygges fra en kildefil (Presentasjon)

Har en plugin `../Faktisk Studio/scripts/<id>/lag-plugin.py` og `prototype.html`, er den ferdige `plugins/<id>/index.html` bygd fra dem og skal aldri endres direkte. `release-plugin.sh` bygger den på nytt før publisering og stopper hvis resultatet er ulikt (fanger direkte endringer, som presentasjon 0.1.85/0.1.86). Rett i kildefila og bygg på nytt; bare unntaksvis `IGNORER_KILDE=1 ./release-plugin.sh …`.

## Standard release-flyt (foretrukket: bruk scriptet)

**Forutsetter:** koden er endret i `~/Dokumenter lokalt/Faktisk prosjekter/Faktisk Studio/plugins/<id>/` og `manifest.json` er bumpet til ny versjon.

```bash
cd ~/Dokumenter\ lokalt/Faktisk\ prosjekter/faktiskorg-studio-plugins
./release-plugin.sh <plugin-id> <versjon> "<changelog>"
```

Scriptet håndterer alt: bygger bundle, oppdaterer registry.json (versjon + bundleUrl + changelog + updatedAt), viser git status for bekreftelse, commit + push, verifiserer via raw-URL. Fanger opp de vanligste feilene før commit (manifest-mismatch, manglende mappe, feil versjons-format).

## Manuell fallback

Hvis scriptet feiler eller du trenger fin-kontroll:

```bash
cd ~/Dokumenter\ lokalt/Faktisk\ prosjekter/faktiskorg-studio-plugins

# 1) Bygg bundle
node build-bundle.js \
  "../Faktisk Studio/plugins/<id>" \
  "./plugins/<id>/<versjon>/bundle.json"

# 2) Oppdater registry.json manuelt (versjon + bundleUrl + changelog)

# 3) Sjekk at BEGGE er med
git status

# 4) Commit + push
git add -A
git commit -m "<id> <versjon>: <beskrivelse>"
git push

# 5) Verifiser
curl -s https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/registry.json | head -20
```

## Registry-entry-mal

```json
{
  "id": "<plugin-id>",
  "name": "<Visningsnavn>",
  "version": "<versjon>",
  "description": "<kort beskrivelse>",
  "minStudioVersion": "0.2.0",
  "bundleUrl": "https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/plugins/<id>/<versjon>/bundle.json",
  "changelog": "<hva som endret seg i denne versjonen>"
}
```

**Fra 18.11.2026:** `release-plugin.sh` setter `minStudioVersion` fra manifest.json, og lager registry-entry fra manifestet ved første release (med `beta`/`betaUsers` hvis pluginen er beta). Etterpå styres betatilgang i registeret (Studio › Admin), og scriptet rører ikke de feltene.

`minStudioVersion` bumpes bare hvis pluginen krever nyere Studio-features (feks `openLabrador`-IPC krever 0.5.2+).

## Batch-release (flere plugins samtidig)

Om du oppdaterer flere plugins i én runde (feks token-endringer på tvers), pass på:
- Bygg ALLE bundlene før commit
- Oppdater ALLE registry-entries før commit
- Én commit med alle endringer, én push

Se `~/.../memory/faktisk_studio_release_workflow.md` for eksempel-kommandokjede.

## Verifisering etter push

```bash
# 1) Registry oppdatert?
curl -s https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/registry.json | grep '"version"'

# 2) Bundle nåbar?
curl -sI https://raw.githubusercontent.com/stianbrathen/faktiskorg-studio-plugins/main/plugins/<id>/<versjon>/bundle.json | head -1
# Skal svare 200 OK
```

I Studio: åpne pluginen, sjekk versjonstall i topbar. Om det står gammel versjon selv etter push → vent på CDN-cache (5 min) og sjekk igjen.

## Vanlige feilmoduser

| Symptom | Årsak | Fiks |
|---|---|---|
| Studio ser ikke ny plugin-versjon | Registry.json ikke pushet (bare bundle) | `git status` + push registry.json |
| Studio ser gammel versjon på raw URL | CDN-cache | Vent 5 min, eller `?cachebust=$(date +%s)` |
| Bundle bygging feiler | Feil sti til plugin-mappe | Bruk absolutt eller korrekt relativ sti |
| Studio installerer men crasher | `minStudioVersion` er høyere enn kjørende | Bump Studio eller senk `minStudioVersion` |

## Relaterte repoer

- **`Faktisk Studio`** — Selve Electron-appen. Se dens CLAUDE.md for Studio-release-flyt.

## Riktig klone

Bruk **denne** mappa: `~/Dokumenter lokalt/Faktisk prosjekter/faktiskorg-studio-plugins`.
`~/faktiskorg-studio-plugins` (rett i hjemmemappa) er en gammel klone av samme GitHub-repo, stående på
«Parallax v0.3.2» fra 1.7.2026 — 129 commits bak per 10.11.2026, uten CLAUDE.md og release-skript,
og uten egne endringer (bare .DS_Store). Ikke bygg, commit eller push derfra.

## Verifisering

- **Verifisering** 0.2.0 (første utgave, publisert 10.11.2026) og 0.3.0 (tekst: AI-chat-rester, usynlige tegn, Word/PDF-metadata, ingen AI-score); kilde i `../Faktisk Studio/plugins/verifisering/`: sjekk av
  video og bilder for C2PA, XMP/EXIF, metadata, kanter/forskjellskart, parallakse, lyd og leppesynk, sol, tekst over tid, bildesøk.
  Bundle ca. 512 KB, bare tekst. Modellene (MediaPipe) lastes ned ved første bruk, ikke i bundlen.
  Status og lærdom: `../Faktisk Studio/docs/verifisering_plugin.md`. Registry-oppføringen ble lagt til for hånd før første release.
