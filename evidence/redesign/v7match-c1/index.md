# v7match C1: main window Running strip, Unsaved line, All installed (eawr-launcher PR for #98)

ZWL02 (RTX 2060), rig queue lease, private interactive task, Godot 4.7.2, 1200x800, synthetic data. Scene: `project/tests/capture_v7main.tscn`.
"before" = #108 head (e0f4aec) plus the one-line compile fix in `layer_names.gd`; "after" = this PR. v7 = `launcher-8851-mockup-v7` frame `main` (read-only, rendered with a headless browser).

| item | file | v7 match |
|---|---|---|
| Running strip, idle: divider, `Running · No games running.`, Force close disabled | compare-strip-idle.png | yes (Clean instance folders is the extra small button) |
| Running strip, hung window: Force close enabled + warning line | compare-strip-hung.png | yes (warning line is the allowed extra) |
| Running strip, game running | compare-strip-running.png | one line per game under `Running ·` |
| Unsaved line clean / dirty | compare-strip-unsaved.png (dirty), compare-strip-idle.png (clean) | yes: `Unsaved changes: <what> · <check>` |
| All installed line | compare-all-installed-line.png | yes, right-aligned, total + per-source counts (v7 shows the total only) |
| Four states of Force close and Clean instance folders | after-05-strip-button-states.png | normal / hover / pressed / disabled (hover and pressed wear the theme's own style, as in the #91 sheet) |

Full windows: `before-0N-*.png`, `after-0N-*.png`.
Differences left: our dark theme colours; the capture shows "Service not found" (synthetic, no service).
