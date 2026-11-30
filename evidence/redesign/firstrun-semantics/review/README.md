# PR #112 independent review: real-window click-through (2026-11-30)

Head reviewed: 8d03d6be5 (base 5f8cd3b on main), clean checkout on ZWL02, kit `0.3.8-M1130-fa83ad10` with its `launcher/` replaced by the PR's `project/`, real `EAWR.exe --mods` and real mods service, isolated APPDATA and a `--user-data` folder owned by the console user. Driver: the PR's `tests/capture_firstrun_real.gd` (run 1) and `review_restart.gd` (run 2, this review; source in `review_restart.gd.txt`). Both drive the real buttons by emitting their `pressed` signals and call model methods directly; they are not OS mouse clicks.

## run1-first-start
- real-01 card: picker lists `Unmodded FoC - ok` (greyed); step 1 has `New profile…` and the `Just play Unmodded FoC` link; step 2 shows its greyed controls (name field, Add from Steam, Create profile from picks, Add from zip).
- real-02 name step, real-03 empty-name message (inline), real-04 main window after the first profile (card gone), real-05 picker lists Unmodded FoC first, real-06 Unmodded FoC selected (lazy save on first select), PLAY enabled.
- driver.log: first_run=true, profiles=1 (built-in only) before any user profile.

## run2-restart (same user-data)
- card gone; profiles = Unmodded FoC + My first profile; `My first profile` selected.
- rename of the built-in: name unchanged, banner empty (silent refusal, no message).
- delete of the built-in: profile count unchanged, banner empty (silent refusal, no message).

## Not done in this run
- Play with Unmodded FoC to the game menu and quit (not walked).
- Mouse input (driver emits signals).
