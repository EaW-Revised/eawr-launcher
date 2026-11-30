# v7 fix C (eawr-launcher#113), real window, 2026-11-30 15:01 local (rebased on #115)

**How:**
- The LP2 kit (`0.3.8-LP2-fa83ad10`) ran on LAPTOP-JERRE with its `launcher/` replaced by `tools/release.py` from branch `mm-v7fix-c` at `cf99d67e3` (rebased onto main bfbd0b9f6, #115 merged). ZWL02's rig queue was held by offload builds.
- The run used a rig lease and the one-shot interactive task, with the real `EAWR.exe --mods` and the real mods service, at 1200x800.
- APPDATA and `--user-data` were isolated in the console user's Temp.
- The game folder was a copy: the real Data through junctions, plus its own Mods folder.
- A staged-copy autoload (never committed) drove the window:
  - it created a profile;
  - it opened About;
  - it turned automatic checks off through the About switch;
  - it added `RaW.zip`, added it again (clash prompt) and added `broken.zip`;
  - it ended the service by its PID.
- Update was never clicked. The startup `Update now?` question was hidden.

**Files:**
- `sbs/<frame>.png`: the v7 frame (left, from the re-shoot `v7-reshoot-1130/sbs`) next to the real window (right).
- `real/`: the raw pictures.

| frame | result |
|---|---|
| `prob` | One red bar under the found line: `The mods service is not connected. Mods cannot be checked or started.` + Copy. No CLI-0004 line above the top row. Copy gives the text, `EAWR-MODS-CLI-0004: the service stopped (...)` and `Log: <user-data>\launcher\launcher.log`. |
| `z2` | Green bar under the found line: `✓ Added “RaW” to the game's Mods folder: …\Corruption\Mods\RaW` (link), with `Show folder` on the same line at the right. |
| `z4` | Red bar with today's wording (`no Data folder or modinfo.json found. Nothing was added.`) + Copy. |
| `off` | Grey strip `Update available: 0.3.11 - last checked … (automatic checks are off)` with Check now / Update now / What is new. |
| `about` | Centred: position (280,120), size 640x560 in a 1200x800 window. No title bar; values in monospace. The release notes show the 0.3.11 part (677 of 2007 characters), with `Show all` below. |
| `z3` | Centred: position (325,300), size 550x200. Unchanged otherwise. |

Remaining differences come from the owner overrides or other sections: the warning lines (Section A), the extra About items (Download, the TESTING heading, the cleanup button).
