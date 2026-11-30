# v7 fix A after the rebase onto #115 (2026-11-30, 16:36 local, Laptop-Jerre)

Same setup as `../README.md` (LP2 kit with `launcher/` from `tools/release.py`, real `EAWR.exe --mods`, real service, 1200x800,
isolated APPDATA/`--user-data`, 4x `EAWR-MODS-0001` on the rig, three test mods; the update prompt hidden, never answered).
Branch head `199b6e6d1` = #114 rebased onto main `bfbd0b9f6` (#115 merged) + the review points.

Left: `231cf64b9` (#114 alone, 14:27 run, `../real/`). Right: after the rebase.
- `main-remake-4.0.png`: A kept: the Remake 4.0 `preview.png` icon (120 px header, 24 px list), monospace Details block,
  one warnings line + Details; B kept: boxed buttons from the shared theme, 36 px top row, 14 px list/details text,
  `Mods folder`.
- `tab-conflicts.png`: Conflicts with the 4 warnings at 1200x800: nothing cut (driver.log: content min height 604 px,
  header at y=16, Running strip at y=746..784).
- `warn-details-dialog.png`: the Details dialog now scrolls inside a capped area (60% of the window). In this 199b6e6d1
  picture the height counted only newlines, so 4 long wrapped warnings scroll after ~3.5 lines; `10a1e4bec`/`73f594b19`
  counts wrapped lines, so a few warnings show whole and only long lists scroll (test `test_details_dialog_height_is_capped_and_scrolls`).
- `real/`: raw pictures and the driver log.
