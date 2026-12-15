# Nerdelandslaget: Riket

A WoW: Forever addon by Neophyte (the user, Vebjørn) for every guild with "nerd" or "nørd" in its
name. It puts one shared guild chat, Members, Professions with recipes, a Discord tab and a
promote button into the guild window (J). Xnik's Dungeon Finder ships with it.

- GitHub: iamweb92/Nerdelandslaget-Riket (public, All Rights Reserved).
- CurseForge: project 1832628, slug `nerdelandslaget-riket`. Files are named "Nerdelandslaget: Riket X".
- The user writes in Norwegian. Answer in Norwegian, short and to the point.

## Rules

- **Ask before publishing.** Pushing code to main is fine. A GitHub release, a CurseForge upload or
  a change to the CurseForge page needs the user's clear yes for that release, in this session.
  Push only work that is ready: the daily job builds from main, so an update from Xnik takes
  whatever is on main out to the players.
- **Verify installs.** Riket is installed only when `tools/install.ps1` has printed
  "ALL n FILES MATCH". Never say it's installed on the strength of a copy alone.
- **UI changes:** show mockups or options before coding, and let the user pick one. Collect small
  tweaks and release them together, not one release per tweak.
- **The Dungeon Finder's maker is called Xnik** in the game, in the UI and in the docs. Internal
  names keep "hans" (`hans.lock`, `hans-suite.yml`, `HANS=`). His repo is
  xn1k/nerdelandslaget-addons; he allowed it to be bundled. His code is never changed.
- **Secrets:** CF_API_TOKEN is a GitHub secret. Never print it, ask for it or handle it. Never
  commit `nerdelandslaget-signeringsnokkel.json` or put it in memory.
- The admin character is "Sexy Neophyte" (`PR.ADMINS` in Promote.lua).

## Layout

`Nerdelandslaget_Riket/` holds the addon. The TOC sets interface 16001 and the version. Files load
in this order:

- `Core.lua`: settings, the send queue, the hidden channel `NLRiketNet` (prefix `NLRIKET1`) and
  the relay election. The protocol (H C O F G N P K Q W X M E T S V U B A; S V U in Verify.lua, B A for battlegrounds) is documented at the top.
- `Chat.lua`: the other guilds' /g.
- `Members.lua`: online and offline lists, and classes.
- `Promote.lua`: the secure promote button. Fersking becomes Spiller when the guild note holds a
  name; professions, classes and roles don't count. Also the red cross after a name in Members:
  shift-click removes that player from the guild (/gremove on its own secure button), shown to
  ranks that may remove (CanGuildRemove), on members below their rank, and to the admin.
- `Professions.lua`: professions and recipes.
- `Verify.lua`: Discord verification, a special feature off until a guild master or rank 1 (or the
  admin) turns it on for the guild. Codes from Riket's Discord bot (not built yet) are checked with
  RSA-2048 in plain Lua against `V.KEY`, which stays nil until the bot's key pair exists. Only the
  public modulus goes in the code; the private key is a secret like CF_API_TOKEN.
- `UI.lua`: everything in the J window: pages, side tabs and the suite tab.

Other files:

- `tests/riket_test.lua`: an offline harness that fakes the WoW API and runs many clients in
  several guilds.
- `build.sh`: compiles and checks Xnik's Lua, runs the tests, then zips three folders into `dist/`.
- `hans.lock`: Xnik's commit that ships.
- `tools/`:
  - `install.ps1`: installs into AddOns and verifies.
  - `curseforge_upload.py`: used by CI.
  - `lfg_icon.py`: draws `media/lfg128.tga`.
  - `make_round.py`: draws the NL icons.
  - `jul_flipbook.ps1`: makes `media/jul.tga` (Stian Blipp's Christmas GIF, every frame in a
    row; `-Round`: round in a gold ring) and prints the numbers for `XMAS` in UI.lua. Shown
    1 December to 6 January.

## Commands

```
luajit tests/riket_test.lua Nerdelandslaget_Riket                 # the tests
HANS=build/hans luajit tests/riket_test.lua Nerdelandslaget_Riket  # with Xnik's real code (build.sh fetches it)
./build.sh                                                         # tests + zip (bash, luajit, zip)
powershell -ExecutionPolicy Bypass -File tools/install.ps1         # install Riket into D:\Spiill\...\AddOns
powershell -ExecutionPolicy Bypass -File tools/install.ps1 -WithSuite   # and Xnik's suite at hans.lock
```

- Without luajit on Windows, push and let the "Tests" workflow run them; read the result with
  `gh run list`.
- Every change gets tests in `tests/riket_test.lua`. Check that a new test fails against the old
  code.

## Release (after the user's yes)

1. Bump `## Version` in the TOC, commit and push. CI ("Tests") must pass.
2. Run the release workflow with a Norwegian changelog. It builds, makes the GitHub release
   `v<version>-nl<xnik version>-<sha7>` and uploads to CurseForge:
   `gh workflow run hans-suite.yml -f notes="<endringslogg>" -f curseforge=true`
   (or Actions → "Xnik's suite" → Run workflow). `curseforge=false` gives a GitHub release only.
3. Check the result: the run's steps, the release's zip, and on authors.curseforge.com that the
   new file is "Under Review" or "Approved".

The same workflow runs daily at 05:23 UTC. When Xnik has pushed, it updates `hans.lock`, releases
and uploads on its own. `curseforge-check.yml` tests the token without uploading anything.

## The game

- WoW: Forever uses the Mainline 12.x API with Midnight's secret values. Pass everything the game
  returns through `R.Plain` / `R.IsSecret` before comparing or doing arithmetic on it.
- Taint:
  - Addon code must not write to Blizzard's tables or call functions that create state there.
    For example, use `ChatHistory_GetChatType` (read-only) and never `ChatHistory_GetAccessID`.
  - `SetItemRef` is called only for the `SAFE_LINKS` in UI.lua. Trade links opened from addon
    code break the profession window.
  - Protected actions go through a secure macro button that is changed only out of combat.
- Blizzard's UI code for Forever is in Gethe/wow-ui-source, branch `forever`. Clone it with
  `--depth 1 --filter=blob:none --sparse` and use `git sparse-checkout add <dir>` or
  `git show HEAD:<path>`. Never `git grep HEAD` in that clone, because it downloads every file.
- Nørdelandslaget is Horde on another realm, so channels can't reach it.
- The rank names are exactly Kaptein, Fersking and Spiller.
