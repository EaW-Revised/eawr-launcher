# v7 real-window re-shoot (LP2 launcher), 2026-11-30 13:22-13:28 local

**How:** the LP2 kit (`0.3.8-LP2-fa83ad10.zip`: game kit 0.3.8-M1130 + launcher main 7c979b767, 0.1.38) was unpacked on
**LAPTOP-JERRE (RTX 4060 Laptop)**. ZWL02 was busy with two offload builds, so MM approved the switch. The run used a rig lease
and the one-shot interactive task. The window is the real one: real `EAWR.exe --mods`, the real mods service (0.3.8, protocol
1.0.14), 1200x800. APPDATA and `--user-data` were isolated, so the real game folder stays untouched. The game folder was a copy:
the real Data through junctions, plus its own Mods folder with three test mods (`Remake 4.0` (with a `preview.png`),
`Remake 4.0 FFT patch`, `Fixed Sounds`). `RaW.zip` and `broken.zip` were used for the zip frames. The rig's Steam Workshop
was seen as is: 19 items, 4 of them unnamed.

A staged-copy autoload drove the window. It never shipped and is not committed. It pressed controls through their signals,
opened menus with `show_popup()`, and used injected mouse for hover and press. Update was never clicked. The startup prompt
`Update ready: 0.3.11 on stable. Update now?` was hidden before each picture (`real/raw-00-first-start-with-dialogs.png`
shows it).

**Files**
- `sbs/<frame>.png`: v7 frame (left, rendered from `mockup.html#<frame>`, read only) next to the real window (right).
- `real/`: the raw real-window pictures. The machine path in `real/z3.png` is covered.

**Result:** v7 has 27 frames: 24 window frames and 3 sheets (`icons`, `plan`, `states`).
- 22 frames have a real picture: `g2` and `g3` share one, and `states` is assembled from real crops.
- 5 frames have none: `dl` and `fail` (they need a click on Update, which is forbidden), `g2b` and `g2c` (unreachable, owner override), `plan` (not a window).
- **Match yes: 5** (`profmenu`, `wsmenu`, `pickopen`, `z1`, `z3`). **Match no: 17.**

Nothing was fixed; MM decides from this list.

## Differences on every main-window frame (not repeated per frame below)
- The 4 `EAWR-MODS-0001` warning lines take about 100 px under the found line. They come from this rig's 4 unnamed Workshop items, and the mock-up has none.
  - With these lines, the Conflicts, Files and Records tabs overflow 800 px: the window content shifts up, the header is cut at the top and the Running strip at the bottom (`sbs/conf.png`, `sbs/files.png`, `sbs/rec.png`).
- Owner override: the About button has no badge.
- Owner override: there is no `Filter…` field; Save / Revert sit right-aligned above the order buttons.
- Update strip text:
  - Real: `Update available: 0.3.11` (a game release), with no `(launcher)` suffix.
  - Mock-up: `Update available: 0.1.38 (launcher)`.
  - The text differs because the real update is a different kind (a game release); the strip itself is the same.
- Header data: `Launcher 0.1.38 · game build released 28 Nov 2026`, and `Forces of Corruption: found (other)` instead of `(Steam)`.
- `All installed: 22 mods (Workshop 19 | Mods folder 3 | Manual 0)`: total plus counts, per MM ruling C1 (not a v7 difference).
- Top row:
  - The profile picker, Profile, Workshop, Add from zip and Refresh are as tall as PLAY (about 40 px); the mock-up draws them 36 px tall in a 52 px row.
  - There is almost no gap between `Add from zip…` and `Refresh`.
  - The picker reads `Remake test - Patched - ok` with no `in use by instance` (no game is running).
- Order tools:
  - `↑ ↓ − Rename Reset Steam Add…` are drawn as flat text buttons with no button box. The mock-up draws boxed buttons.
- Load-order list:
  - A tick-box column and an editable `#` cell are added.
  - There are extra rows: `Revised` (built-in), `Forces of Corruption` and `Empire at War` (Base game).
  - The source reads `Mods Folder` (capital F) where the mock-up has `Mods folder`.
- Real text is larger than the mock-up's: list and details text is about 15-16 px against 13-14 px.
- Icons:
  - `Remake 4.0` has a `preview.png` in its folder, but it shows the `RE` initials tile. The v7 rule 2 picture was not used, at least within the about 5 s the picture was given.

## Frame by frame
| v7 frame | real picture | match | differences (one per line) |
|---|---|---|---|
| `main` | `real/main.png` | no | Details body: the real view has label/value lines (`ID:`, `Display name:`, `Version:`, `Summary:`) in the UI font with large gaps; v7 has a monospace block (`Source / Folder / Priority / Files / Overrides / Picture`).<br>Details header matches the pattern (`Local mod · no picture found: initials tile`, `Layers: 1 · Priority 3`).<br>Unsaved line and Running strip match. |
| `lc` | `real/tab-load_check.png` | no | Real: `Load check: not run` (not run yet); v7 shows a passed result with `Last game load notes` in a text box.<br>Buttons `Run load check / Cancel load check / Details / Skip and Play` are flat text with no boxes. |
| `launch` | `real/tab-launch.png` | no | The `Mode` and `Render thread` dropdowns are missing; only FPS + `Use my setting` is shown, with spin value 120 against v7's 0.<br>`Fog of war: off` has no tick box.<br>`Save launch settings` and `Refresh Steam names` are full-width bars instead of small buttons.<br>The `Names up to date` status is missing. |
| `conf` | `real/tab-conflicts.png` | no | Real: `Run the load check to see file conflicts.` (load check not run); v7 shows `2 conflicts found` with a text list.<br>Real has a table (Path / Winner / Losers / also in / Identical) plus `Select a path…` and Previous/Next; v7 has a text area.<br>Filters: `Any layer` / `Either` / `Type (xm` (cut) / `Search path…` against v7's `Any layer` / `Winner or loser` / `.xml` / `Path contains…`.<br>The window overflows (header cut). |
| `files` | `real/tab-files.png` | no | Real: `Run the load check to see layer files.` with a layer dropdown, filters, a table (Path / Contribution / Winner when overridden / Source) and Previous/Next; v7: `Files contributed by the selected layer` with a text list.<br>The window overflows. |
| `rec` | `real/tab-records.png` | no | Heading `Records: 7,379 objects indexed` matches.<br>Extra items: the `Tag rows of matching records: …` line, `Clear filters`, a `7,379 objects` table with Object/Type columns, `Cancel`, the Tag / Vanilla (effective) / Effective / How table, and `Source XML: planned…` (all kept per C2).<br>v7 shows one text area of changes.<br>The window overflows. |
| `upd` | `real/main.png` | no | v7 caption item 01: the strip, badge and icons. Strip: same orange strip, `Update now` + `What is new`; text differs as listed above.<br>Owner override: no badge.<br>Icons: initials tiles only, see `Remake 4.0` above. |
| `dl` | none | — | Not taken: reaching it needs a click on Update now, which the task forbids. |
| `fail` | none | — | Not taken, same reason as `dl`. |
| `off` | `real/off.png` | no | Real: `Update available: 0.3.11 - last checked 30 Nov 2026 13:22` with one `Check now` button; v7 also keeps `Update now` and `What is new` and says `(automatic checks are off)`.<br>The real line has no `automatic checks are off` wording. |
| `prob` | `real/prob.png` (service stopped by its own PID) | no | v7: one red bar `The mods service is not connected. Mods cannot be checked or started.` + `Copy`, placed under the found line.<br>Real: red text `The EAWR mods service could not be used` + `EAWR-MODS-CLI-0004: the service stopped (service log: …)` ABOVE the top row (pushes it down), and the same CLI-0004 line again under the found line with `Copy`.<br>There is no red bar background.<br>PLAY is greyed. |
| `profmenu` | `real/profmenu.png` | yes | Same 6 entries in the same groups.<br>The popup opens under the Profile button, right of it; v7 places it more to the left.<br>The first entry is hover-highlighted. |
| `wsmenu` | `real/wsmenu.png` | yes | Same 2 entries + separator, plus `Add from zip…` where v7 has `(more entries later)`. |
| `pickopen` | `real/pickopen.png` | yes | Owner override: the list starts with the built-in `Unmodded FoC - ok`.<br>Only the selected row has a radio mark; v7 draws a radio on every row.<br>The popup is as wide as the picker (about 410 px; v7 520 px). |
| `about` | `real/about.png`, `real/about-bottom.png` | no | The real dialog has a window title bar `About EAWR Mods` + `✕` above the bold heading; v7 has the heading only.<br>The dialog sits right of centre (over PLAY); v7 is centred.<br>Values are in the UI font; v7 uses monospace. The game build wraps to 2 lines.<br>The `Check for updates` toggle is after the label; v7 puts it before.<br>Extra items: a `Download` button, `Version 0.3.11 is available.`, and the full 0.3.11 release notes inline (long, scrolls).<br>The `Last checked … Go back to previous version: 0.1.36` line is missing.<br>Owner override: `Remove leftover game folders` + its note at the bottom (seen in `about-bottom`).<br>`Close` has the focus outline. |
| `g1` | `real/g1.png` | no | Owner override: the picker reads `Unmodded FoC - ok` (built in) instead of `No profile yet`.<br>Owner override: step 1 has only `New profile…` (no `Create suggested`, no suggestions) and a shorter text.<br>`Add from zip…` and `Refresh` are not greyed (Profile / Workshop / PLAY are).<br>The card sits under the 4 warning lines, not centred in the window.<br>The real window shows the Running strip; v7 g1 has none. |
| `g2` | `real/g3-after-first-profile.png` | no | Owner override: the card is hidden once a user profile exists, so the step 2 card is never shown. The real window goes straight to the main window with `My first profile - ok`, an empty list (Revised built-in + base game rows) and the Load check tab. |
| `g2b` | none | — | Owner override: step 2 (`Add from Steam`) is disabled while no profile exists (logged `AddFromSteam disabled=true`), and the card is gone once one exists. The picker cannot be opened from the card in the real window. |
| `g2c` | none | — | Same as `g2b`. |
| `g3` | `real/g3-after-first-profile.png` | no | Owner override: there is no step 3 card. PLAY is the normal green button on the main window once the profile exists. |
| `z1` | `real/z1-addzip-tooltip.png` | yes | Tooltip text matches word for word.<br>The tooltip shows on one line below the button; v7 draws it in two lines above. |
| `z2` | `real/z2.png` | no | The text matches: `✓ Added “RaW” to the game's Mods folder: …\Corruption\Mods\RaW` with the path as a link, and `Show folder`.<br>The line has no green bar; it is plain text above the found line, and `Show folder` sits on the next line at the right.<br>Real: the new mod is ticked, the list says `Unsaved changes: load order · not checked since edit`, and PLAY is greyed until saved (v7: ticked in the active profile, PLAY green). |
| `z3` | `real/z3.png` | yes | Same heading (bold, in the card, no title bar), same text in 3 lines, Cancel / `Keep both (RaW 2)` / red Replace, window dimmed.<br>The dialog sits right of centre.<br>`Cancel` has the focus outline. |
| `z4` | `real/z4.png` | no | Text: `✕ “broken.zip”: This zip does not look like a mod: no Data folder or modinfo.json found. Nothing was added.` against v7's `“broken.zip” does not look like a mod (no Data folder or .xml files found).`<br>No red bar; it is plain text with an extra `Copy` button.<br>The earlier RaW result line is replaced. |
| `icons` | `real/tab-details.png` | no | The 120 px tile in the Details header and the 24 px tiles in the list follow the sheet for the initials tile.<br>`Remake 4.0` with a `preview.png` still shows initials (rule 2 not applied, see above).<br>The `.ico` rule was not tested (no `.ico` test mod). |
| `plan` | none | — | A mapping sheet (0.1.37 control → new place), not a window state; the other frames cover it. |
| `states` | `sbs/states.png` (crops of `real/st-*.png`) | no | Normal, pressed and disabled read as in v7: pressed darker, disabled faded, PLAY green in every state.<br>Hover is not visible for any control. The injected pointer does not tint buttons in the real window (same limit as #108), so hover is not proven either way.<br>The MenuButtons' pressed state was forced with `set_pressed_no_signal` (a real press opens the menu).<br>Disabled was forced by setting `disabled` for the picture. |
