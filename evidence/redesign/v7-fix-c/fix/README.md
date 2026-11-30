# v7 fix C review fixes (eawr-launcher#113), real window, 2026-11-30 15:40 local

**How:** LP2 kit (`0.3.8-LP2-fa83ad10`) on LAPTOP-JERRE (rig lease + one-shot interactive task, real `EAWR.exe --mods` and mods service, 1200x800), `launcher/` replaced by `tools/release.py` output of `mm-v7fix-c` at `087c62014`. A staged-copy autoload (never committed) let the startup check finish, hid the `Update now?` question, turned automatic checks off through the About switch (this drops the loaded update, as after a restart with checks off) and pressed the strip's `What is new`. Update was never clicked.

| file | what it shows |
|---|---|
| `off-before.png` | Checks off, no update loaded: grey strip `Update available: 0.3.11 ... (automatic checks are off)`; `Update now` is the light button, `Check now` and `What is new` are normal ones. |
| `checking.png` | Right after `What is new`: the strip says `Checking for updates ...`, About is not open yet. |
| `about-whatsnew.png` | About opened after the check finished (driver.log: `about requested in phase idle`), bold heading, the release notes loaded (`0.3.11`, 677 of 2007 characters shown). |
| `driver.log` | The driver's timeline. |
