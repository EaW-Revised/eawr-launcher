# eawr-launcher

The mod manager and launcher for Empire at War Revised (EAWR): profiles, load order, file conflicts, the
record view and Workshop hand-off. It is a Godot 4.7.2 project with typed GDScript screens, and it runs on the
same Godot runtime the game ships.

## Start EAWR from Steam (prototype)

Off by default, Windows, Steam edition. The tick appears only when the EAWR folder holds `eawr_steam_start.exe`,
which no release packages yet. On: the manager copies the game's `runme2.exe` (what Steam starts for Forces of
Corruption) to `runme2.eawr-original.exe`, puts the stand-in in its place and writes `runme2.eawr.json` and
`Restore Steam launch (EAWR).cmd` beside them. Off, or the script, puts the original back. When Steam has put its own
file back (update or Verify integrity) the manager asks once whether to set it up again. Deleting the EAWR folder
leaves Steam working: the stand-in then starts the kept original. A stand-in is recognised by a mark inside the file,
so it is never kept or restored as the original, and the kept original is removed only once `runme2.exe` is seen not to
be a stand-in. See `project/src/manager/steam_start.gd`.

While it is on, Steam's Play always opens the launcher, also with mods in the game's Steam launch options
(`STEAMMOD=<id>`, `MODPATH=<folder>`). The launcher selects the profile with exactly those mods in that order, or makes
a new one called "From Steam launch options" (with a number when the name is taken), says so in the message line and
waits for Play. A profile with a mod that is not installed is selected too, and Play then names the mod. Only when no
profile has all the mods are those that are not installed named and left out. See
`project/src/manager/steam_options.gd`.

## Linux AppImage recovery

If an update cannot start and automatic recovery does not restore it, look beside your AppImage for a file with the same name followed by `.previous`. Close the launcher, move the current AppImage aside, then rename the `.previous` file to the original AppImage name, make it executable if needed, and start it.

## macOS

EAWR's app starts this launcher from `Contents/Resources/launcher` through the native launcher in `Contents/MacOS`. It behaves as on
Linux (`HostPlatform.posix`), with two differences: process data comes from `ps`, because macOS has no `/proc`, and it does
not install updates. It checks for them as on the other systems, offers only releases that carry `update-manifest-macos.json`, and opens
the release page; the player replaces the app by hand (`docs/design/updater.md`, section 16).

## Relation to the game repository

The game repository owns everything whose answer must equal the engine's: mod discovery, chain resolution,
the profile file format, the load check, file and record indexes and identity codes. It exposes them through
`eawr_mods_service`, a local process the launcher starts and talks to over stdin and stdout (JSON lines).

- **The protocol is the only contract.** The launcher holds no C++, parses no game data and never writes a
  profile file itself; it shows the finished rows the service returns. The wire format is
  `docs/mods-service-protocol.md` in the game repository (`eawr-mods-protocol` 1.x).
- **Releases are pinned in pairs.** This repository releases a project zip with a manifest and SHA-256. The game
  release pins one launcher artifact by version and digest, bundles it as `launcher/`, and starts it with
  `--path launcher`. Players always get a launcher and a service that were tested together.
- The design is `docs/design/mod-manager.md` in the game repository.

## Layout

| Path | What |
|---|---|
| `project/` | The Godot project. This folder is what the release zips. |
| `project/main.tscn`, `project/src/main.gd` | Starts the service and connects the manager screens and game launcher. |
| `project/scenes/manager.tscn`, `project/src/manager/` | First run, profiles, layer rows, launch settings and Play. |
| `project/src/service/` | `ModsServiceClient`, the `ServiceTransport` interface, `PipeTransport` (real service), `ReplayTransport` (fake service from a transcript), protocol constants. |
| `project/theme/` | The UI theme. |
| `project/data/known-chains.json` | Reviewed Workshop chains (ids and names only); format in `known-chains.schema.md`. |
| `project/tests/` | GDScript tests (`test_*.gd`), the runner scene and `transcripts/`. Not shipped. |
| `tools/` | `lint.py`, `run_tests.py`, `release.py` and their own tests (Python 3, standard library only). |
| `docs/gdscript-style.md` | The GDScript rules. |

## Running

The main scene takes these arguments (after `--`):

- `--eawr-mods-service <exe>`: the service to start. Without it the launcher shows "Service not found".
- `--eawr-mods-replay <transcript.jsonl>`: replay a transcript instead of running a service (tests, demos).
- `--eawr-steam-mods "STEAMMOD=<id>|MODPATH=<folder>"`: the mods of Steam's launch options, first = highest priority.
- `--eawr-game-root <dir>`: optional installation hint passed to `game.find`.
- `--eawr-launch-loop <next-action path>`: atomically write the launch-profile action to the supplied launcher
  user-data path and quit successfully. EAWR's launcher then starts the game.
- `--eawr-godot <exe> --eawr-game-project <dir>`: without a launch loop, start the game directly without a
  console window and keep the manager open. Layer roots stay leaf first in one `--eawr-mod-root` argument.
- `--quit-after-frames <n>`: quit with exit code 0 after `n` frames (headless smoke test).

```sh
<godot> --path project -- --eawr-mods-service <path to eawr_mods_service>
```

The manager and the game each keep only their own window place; Play passes the game no screen hint. The manager
saves its rectangle under `window:main` in its own settings and restores it at the next start; the only thing it
takes from the game is the monitor the game last used (the monitor line of the game's `eawr-window.cfg`, never its
size or position). The manager never moves itself to another monitor: a saved place is restored where it was, and
only a first run (or a saved place whose monitor is gone) with two or more monitors opens on another monitor than
the game's (the primary one stands in until the game has run, or when its monitor is gone). At Play the manager
window is left alone: it keeps its size, position, monitor and state (never moved, resized, minimized or hidden).
A stored manager rectangle that is the game's own window (the same top-left corner as the game's saved window
position and a size its windowed size explains) is not a place the player gave
the manager: it is not restored, and a manager window that has that rectangle is not stored. A maximized manager
still opens maximized, and the game's rectangle is dropped from its stored value. Without the game's windowed size
nothing matches, and on Linux a game position of 0,0 matches nothing (Wayland has no window positions). Both game
files are read only for this and for the monitor line; the manager never writes them. When the manager window changes
size (once the size has settled) or focus, when it was moved (checked once a minute) and in the once-a-minute idle
line, the manager window's rectangle is written to its Godot log
(`eawr-mods: window ... rect=x,y,WxH ... game=true|false`), so a window that is ever moved by something else leaves a trace.
An additional instance's game keeps its own window place in that instance's folder, and Play for it reads that one.

On Windows a zone tool such as PowerToys FancyZones can move new windows to "their last known zone". It remembers one zone
per program file, and the manager and the game are the same engine file, so it moves the manager to the game's zone just
after it opened, which can look maximized. For three seconds from its first frame the manager window (and the popped-out
tabs) is therefore watched: moved in one jump by another program, it is put back where it was, once, and the Godot log says
`eawr-mods: window put back to ...`. A drag, a maximize or a later zone key is the player's own and stays.

In the Windows player package, closing the manager ends its session's games, mods service and helpers.
If a window stops responding for about fifteen seconds (a shorter stall that recovers raises nothing), **Force close** appears in the Running panel and in a separate native window;
it ends the whole session and loses unsaved progress. The separate window remains usable if the manager's
own window hangs. The native supervisor decides a window is hung when it does not answer a timed no-op message; it
does not use Windows' `IsHungAppWindow`, which flags any idle Godot 4.7 window although it answers at once.
`project.godot` sets `accessibility/general/accessibility_support=0` (auto: only while a screen reader runs). Do not set
it to always on: the engine's accessibility bridge then aborted the launcher (exit code 3221226505, 0xC0000409) when an
update was offered while any program that reads windows was running (`tests/test_window_responsiveness.gd`). A game that exits with GPU-reset code 74 reports **The game stopped: GPU reset**.
On Windows the launcher draws through ANGLE (`rendering/gl_compatibility/driver.windows="opengl3_angle"`): the same
Compatibility renderer on Direct3D 11. After a GPU timeout the engine's native OpenGL driver could block in its next
buffer swap and never return, which froze the window; through ANGLE a removed device is reported instead.
`gl_compatibility/fallback_to_native=true` keeps native OpenGL as the fallback, so a machine where ANGLE cannot start
still opens the launcher. Keep both settings (`tests/test_renderer_settings.gd`).
The native supervisor supplies `--eawr-watchdog` and `--eawr-watchdog-token`; standalone Godot development
runs do not have this process containment. Update restarts pass through the native supervisor so the
replacement session is contained too.

While a game is starting or running (a stay-open launch, or any other instance) and this window is not
focused or is minimized, the launcher idles (`src/idle_governor.gd`): the main loop runs in low-processor mode and
wakes four times a second, nothing is redrawn unless something changes, and the Workshop change poll
(`mods.changes`) stops. The per-second state-file polls, the lock poll and every request the user starts still
work, and focusing the window or the game exiting returns the normal loop rate. The mods service process is
never touched: it only answers requests. A smoke line `eawr-mods: idle mode=unattended|attended` is printed on
every change.

**Workshop > Add from zip...** unpacks a mod zip into the game's own Mods folder (`<game>/corruption/Mods/<name>`,
never the Steam workshop folder). The zip is checked before anything is written: it must hold a `Data` folder or a
`modinfo.json` at its root or one level down, and it is refused when an entry has an absolute or `..` path, a drive
letter, a backslash, a link, a password, or a size over 1 GB per file / 8 GB in all. A name that already exists asks
Cancel / Keep both (`Name 2`) / Replace; there is no undo. The result line says where it went and offers
"Add to this profile" (the order still needs Save). Code: `zip_mod_check.gd`, `zip_mod_import.gd`,
`zip_import_controller.gd`.


**Compare and Edit as patch** (Advanced mode, Conflicts tab). Double-click on a file compares the copy the game uses
with the next weaker one (a drop-down picks others). Lua and XML count only functional changes: layout, line ends,
byte order marks and comments are ignored ("Show comment changes" counts comments). `.dat` text databases show the
added, removed and changed keys, sounds (wav, mp3, ogg) open in the system's player from a temporary copy (IMA ADPCM converted to
PCM), other files show their sizes. **Edit as patch** has the service copy the chosen files into the profile's patch
mod under `<game>/corruption/Mods`, adds that mod at the bottom of the load order (no load check starts by itself) and opens up to five copies in the
program set under **Preferences > Edit files with** (more open the folder). Mod files are never run or opened by their
file type: without a chosen program only plain data files (lua, xml, txt, rc, ini, cfg, json, csv) open, in the system's
text editor, and anything else opens the folder. It asks above 20 files or 50 MB and warns
once that a patch hides later mod updates and likely breaks multiplayer matching. Needs a service with protocol 1.18.
Code: `project/src/diff/`.

With no profiles, first run offers one profile per playable item and Unmodded FoC. Create selected saves
through the service; Skip opens the empty profile list. New chooses a playable item (or unmodded), Copy
creates a new profile id, and Rename and Delete affect profiles only. Refresh re-runs discovery. The layer
table shows the service's leaf-first rows, provenance and state, followed by fixed FoC and EaW rows.
Save launch settings writes the selected profile through the service; Play saves the current settings before
handing off. Front end is the supported launch mode for this milestone. Render thread and FPS are profile overrides.
The engine applies the profile's FPS override through `video.frame_rate_limit`: 0 means unlimited, -1 means
display refresh, and Use my setting keeps the player's in-game setting. "Fog of war: off" is a per-profile launch option saved as `launch.no_fog` (written only when on) that the
game turns into `--eawr-no-fog`: every unit and the whole galaxy are drawn for the local player. It is a convenience,
not how the original game plays, and the game refuses it in multiplayer. It needs a game build whose service knows `launch.no_fog`. "Rendering engine" (Windows only) is a per-profile launch option saved as `launch.render_driver` (written only for Direct3D 12) that the game turns into the engine argument `--rendering-driver d3d12`, before `--`; Default is the game's own Vulkan. Direct3D 12 needs Windows 10 or newer and a graphics card with Direct3D feature level 12_0. The first Direct3D 12 start is slower than a Vulkan start while the graphics cache is built (later starts are not). The game's last start (API and graphics card, read from the engine banner in its `godot.log`) is listed in About's Copy details, not on the Launch tab. It needs a game build whose service knows `launch.render_driver` (protocol 1.17). New/Create send only id, name and resolved layers; the service returns
the complete profile with its format and launch defaults.

**Launch arguments** on the Launch tab are saved locally by profile ID in `launcher-settings.json` when you
save launch settings or press Play. Use quotes for values with spaces, for example
`--eawr-frame-diag-csv "my folder/frames.csv"`. Leave the field empty for the usual start. The launcher
blocks unrecognised `--eawr-*` switches so a diagnostic run cannot bypass your saved game settings.
Use two hyphens for EAWR switches. The game may ignore other text. Enter up to 64 arguments without
control characters, at most 2048 UTF-8 bytes each and 8192 bytes in total. For direct starts and additional
instances on Windows, avoid empty values, literal double quotes and trailing backslashes.
The native launcher needs support for the optional `arguments` array in the `launch-profile` request.
Older native launchers ignore that array.

"Game files" is a per-profile launch option saved as `launch.game_data`. The Steam version has a patch that the disc and GOG
versions do not have, and all players of a multiplayer game need the same files:

| Choice | Saved as | What the game does |
|---|---|---|
| As installed | `installed` (the service stores nothing) | uses the files that are there |
| Play with disc and GOG players | `shared` | leaves out the game's own two patch archives; mods are unchanged |
| Use my Steam game's patch | `steam-patch` | a disc or GOG game uses the patch of the Steam version on the same computer |

The row needs a service with `gamedata.report`; with any other service it is hidden and nothing is sent. The same service names the
edition in the header line (`game.find`: `edition`, `patched`, `steam_patch`). For a profile with `shared` the launcher asks
`gamedata.report` which maps that profile plays in their older version, shows the counts below the row and lists them in a dialog.
It is information only: Play is never blocked. A direct start without the native launcher passes `--eawr-shared-files`, and refuses
`steam-patch`, because only the native launcher knows the Steam install.

A Steam install is found by itself. For a copy in another place the row has "Choose Steam folder..." while no usable one is known. The
launcher writes the folder as `steam_patches` into the native launcher's `launcher/launcher.json` and asks `game.find` again. When the
service still finds no patch, the old value comes back and a message says so.

Launcher 0.1.2 requires at least service protocol 1.1; a 1.0 service shows "needs a newer EAWR".
The manager checks the service's `launchable` result before saving or playing a mod chain, including
loaded profiles. Missing parents, downloading layers and cycles display the service diagnostics in a banner.
Profile rows show saved order provenance (`chain` or `player`); dependency-edge provenance is not stored
in profiles. The FPS checkbox "Use my setting" sends null (inherit the player's own limit); unchecked FPS values
are sent unchanged, including 0 (off) and -1 (display refresh). A service without a required capability shows
a clear banner. Lists are not virtualised in this milestone.

Layer names follow one rule everywhere (layer list, Add dropdown, suggested profiles, banners, load check
details): your own rename, then the name the service reports from the mod's modinfo, then `known-chains.json`,
then a cached Steam title, then `Workshop item <id>`. Rename and Reset name on a selected layer store the name in
`launcher-settings.json` in the launcher's user data folder; it is never written to profiles or mod folders
and names are never sent to the service (ids stay the identity). Profiles created from Suggested keep the service's alias or name as the profile name;
the known-chains name is display only.

**Look up mod names and descriptions on Steam** is on by default and can be turned off in Settings. The public
lookup sends only installed Workshop item numbers, and caches names and descriptions locally for seven days.
The cache is available offline and can be refreshed on demand. Turning the setting off stops all lookup requests
and cancels any in-flight request.

Statuses use text, and keyboard and controller focus follow the visible controls in layout order. Load checks,
and record browsing are later work. Reordering, display separators and explicit Steam Workshop links are available.

With a protocol 1.2 service advertising `chain.check`, player orders are checked with the shipped
known-chain hints on every request. Service diagnostics appear beside warnings and block saving and Play;
diagnostics cannot be accepted. Warning acceptance rechecks the exact order with the service before saving.
A protocol 1.1 service retains the explicit "order not checked" Play confirmation.

### Private test channel

The Updates strip has a third channel, **Private**, for invited testers. **Private test kits...** opens a box for the
repository (`owner/name`) and the read-only access token the owner gave you; both are stored only in the launcher's
local settings, the Private choice is greyed out until both are saved, and **Remove access** forgets them. Private lists
only releases tagged `kit-<version>` of that repository, newest first, downloads with the token (never sent to any
other host), and verifies the manifest, the archive and every file hash before installing. It is labelled "Private test
kit" with a warning, and asks before a kit older than your version is installed, before a public build replaces a kit, and
before you leave the channel while a kit is in use. Design: `docs/design/updater.md` section 13.

If an older update has lost the original folder from its rotated log, start that original folder once to migrate its old launcher and shortcut.

## Lint, test, release

All three need only Python 3 and, for the Godot steps, the Godot 4.7.2 console binary (`--godot <exe>` or the
environment variable `EAWR_GODOT`). Godot always runs headless.

```sh
python tools/lint.py --godot <godot>         # text rules + Godot compile of every script
python tools/run_tests.py --godot <godot>    # tool tests, GDScript tests, smoke runs of the main scene
python tools/release.py --version 0.1.2      # out/release/: zip, zip.sha256, manifest.json
```

- `lint.py` prints one line per finding and exits 1 if there is any. `--no-godot` runs the text rules only.
- `run_tests.py` prints `PASS`/`FAIL` per test and a `SUMMARY {json}` line, and exits 1 on any failure.
  Every Godot process it starts gets a throwaway APPDATA / XDG_DATA_HOME (deleted afterwards), so the tests'
  `user://` never is the real launcher's folder. The test scenes (`tests/runner.tscn`,
  `tests/update_integration.tscn`) refuse to start outside that sandbox: use `--filter` instead of starting them
  by hand. The run fails (`guard::real_user_dir_untouched`) if the real user folder changed during it.
- `release.py` requires `--version` to equal `config/version` in `project.godot`. The zip is deterministic:
  the same tree gives the same SHA-256.

There are no hosted CI workflows; the scripts run on our own machines.

## Transcripts

A transcript (`*.jsonl`) is a recorded session between a client and the service, one `{"dir", "msg"}` object
per line. The game repository records them from the real service; this repository copies them into
`project/tests/transcripts/` unchanged. The protocol 1.4 recordings (`hello`, `malformed`, `unknown_method`,
`model_methods`, five `chain_check_*` cases and eleven `loadcheck_*` cases) come from the game
repository's contract suite. The unchanged `model_methods_1_2` recording is retained from the prior
service for manager-order tests and explicit coverage of services without load check capabilities.
The two `files_page_*` transcripts are explicitly marked synthetic draft presentation fixtures using the
documented 1.4 result shape; they are not represented as recordings from the engine.
Manager tests compose UI request sequences with unchanged recorded response objects and assert outgoing
parameters through strict replay. Supplemental profile presentation tests use clearly marked synthetic
responses; chain-check results come from the recordings. The hello recording predates the launcher's increased
minimum minor; file replay ignores that historical request floor and client version, while the client still
validates the recorded service version. The main scene can replay a hello-only session without starting
manager requests absent from that recording.

## Clean room

This is our own code and text. It borrows ideas about what a mod manager should show, never code, text, data
formats or screens from other mod tools. Do not paste text from other tools, their documentation or Workshop
pages into this repository.

## Licence

GPL-3.0-or-later; see `LICENSE`. Code reused from other projects keeps its own licence and notices and is
listed in `THIRD_PARTY_NOTICES.md` (for example Mod Organizer 2, GPL-3.0, and TES5Edit, MPL-2.0). The game
(EmpireAtWar-Revised, MIT) is a separate program; the launcher talks to it only over the `eawr_mods_service`
stdio protocol.

With protocol 1.3 services, the manager shows load check status, cancellable stage progress and
copyable details with grouped diagnostics, requirements and a space skirmish content code for the
current game version. The load check is OFF by default: Play launches directly and never asks about an unchecked order. The Launch
tab checkbox "Check mods before playing" (saved as `check_mods_before_playing` in `launcher-settings.json`; a
missing or malformed value means off) turns the pre-Play check on, and the Load check tab's Run button runs it
on demand. With the checkbox on, PLAY asks the service whether its cached report still matches the chain and
runs a fresh check when needed; load errors or an internal check failure offer **Play anyway**
(with Return to manager focused by default), warnings continue, and Cancel returns
to the manager. During a Play check, **Skip and Play** cancels the check and launches without its
result; a Steam download still blocks Play. Protocol 1.2 services keep the existing launch flow without load check controls.


### Two-pane manager and modlist.txt

Choose a profile in the toolbar, then edit its list on the left. The list reads from the base game down: the
further down a mod is, the stronger it is, and the strongest has the highest number (higher # wins). Drag rows to
reorder them (Alt+Up/Down and the controller shoulders also work); Delete takes the selected mod out of the load
order without touching it on disk; Ctrl/Shift selects several rows. Only the display is turned this way: saved
profiles, modlist.txt (highest priority first) and the game's mod chain are unchanged.

**Advanced mode** (a tick under the profile row, off by default, kept per user) adds the base game and Revised
rows above the mods, and the Load check, Conflicts, Files and Records tabs. Without it the right side offers
Details and Launch only; a check that holds up Play then reports in a dialog (progress with Skip and Play or Cancel, the findings under "Play anyway?", or why Play did not start). The context menu is available with right-click, Menu, Shift+F10 or the controller's X button. The compact toolbar and Add… popup keep the list tall; Save/Revert sit at the right of the list toolbar.
Renaming changes a manager display name only. Opening a folder never writes mod files from the manager.

The divider between the list and the Details tabs (Details, Load check, Launch, Conflicts, Files, Records) is draggable: grab the line with the grip in the gap between them. The position is remembered per user (`launcher-settings.json`, key `ui`, `split:mods`, as the list's share of the width), keeps its proportion when the window is resized, and never leaves either side narrower than a usable width. Without a saved position the list takes about 42 % of the width. The buttons above the list stay on one row.

Details, Load check, Launch settings, Conflicts and Files are tabs on the right.
Run/cancel, advisory launch decisions and service capability checks retain their existing behavior.
The native Tree draws visible rows without instantiating a scene or control for every mod.

Import reads or accepts pasted MO2 `modlist.txt` contents. Export provides copyable text and a file under
user-data `launcher/exports/`; it never writes into a mod or game folder. Entries are strongest first:
`+name` enabled, `-name` disabled, `*name` unmanaged, and `-Group_separator` a presentation separator.
Comments beginning with `#` and blank lines are ignored. Workshop names map to numeric Workshop IDs;
local names map to exact folder basenames. Exact layer keys are also accepted. Display aliases and
online titles never change this mapping. Unknown, ambiguous, duplicate or malformed lines are listed
and the whole import is left unapplied, so resolving them cannot silently omit a requested mod.

The service still owns profile files and sees only active, managed layers, in order. A manager JSON
sidecar under user-data `launcher/modlists/` stores the full list, disabled/unmanaged rows, separators
and collapsed state. Its filename hashes the profile ID to prevent path traversal. On load, the profile
is authoritative: its layers are enabled in its order, newly present profile layers are added, and
sidecar rows absent from the profile are disabled. Deleting a profile removes its sidecar after the
service confirms deletion. Disabled rows are therefore manager state, not a new engine profile format.


A partial import keeps unlisted manager rows at the end, disabled, and reports the count.
Import replaces separator groups and collapse state; its banner reports how many existing groups were replaced. Unmanaged (`*`)
rows are unticked and marked "unmanaged, not loaded". Separators belong exclusively to the manager sidecar;
service profile saves carry `separators: []`. Copy carries the reconciled sidecar after the service confirms
the new profile. Stable separator IDs keep collapse state attached to its group when other groups are removed;
legacy index-based state migrates on load. A corrupt sidecar produces a banner and is preserved as `.bad`.

## Workshop collections and updates (0.1.6)

The layer state shows **Update available** when cached Steam `time_updated` is newer than the service's
installed Workshop timestamp. Unknown install times do not produce a badge. Refresh Steam names also
refreshes update timestamps for locally named mods. Cached results remain usable offline.

Use **Import Workshop collection** to paste a Steam collection URL or id, preview its members in collection
order, name it and save a profile draft. The existing Steam lookup setting controls both item and collection
requests; turning it off cancels pending requests and sends no new requests. Collections use the keyless
Steam endpoint; no credentials, subscriptions or downloads are performed.

Only installed roots returned by the EAWR service enter the saved profile, through `profile.save`.
Unknown and downloading members stay visible as disabled draft rows in the manager's existing list sidecar;
no paths or dependency chains are guessed. Play stays blocked while these unavailable members remain.
Install them through Steam and import again, or remove those rows before playing. Collection order is player
order and still goes through the service's order checks before Play.

## File conflicts (0.1.7)

With a protocol 1.4 service advertising `files.page`, the Conflicts tab shows a page of paths, each winning
provider and its losing providers, source kind and identical-copy flag. Select a row for the service's
candidate sizes, roles and SHA-256 values; sole providers correctly show that no digest was calculated.
Other layers appear first in the losing providers column; copies in the winner's own layer are summarized there
and remain available in the tooltip and row details. The identical flag covers all candidates in the row.
The launcher never opens mod files or computes winners, digests or conflict totals.

Layer, winner/loser/either role, extension, path text, Only conflicts and Hide identical copies filters combine
on the service. Apply filters (or press Enter in a text field) to restart paging. Filters persist per profile
in a launcher-only user-data sidecar. Its filename is the SHA-256 of the profile ID, as for the modlist sidecar,
so profile IDs never become paths. Next/Previous use opaque service cursors, with at most 64 pages of
history; refine filters or Refresh to start again. A stale cursor restarts at page one once; a second rejection
shows the service error and offers explicit Refresh. Layer-list `+` wins, `−` loses and `only` flags display service counts, with full totals in tooltips,
including the fixed game layers. Disabled or unmanaged layers have no active-chain totals.

Before an index exists, the tab offers Run load check. File requests pause during the existing load check,
profile work or unsaved order changes, and stale responses cannot replace the current profile/filter view.
Completing a check, saving/reverting the order or refreshing the profile refreshes the index display. Older
services show an Update the game message in this tab; the rest of the launcher retains its protocol minimum
minor 1. This view is informational and does not edit or hide files. Large-file streaming hashes and cheaper
service cache validation per page remain service follow-ups.

## Overwritten files in the load order and per-mod conflicts

With a protocol 1.18 service advertising `conflicts.overview` (Advanced mode only for everything but the
colours), the manager asks the service who overrides what and never works it out itself. Older services keep
the file list described above.

- Click a row to see it from that mod's side: green rows are overridden by it, red rows override it or leave
  its files never read, yellow rows do both. The **Overwritten files** column gives the file counts. A row of
  which nothing is read is struck through.
- The official patch files appear as rows under the mods, one per file name, naming whose copy is used.
- The Conflicts tab lists the files of one row (**Files of**, optionally **Against** one other) under
  **Wins over**, **Loses to**, **Never read** and **No conflicts**, as folder trees. One filter applies to all
  four, and **Hide identical copies** leaves out identical copies, including text files that differ only in
  layout or comments (compared for the shown row while the box is ticked).
- A submod that changes files with small patch files (`Data/EAWR/Patches`) **wins over** the mod whose file it patches, in the
  Overwritten files column too (mods service 1.21). **Why** names the patch ("patched by queue"), and each changed value is a row under
  the file. Two patches that set the same value are marked, with the one that wins and why. A stronger full copy of the file makes the
  patch below it lose. A patched file is never hidden as an identical copy, compares as the game reads it, and **Edit as patch**
  copies it with its changes.
- Double-click or Enter on a file compares its copies; **Edit as patch** copies the selected files into your
  patch mod.
- The load check never starts by itself: not after Edit as patch, a reorder, enabling or disabling, saving or switching profile.
  It runs from the Load check tab's button, or before Play when the player turned on "Check mods before playing".
  Until it has run for the saved order, the Overwritten files column, the official patch rows and the Conflicts tab
  are empty: the line under the load order says so ("save the order, then run the load check" / "run the load check"),
  and a **Run load check** button sits under it and in the Conflicts tab.
- **Pop out** moves the whole right-hand tab area into its own window; closing it docks the tabs again.

## Automatic Workshop refresh (0.1.8)

With service protocol 1.5, the open manager checks Steam's local Workshop metadata every three seconds while its
window is visible or focused. A new or changed item refreshes discovery automatically; the selected profile,
selected layers and unsaved order remain in place. A vanished draft layer stays marked missing with a visible notice
until you remove it. The service checks ACF size/mtime and immediate item folders,
not mod assets. An inaccessible Steam library leaves the previous rows in place until a later complete check.
The first baseline is taken before initial discovery. A temporary malformed Workshop list keeps the last rows and
revision for retry; after three failed polls its usual diagnostic is shown and clears after recovery.
Older services keep the manual Refresh button without polling or an error.

Layers say **Steam is downloading** while Steam has not finished an item, and **Steam lists an update** when
Steam reports a newer version that is not downloading. A profile containing a downloading item cannot Play;
there is no Play anyway option for that state. Wait for Steam to finish. Steam remains the downloader, and these
local checks work independently of the online Workshop title/collection setting.

## Layer files (0.1.9)

The Files tab lists what a chosen saved layer contributes, including its unique files and overridden paths.
Pick a layer, then use Apply filters to list its files; path and extension filters and Previous/Next paging
work like the Conflicts tab. Each row shows the service-provided `win`, `lose` or `only` role and the winner
when the selected layer loses. Selecting a path shows all candidates, sources, sizes and available hashes.
The list uses `files.page` with that layer, `role=either` and `conflicts_only=false`; it reuses the Conflicts
paging model with independent cursors and filters in `user://launcher/file-contributions/<sha256(profile-id)>.json`.
A load check creates the file index. Save or revert an edited load order before inspecting it; the Files tab
clears stale rows while the profile is busy or its load check runs. Services older than protocol 1.4 show an
update note and receive no file-list request. The launcher reads finished service rows and does not scan assets.

## Load-check time and restart state (0.1.10)

With service protocol 1.6, completed load-check summaries and report details show the helper run time in
milliseconds. Cached reports retain their run duration. The service persists each profile's completed
fingerprint, so a restart still distinguishes **not run** from **out of date**; an out-of-date report is
never reused for Play. Corrupt markers act as not run without an error. Older services keep the existing
session-only state and omit run time; future unknown status values fall back to the available report.

`--user-data <folder>` (or `--user-data=<folder>`) before or after `--` is forwarded to the service as an
argument vector, preserving spaces and Unicode. With no explicit folder, the service keeps its default.
A local layer rename takes precedence over the service's modinfo name, then its nested `steamdata.title`,
reviewed known-chains names, cached Steam titles and finally the Workshop item id. Title fallback needs
no Steam request. The launcher continues to accept protocol 1.x with min_minor 1.

## 0.1.11

Workshop titles: fixed the lookup request (format string).

When started by an EAWR version that supports stay-open launches, Revised Launcher remains open while the game runs. The running profile is locked against edits and another launch is disabled until the game finishes; other profiles can still be managed. If the game or launcher crashes and leaves a running banner behind, use Clear stale state only after confirming the game has stopped. Older EAWR versions use the original exit-and-launch handoff.

**Launch pending file** (optional, `launcher/launch-pending.json` beside `game-running.json`): the native launch loop writes `{"profile": "<id>", "pid": <game process id>, "written_utc": "<ISO time>"}` as soon as it starts the game and deletes it when it writes `game-running.json` or `launch-result.json`. Revised Launcher deletes any old copy when Play is pressed. While a launch is pending, and neither `game-running.json` nor `launch-result.json` exists, the launcher releases the profile lock with "The game closed before it finished starting." once the named process is no longer running. A live process is never released, however slow the start. Without the file nothing changes: the launcher never releases on time alone.

The Check panel shows the last game-written load notes when the service supports them. Notes with an unavailable chain identity are marked unverified, and notes from a different chain are marked out of date.

## Built-in Revised layer

With a protocol 1.8 service, Advanced mode shows the built-in Revised layer below the base game. It is always on: it has no checkbox, and the manager writes a saved "off" back to on. The fixed row is not saved in the profile or added to its load order. If its data folder is missing, the row displays the service note.

## 0.1.14

**Check mods before playing** (Launch tab, off by default) is a per-launcher setting stored in `launcher-settings.json` beside the other launcher settings, not in a profile. When it is on (a missing or malformed value means off), Play runs the load check first, and Skip and Play still works (on the Check panel in Advanced mode, in the progress dialog otherwise). When it is off, Play saves the profile and starts the game directly: Play does not run or wait for a check (selecting a profile still reads the service's cached check result for the Check tab status, which is read-only; if that read fails while the setting is off, it stays silent: no note, no error) and there is no "this order was not checked, play anyway?" question. The Check panel can still be run by hand.

Versions: the window title and header show the launcher version, read from `config/version` in `project.godot` (one source, also sent to the service as `client_version`). The line below the header shows what the service reports in hello: the game build (`engine_build`, as the game reports it), the service version, the protocol, and the game release only when it differs from the service version. Today the service fills `game_release` from its own version, so it is hidden rather than shown as a game version. The launcher cannot read the Revised layer manifest; the built-in Revised row shows a version in its Version column only when the service sends one in the row's `version` field.

## 0.1.15

The Safe render thread option is labelled unsupported and selecting it shows a warning.

When this PC reports fewer than 8 hardware threads (`OS.get_processor_count()`, the stated minimum is 4 cores / 8 threads), a one-line notice appears above the profile: "Below the minimum of 8 hardware threads (4 cores / 8 threads): unsupported, stick to the base game". It never blocks Play. The Launch tab checkbox "Warn when this PC has fewer than 8 hardware threads" (on by default, saved as `warn_low_thread_count` in `launcher-settings.json`, one setting for every profile) hides it.

## 0.1.17

**Record search.** The filter strip above the Records list maps to the service's `records.index` filters: object id and tag name (case-insensitive substrings, as the service defines them), *changed by layer* (pick-list of the chain's layers), *several mods, same tag* and *dropped only*. Typing is debounced (0.3 s, Enter applies at once); toggles and the layer pick apply immediately. The service runs one records request at a time, so a new filter first cancels the running index request with `records.cancel`, waits for its answer (the cancelled answer `EAWR-MODS-SVC-0009` is not shown) and then sends only the newest filter; the same wait applies to a running `records.get`. A filter change returns to the first page; paging keeps the filter. The strip shows `N of M objects`, the classification counts follow the filter, and an empty result says so. The selected object stays selected (its table is kept, no new request) while it is on the new result page. **Ctrl+F** focuses the object search, **Esc** in a search box or **Clear filters** clears everything. Tests: filter requests and answers are checked against the filter sessions in the recorded `records.jsonl`; request ordering, cancel and selection use a controlled fake service (the recording has no filter-plus-cancel exchange).

## 0.1.16

**Records tab** (protocol 1.9 or newer; an older service simply hides the tab, no error). It lists the profile's objects a page at a time (100 per page, opaque service cursors, Previous/Next) with object id, type, category and the layers that define it, and shows the classification totals the service counted (own, overridden, inherited, merged, added, dropped). While the service builds the index the tab shows a progress bar and a Cancel button. Selecting an object loads its per-tag table:

- columns: Tag, Vanilla (effective), one column per layer that authors the tag (raw value, lowest priority on the left), Effective, and How. Rows with sub-tags expand; sub-tags of the same name line up across columns.
- a winning definition is marked `>`; duplicate definitions in one layer stay visible as `#1 ... | #2 ...`; an authored empty value reads `(empty)`; a tag the chain removed reads `[-] DROPPED` with a tinted row and `(dropped)` as its effective value.
- How is shown as text with a marker (`[=] OWN`, `[~] OVERRIDDEN`, `[^] INHERITED`, `[&] MERGED`, `[+] ADDED`, `[-] DROPPED`) in addition to its colour. The launcher shows what the service classified and never computes it.
- "Show variant chain" splits every layer column into one sub-column per type of the object's variant chain (`layer / type`); inherited effective values say `(from <type>)`.

Source XML viewing is planned (waiting for `source.get`). Tests use the game repo's recorded `records.jsonl` session, copied unchanged.

## 0.1.19

**Preferences** (header, left of About) holds "Edit files with" (the system's default program or one you choose), the
update settings and **Remove leftover game folders**. About keeps the versions, the connection and Copy details.

**Over-the-air updates.** The Updates strip under the header has a "Check for updates" switch. Checks now default ON when the setting has never been set; existing explicit choices are kept. At startup, once the installed version is known, a non-blocking check has a five-second deadline and stays silent when offline or blocked. A one-time note explains that the launcher checks GitHub and that this switch turns it off; while off the updater makes no network request at all. Checks reuse the cached listing and ETag, and respect GitHub 403/429 backoff even for manual checks. Design: `docs/design/updater.md`. When on, the launcher reads the releases of the public `EaW-Revised/EaW-Revised` repository (HTTPS, no login, at most one automatic check per 12 hours, `Check now` any time), picks the newest release of the chosen channel (Stable, or Preview which also takes pre-releases and a stable release that is newer than the installed build; the channel setting stays Preview), and reads that release's `update-manifest.json`: the version, build id, the whole-archive SHA-256 and a SHA-256 and size for **every file** in the player folder. Nothing downloads until you press **Download**. The archive resumes after an interruption (HTTP Range, kept as a partial file, a restart from zero if the resumed file fails its hash), is checked against the manifest, extracted into a new folder and every extracted file is hashed again; a missing, extra or different file refuses the whole update. The result is a complete version folder under `updates/versions/<version>/` in the launcher user data folder. **Install and restart** swaps one small pointer file (`current.json`, the old one kept as `previous.json`), refuses while a game is running, and starts the new launcher with a small helper that waits for this one to exit; if the new one cannot start, the pointer is restored and the old launcher starts again. Only the running version, the previous one (the way back after a failed start) and a downloaded update waiting to install are kept: once the new version is confirmed, and on the first start of a launcher with nothing pending, older version folders the updater made are removed and logged, and folders it did not make stay. Nothing is removed while an update is unconfirmed. Releases stay unsigned; integrity is HTTPS plus the hash manifest (the manifest has a reserved empty `signature` field). Settings are in `launcher-settings.json` under `updates` (`enabled`, `channel`, `check_on_start`, `proxy`). Tests use a local fake release server (`tools/fake_release_server.py`) and never touch the network.

**Startup prompt.** When the automatic startup check finds a newer version on the selected channel, the launcher asks once: "Update ready: <version> on <channel>. Update now?" Yes runs the normal download and install; No stores that version as dismissed (`updates.dismissed_version`), so only a newer version asks again. Offline or failed checks stay silent, the "Check for updates" switch is the off switch, and a manual **Check now** never asks.

## 0.1.20

Owner UI feedback on the Records pane and the header, 1280x720 and narrower.

- **Layer list**: columns can be dragged wider or narrower; the widths are remembered (`launcher-settings.json`, key `ui`, by column title). The Name column takes all free space, the other columns keep their width. A name tooltip shows the full name and the layer key; the Details tab already lists the display name in full.
- **Records filters** wrap onto a second row when the pane is narrower than the strip; every box keeps a minimum width that holds its placeholder text.
- **Banner and service line wrap** over several lines instead of running to the window edge. **Copy** beside the banner puts the banner and the service line (with its diagnostics) on the clipboard.
- **Records tables**: all columns are resizable and remembered; every cell has a tooltip with its full value; tag cells wrap. Right-click offers **Copy cell** and **Copy row**; **Ctrl+C** copies the selected row (tab separated).
- **Pop out**: one button at the end of the tab bar moves the whole right-hand tab area (Details to Records) into its own resizable window, and back (**Dock back**, or close the window). Size and position are remembered. A draggable splitter separates the object list from the tag table; its position is remembered.
- **Ellipsis in the middle**: the header status line, the profile dropdown (closed face), the conflicts layer filter and the new-profile dropdown cut long text in the middle, keeping the end, and show the whole text as tooltip; the open drop-down lists stay complete.
- **Per-object problems** (service protocol 1.11 `diagnostic` on a records row and on `records.get`): rows are marked `!`, tinted, and carry the code and message in the tooltip; a line "N objects have problems" with **Show list** (copyable) appears above the tables; the selected object's problem replaces the Source line. The truncated-detail paging (`tag_offset`) of 1.11 is not used yet. Tests use the hand-written draft transcript `records_flagged_draft.jsonl` (marked `draft`); replace it with the game repo's recording when that merges.

Label / Button clip audit (`test_ui_layout.gd` enforces it): every text control that clips has a tooltip or is a `MiddleLabel` / `MiddleOptionButton`; texts that can be long wrap instead (`Game`, `Counts`, `Banner`, `OrderNote`, `ProfileName`, records status and counts, Source).

## 0.1.21

Service protocol 1.11 and 1.12 client work.

- **Large objects** (1.11): when `records.get` answers `truncated`, the launcher asks again with `tag_offset` until every tag is in, then shows one complete list ("Loading record tags: n / total" meanwhile). A tag the service sends as name and `how` only (`too_large`) shows "(too large to show)" in the Effective column and is named in the status line. If a later slice fails, the tags loaded so far are shown with the error. A slice that does not advance stops the loop.
- **Profile locks** (1.12): the launcher asks `profile.locks` after the profile list loads and every ~5 seconds. A profile that a running game instance holds shows "in use by instance n" in the list and the dropdown, and its editing controls are disabled (as for the launcher's own running game). A refused save or delete (`EAWR-MODS-SVC-0016`) shows the service's message plus the `unreadable` instances ("could not be read: fix or remove its game-running.json") and refreshes the locks. A service without `profile.locks` is not asked and nothing is locked by it.
- **Review fixes**: a slice chain stops after 64 requests with a visible partial note; a failed later slice drops the paging members and keeps the too-large note; a profile whose lock entry has no instances is not locked.
- **Refresh** (1.13): the Records tab Refresh button sends `fresh: true` on `records.index` so the service re-fingerprints the chain instead of reusing its 2 s window. Ordinary loading and paging never send it, and services older than 1.13 are not sent it.
- **Starter profiles**: no new code. First run and the New dialog already offer one profile per playable item the service discovers (Fries/FFT, Remake, RaW and any other installed mod, named through `known-chains.json`) plus Unmodded FoC; a second hard-coded preset list would duplicate discovery and go stale.
- Tests: `test_records_paging_locks.gd`, with `profile_locks.jsonl` copied unchanged from the game repo's `tests/mods_service/transcripts`. The slice sequence is synthetic (the game repo has no recorded truncated session yet).

## 0.1.22

The Running panel shows game instances and their profiles. Play another instance uses the next available
instance; the default limit is four, configurable through `max_instances` in `launcher-settings.json` (1-8).
Profiles in use are read-only but can be played again. A second manager window can launch games; when another
window is present the first game from that window can start as instance 2 instead of instance 1. Close games
in their own windows, or close their manager to end its whole session. Clean instance folders removes stopped folders only when no claim or launcher state file
remains; settings, logs, replays and caches in removed folders are lost, while shared saves and fonts remain.

Manager presence uses a short heartbeat. Opening two windows and immediately pressing Play within the heartbeat
interval can still race the primary handoff. Cleanup checks for claims and state before deletion; an externally
started EAWR process can race that check. Avoid starting games while cleaning instance folders.

## 0.1.24

Version bump for the idle governor (#45): while a game runs unattended and the manager window is not focused or is
minimized, the manager idles (see the idle paragraph above). No protocol change; the service protocol range is
unchanged.

## 0.1.25

Version bump for the manager window size (#47) and the "Fog of war: off" launch option (#48). The manager keeps its own size and position, 1200x800 by default and clamped to the visible screen; a profile can start the game with fog of war off (`--eawr-no-fog`). No protocol change; the service protocol range is unchanged.

## 0.1.26

Version bump for the wider Details panel (#50) and the launcher monitor handoff (#51). Play passes the
manager's current monitor so the game can centre its window there and fit the whole frame on screen.
Requires the paired game placement update; no service protocol change.

## 0.1.27

Play grants Windows foreground permission before publishing the game launch request, including when the
manager stays open. The paired game activates its window once at startup and keeps the loading window responsive.
No service protocol change.

## 0.1.28

The Load check no longer shows a false "not responding" dialog: the check is bounded and its result cached, and the
notes list is built once per change. The paired game keeps its loading window responsive and reports a sustained hang
through the native watchdog. No service protocol change.

## 0.1.29

The idle manager window is no longer reported by Windows as "not responding": accessibility support stays on, so the
game's "Revised Launcher is busy" prompt no longer appears for an idle manager. No service protocol change.

## 0.1.30

The launcher asks before installing an available update, leaves Load check off by default, and uses less CPU while idle.
No service protocol change.

## 0.1.31

Open mod folder now explains when a mod's folder is missing. No service protocol change.

## 0.1.32

Play now refuses to launch when an enabled mod is missing. No service protocol change.

## 0.1.33

On Windows, the launcher uses ANGLE so a GPU reset does not freeze it. No service protocol change.

## 0.1.34

The manager and the game each keep their own window place: Play no longer tells the game which screen to use, and the manager opens on a different monitor than the game. No service protocol version change.

## 0.1.35

Play no longer moves the manager to another monitor: on the game's monitor it minimizes and comes back in place when the game exits, and the manager reopens where it was left. No service protocol version change.

## 0.1.36

The mods tab has a draggable divider between the mod list and the Details tabs (Load check notes no longer truncate when you widen the right side); the position is remembered per user. The list's buttons wrap instead of overlapping the Details at small window sizes. No service protocol version change.

## 0.1.37

Play no longer minimizes the manager (0.1.34 and 0.1.35 did, on the game's monitor or with one monitor): the window keeps its size, position, monitor and state while the game runs. No service protocol version change.

## 0.1.38

The update notice is reliable: a known pending update is remembered (`available_version`) and checked again at every start until it is installed or answered No, instead of being hidden by the 12 hour spacing; the release notes fall back to the release body when the manifest has none; a failed startup check shows "Could not check for updates right now." instead of nothing. An unfocused or minimized manager now idles at about four wakeups a second whether or not a game runs (it used to do that only with a game), while a focused one never sleeps longer than 50 ms, so a click is answered within a frame or two. Measured on the public 0.3.7 player (idle, one core = 100%): the launcher process took about 3.4% in every state at 20 wakeups a second (issue 8659). The Workshop poll still pauses only while a game runs unfocused. No service protocol version change.

## 0.1.40

The first-run guide explains adding mods and starting a game, with Save and Revert and an option to skip intros. Startup is faster, and the app is now named Revised Launcher while retaining existing settings and update compatibility. No service protocol version change.

## 0.1.41

The new Revised logo in the window, the header and the first-run guide, and a Discord button in the header next to Report a bug, Share an idea and About. No service protocol version change.

## 0.2.0

The redesigned launcher, shipped with Empire at War Revised 0.3.12: the 0.1.40 and 0.1.41 work (new look and logo, first-run guide, mod management with profiles, load order and Save/Revert, Report a bug, Share an idea and Discord buttons, faster start-up, the Revised Launcher name) released under one new version number. No code change from 0.1.41 and no service protocol version change (protocol 1, minimum minor 15).

## 0.2.1

- Linux support in the Revised Launcher (native executable name, Linux data folders, Wayland and display scaling) by starlarkus (#165).
- Pass resolved mod names to game launches (#166).
- Support basic Linux manager operation (#168).
- Force close for a game that stops responding, on Linux (#169).

## 0.2.2

- Linux: the mod manager stays connected to its service (#177).

## 0.2.4

- Linux: the launcher updates itself in place, like on Windows (#172).

## 0.2.5

- Preview channel: you also get newer stable releases and stay on Preview; a later preview moves you back to it, never a downgrade (#184).

## 0.2.6

- Rendering engine per profile on Windows: Default (Vulkan) or Direct3D 12, (the API of the last start is in Copy details). Needs service protocol 1.17.
- The manager no longer takes the game's window as its own place, and writes its window rectangle to its log (#188).
- Mod pictures are read by their content, so a BMP named .ico shows; Refresh retries mods that only show initials (#189).

## 0.2.7

- Updates now stay in the game folder you unzipped (its `updates` folder), so a stable and a preview copy on one PC no longer start each other.
- Each copy has its own update channel: a preview download starts on Preview, any other on Stable. Changing it changes that copy only; choose it again if you had changed it before.
- On the Stable channel the launcher never starts a preview version.
- The old shared store in your user data folder is removed by a copy that is at least as new as everything in it; a store with a newer version is left alone. Settings, profiles and saves stay.
- A preview download counts too: if you start a newer preview copy first, it removes an older stable version that was installed in the old shared store, and a game folder that the old updater had changed to start that version then starts its own original release again.
- A game folder that cannot be written (for example under Program Files) gets a note instead of updates: move it, for example to Documents.
- Open mod folder and Workshop page stay available while the game runs.
- The first start opens a wider window (1560x840, at least 1280x600) so nothing wraps; a narrow window you saved earlier is widened.

## 0.3.2

Released with Empire at War Revised 0.3.15 Preview 4. Mod manager changes since 0.2.7, including: patch rows with a second line and coloured tone, double-click a mod row to open its files, the pop-out opens beside the window, mods added from a zip show as installed at once, Conflicts folders keep their rows, the Conflicts view judges every file against the copy the game loads, hides identical copies by default and says when a section is loading or could not be loaded, shows line counts beside each file, and its compare window opens at the first difference with a heading per column.

## 0.3.3

Mod manager changes since 0.3.2:

- Game files: a setting per profile that says which game files the profile uses, and the edition of the game the launcher found (GOG and disc versions) is shown in the header. It needs a game build with mods service protocol 1.19 or newer for the edition; older games keep working without it.
- Start EAWR from Steam: an opt-in tick (off by default, shown only when this Windows game folder and your Steam install allow it). It replaces the Forces of Corruption start file Steam installed, keeps the original and puts it back when you turn the tick off.
- Preferences has an Open game data folder button for the game logs and saves.
- Choosing Preview offers a private test kit the newest public preview, and switching from Preview back to Stable really goes back.
- About shows the FFmpeg credit with its licence and source links for a game that carries the movie decoder.

## 0.3.4

Mod manager changes since 0.3.3:

- An update offer no longer closes the launcher while another program on the PC reads its window. Players on 0.3.3 or older can still hit this once, when their old launcher offers the update: download that version by hand.
- When the mods service cannot start or stops, the red bar says what went wrong and offers the next step, such as Try again or Open log folder.
- Add folder also takes a steamapps folder copied from another computer, and lists its Workshop mods with their names and parent mods. The first-run guide has an Add folder button.
- The manager window no longer jumps to the game's place (nearly full screen) right after it opens when PowerToys FancyZones moves new windows to their last known zone.
- With Start EAWR from Steam on, mods in the game's Steam launch options (`STEAMMOD=<id>`, `MODPATH=<folder>`) select the profile with exactly those mods, or make a new one. It needs a game build that passes them on; older games keep working without it.

## 0.3.5

Mod manager changes since 0.3.4:

- Launch arguments: a field per profile on the Launch tab for extra start arguments, kept with the profile and passed to the game by Play. A mistake, such as an unknown `--eawr-` switch or an unfinished quote, is explained before anything starts. It needs a game build newer than v0.3.16-preview.3; older ones start the game without them.
- Submods made of small patch files: **Submod features…** in the Conflicts tab lists what each submod changes, whether it fits and, when it does not, why. **Save as patch file…** turns an edited full copy of a file in one of your own mods (in the game's `Mods` folder) into a small patch file and keeps the full copy in the mod's `Edited copies` folder. It needs v0.3.16-preview.2 or newer; with an older game the two buttons stay hidden.
- Conflicts and the Overwritten files column count a file that a submod patches as a win over the mod it comes from, show each changed value with its old and new number, and say which submod wins when two set the same value. It needs v0.3.16-preview.2 or newer, and one new load check after that game update.
- Edit as patch no longer turns grey while the list is still comparing copies.
