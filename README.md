# Toy Unbuilder for iPhone and iPad (Godot 4.8)

The same game as `../toy-unbuilder` (the web version): 500 levels, 22 toys, 7 twists, 176 surprises.

**Play it on this PC** (from this folder): `..\tools\godot\Godot_v4.8-stable_win64.exe --path .`
**Change it in the Godot editor:** `..\tools\godot\Godot_v4.8-stable_win64.exe -e --path .`

## Getting it onto an iPhone without a Mac
Apple's build tools only run on a Mac, so `.github/workflows/ios.yml` builds the app on one that GitHub provides.

1. Put this folder in a GitHub repository (this folder must be the top level). Each push runs the checks and builds the app unsigned, which needs no Apple account.
2. To share it, join the Apple Developer Program (paid yearly). Then
   - on developer.apple.com/account, under Certificates, Identifiers & Profiles, register an App ID (the bundle id) and your iPhone under Devices; signing needs at least one device
   - on appstoreconnect.apple.com, add the app with that bundle id, and under Users and Access > Integrations make a team API key with **Admin** access (App Manager keys are reported to fail with "Cloud signing permission error")
3. In the GitHub repository, Settings > Secrets and variables > Actions, add
   - variables: `APPLE_TEAM_ID` (10 characters), `BUNDLE_ID` (for example `com.yourname.toyunbuilder`)
   - secrets: `ASC_KEY_P8` (the text of the key file), `ASC_KEY_ID`, `ASC_ISSUER_ID`
4. Actions > iOS > Run workflow, tick "Send to TestFlight". Testers then install it with Apple's TestFlight app.

GitHub charges for Mac time in private repositories once the monthly allowance is used; public ones are free, but anyone can read them.

## What is where
- `scripts/rules.gd` puzzle rules, `main.gd` 3D play and game flow, `ui.gd` flat graphics, `shapes.gd` toy shapes, `art.gd` pictures, `sound.gd`, `ads.gd`
- `data/`, `sounds/`, `tests/games.json` are made from the web version: `node tools/export-data.mjs`
- `ads.gd` shows a built-in 5-second test advert. A real one needs an ad network's Godot plugin; only `watch()` has to change.

## Checks
- `sh tests/run.sh` replays 1,500 games recorded from the web version and compares every step, and checks every toy's shapes
- `sh tests/look.sh <folder> home play:121 win:251 lose:20 slots:30 menus taps:3 load:1` plays the real game and saves pictures
