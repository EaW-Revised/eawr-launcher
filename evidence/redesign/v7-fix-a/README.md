# v7 fix wave A real-window pictures (2026-11-30 14:11 and 14:27 local, Laptop-Jerre)

LP2 kit (`0.3.8-LP2-fa83ad10`) with `launcher/` replaced by `tools/release.py` of branch `mm-v7fix-a` (2a795a919 source,
the 14:27 run; the 14:11 run was fc81a4e32 minus the icon fix). Real `EAWR.exe --mods`, real mods service, 1200x800,
isolated APPDATA and `--user-data`; game root = junctions to the real data + its own `corruption\Mods` with three test mods:
`Remake 4.0` (generated 1920x1080 `preview.png`), `Small Preview` (512x512 `preview.png`), `Fixed Sounds` (no picture).
The rig's Steam Workshop has 4 unnamed items (4x `EAWR-MODS-0001`). A staged autoload (never committed) drove the window;
the update prompt was hidden, never answered.

- `sbs/<frame>.png`: v7 frame (left, from the 13:22 re-shoot's `sbs/`) next to this branch's real window.
- `sbs/warn-states.png`: the new warnings `Details` button, normal / hover / pressed / disabled.
- `real/`: raw pictures. `real/before-lp2-*.png`: the LP2 launcher in the same setup (14:11): Conflicts/Files/Records cut the
  header (window content min height 889/858/879 px; with the branch 574 px on every one of these tabs), and both previews
  showed initials (cause: backslash roots, see PR).
- `real/warn-details-dialog.png`: Details lists every warning in full.
