Real-window walkthrough of PR #184 (Preview channel takes a newer stable release). Evidence only, not for merging.
Launcher window on a pool host, channel Preview, running 0.3.2-preview.1, local fake release feed with stable v0.3.2.
00 before the check, 01 strip "Update available: 0.3.2 (Preview channel)", 02 after a real click on Update now
(download, verify, install done, restart intercepted; the strip is not redrawn). result.json: channel_before/after "preview",
offered_channel "stable", installed version folder 0.3.2, highest.preview 0.3.2.
