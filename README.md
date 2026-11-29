# Nerdelandslaget: Riket

En WoW: Forever-addon for alle guilder med «nerd» eller «nørd» i navnet: Nerdelandslaget, Nerdelandslaget II og vennene deres. Laget av Neophyte.

Alt ligger i guildvinduet (J):

- **Felles guild chat:** guild chatten i J-vinduet viser alle nerd-guildenes /g sammen, sortert etter tid. Lenker kan fortsatt klikkes.
- **Members:** egen fane med hvem som er pålogget i alle guildene, med level, guild, rank og Discord-navn. Klikk på en kolonne for å sortere. «Show offline players» viser også dem som er offline.
- **Professions:** egen fane med alle sine yrker og skill. Klikk på et yrke for å se oppskriftene personen kan, med søk.
- **Promotering:** kapteiner og høyere kan promotere alle ferskinger som er pålogget og har skrevet i guild noten til Spiller, med én knapp på Members-siden.
- **Discord:** egen fane der hver spiller skriver inn Discord-navnet sitt. Det er obligatorisk.
- **Dungeon Finder:** Xnik sitt Nerdelandslaget-addon ([xn1k/nerdelandslaget-addons](https://github.com/xn1k/nerdelandslaget-addons)) følger med, med egen fane i guildvinduet. Det er tatt med etter avtale med Xnik, i egne mapper og uendret.

## Installere

1. Last ned `Nerdelandslaget_Riket-x.y.z.zip` fra [Releases](../../releases/latest). Ikke bruk «Download ZIP» på kodesiden, for da får mappen feil navn.
2. Pakk ut zip-filen, slik at mappene `Nerdelandslaget_Riket`, `Nerdelandslaget` og `Nerdelandslaget_LFG` ligger rett i `World of Warcraft\_forever_\Interface\AddOns\`.
3. Start spillet, trykk J og skriv inn Discord-navnet ditt i Discord-fanen. Addonen gjør ingenting før det er gjort.

Mer om bruk og kommandoer står i [Nerdelandslaget_Riket/README.md](Nerdelandslaget_Riket/README.md).

## For utviklere

- `CLAUDE.md`: prosjektnotat for Claude: oversikt, regler, kommandoer og hvordan man releaser.
- `Nerdelandslaget_Riket/`: selve addonen.
- `tests/riket_test.lua`: en offline test som simulerer flere klienter i flere guilder. Kjør den med `luajit tests/riket_test.lua Nerdelandslaget_Riket`.
- `build.sh`: lager zip-filen som legges ut under Releases: Riket, og Xnik sitt addon slik det var på commiten i `hans.lock`. Den sjekker at Xnik sine filer kompilerer og kjører testen med addonet hans lastet.
- `hans.lock`: hvilken commit av Xnik sitt addon som er med.
- `.github/workflows/hans-suite.yml`: sjekker Xnik sitt repo hver morgen. Har det kommet noe nytt, oppdaterer den `hans.lock`, bygger en ny zip og lager en release. Finnes hemmeligheten `CF_API_TOKEN` (Settings → Secrets and variables → Actions), lastes zip-filen også opp til CurseForge (`tools/curseforge_upload.py`). «Run workflow» under Actions kjører den med en gang. Skriver du noe i feltet «notes», blir det en vanlig Riket-release: teksten blir endringsloggen på GitHub og CurseForge. `.github/workflows/curseforge-check.yml` sjekker at CurseForge godtar nøkkelen, uten å laste opp noe.
- `tools/install.ps1`: installerer Riket i AddOns-mappen på Windows og sjekker at hver fil er lik (`powershell -ExecutionPolicy Bypass -File tools\install.ps1`, med `-WithSuite` også Xnik sitt addon, og `-AddOns <mappe>` for en annen mappe).
- `.github/workflows/test.yml`: kjører testene og prøver `install.ps1` på Windows ved hver push.
- `tools/make_round.py`: lager de runde NL-ikonene i `media/`.
