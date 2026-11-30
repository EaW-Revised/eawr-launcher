Launcher preview smoke (launcher main dfd545a54, 0.1.38; game kit 0.3.8main1130-fa83ad10), ZWL02, started through `Start EAWR preview.cmd`.
01-03: kit in a short path (114 chars): first-run card, profile created, game reached its main menu.
04-05: same kit unpacked at a 155-char path (preview-appdata next to the exe): profile.save fails, EAWR-MODS-SVC-0005 / EAWR-MODS-0106 "Cannot atomically replace profile" (profile file path 262 chars > MAX_PATH).
06: same 155-char kit path, APPDATA set to %LOCALAPPDATA%\EAWR-preview-data (short): profile saves fine.
