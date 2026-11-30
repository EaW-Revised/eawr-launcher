# v7 fix wave, Section B (controls and type + remove Mode / Render thread): real window

**Source:** branch `mm-v7fix-b` at `aa3cf3e99` (eawr-launcher#115), exported with `tools/release.py` into the LP2 kit
(`0.3.8-LP2-fa83ad10`, launcher replaced).

**How:**
- Machine: LAPTOP-JERRE, taken through a rig lease plus the one-shot interactive task, at 1200x800, 2026-11-30 14:29 local.
- The real `EAWR.exe --mods` and the real mods service ran with an isolated APPDATA and `--user-data`.
- The game copy had 3 test mods in its Mods folder.
- A staged-copy autoload drove the window. It is not committed.
- The `Update ready` startup prompt was hidden. Update was never clicked.

**Files:**
- `sbs/main.png`, `sbs/lc.png`, `sbs/launch.png` and `sbs/states.png` put the v7 frame (left, from `v7-reshoot-1130/sbs`) next to the real window.
- `real/` has the raw pictures and `driver.log`.

**Checked in this run (`real/driver.log`):**
- **Top row:** picker 480x36, Profile, Workshop, Add from zip and Refresh are 36 px tall at y 135, and PLAY is 170x52 at y 127. All are on one row with 8 px gaps.
- **Order tools and Launch buttons:** 30 px tall with 14 px text. List and details text is 14 px.
- **Source column:** reads `Mods folder`.
- **Save launch settings:** the launcher sent only `frame_rate_limit`. The service wrote `"mode":"front-end","render_thread":"separate"` back into the profile file itself, so EAWR.exe's launch loop still finds them.
- **`states.png`:** copies of the real buttons in normal, hover, pressed and disabled. Hover and pressed are forced by having each copy wear that state's theme box. Injected-pointer hover is a separate later item.

**Not this section:** the 4 `EAWR-MODS-0001` lines (Section A), the Details body (Section A item 5), and the `Load check: not run` state (no check run).
