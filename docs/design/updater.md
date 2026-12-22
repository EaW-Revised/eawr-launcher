# Over-the-air updates (OTA) for the launcher

Status: design note for the first implementation (owner request 2026-11-01). Supersedes nothing in the game repository
design `docs/design/launcher-updater.md` (a longer, signature-based study); this note narrows it to what we build first and
keeps the choice that is still open (section 9) explicitly open.

## 1. Goal and boundaries

The launcher can check for a newer release, show what changes, download it after the player agrees, verify it and switch to
it, and recovers on its own if the new version does not start. It is a **consumer** of releases and never publishes anything.

- Update source: **GitHub Releases of the public repository** `EaW-Revised/EaW-Revised`, read over HTTPS, no token, no login (the opt-in private test channel of section 13 is the only exception).
- Releases stay unsigned (owner 2026-10-16); integrity comes from hashes (section 9 is the open question about how far).
- Checks default **on** for a missing setting; existing explicit choices are preserved (owner 2026-11-17;
  `updates/enabled`, section 10). A first-run note explains GitHub checks and the off switch. Off means no network
  request of any kind from the updater, not even a check.
- No elevation, no telemetry, no background download, no edits to mod roots, Workshop copies or the Steam game folder.
- GPL boundary: the updater is launcher-repo GDScript. Patterns from Velopack (MIT) and MO2 (GPL-3.0-or-later) are
  references; any copied code is listed in `THIRD_PARTY_NOTICES.md`. No Pascal.

## 2. What updates

One release carries one Windows player zip (`eaw-revised-<version>-windows-x64-player.zip`, one top-level folder, see
`tools/release/package_release.py` in the game repo). Inside it live four **components**; the manifest tags every file with one:

| Component | Files | Notes |
|---|---|---|
| `game` | `EAWR.exe`, the Godot runtime, viewer project, GDExtension, docs | the build; carries the build id |
| `launcher` | `launcher/` (this repository's project zip, pinned by version and digest) | replaced by the helper (section 6) |
| `service` | `eawr_mods_service` and its libraries | always replaced together with `launcher`; the pair is tested together |
| `layers` | `Revised/Data` (the bundled `builtin:revised` layer) | travels with the build it was made for |

Components are a reporting and verification unit ("launcher 0.1.17 -> 0.1.18, game build abc -> def"). They are **not
installed independently**: a version is one complete folder, so launcher, service and game can never be mixed (the README
already pins them in pairs). A release that changes only the launcher still ships the whole folder; per-file hashes let the
client reuse every unchanged file from the current version instead of re-extracting it (section 5).

External mods and Workshop items are never touched. A mod layer a player added is only a path in a profile.

## 3. Release feed and channels

Request `GET https://api.github.com/repos/EaW-Revised/EaW-Revised/releases?per_page=30` (one page; a second page only if
needed to find a stable). Published releases are visible without a token; drafts are not. Rules:

- Serial, infrequent: at most one automatic check per 12 h, always on an explicit button press. Cache the `ETag`; send
  `If-None-Match`. On 403/429 honour `Retry-After` / `x-ratelimit-reset` and back off. Bounded response size (2 MiB).
- **Channels**: `stable` = releases with `prerelease == false`; `preview` = both (the newest of either). Default `stable`.
  Setting `updates/channel`. Draft releases are never listed. Order candidates by parsed semantic version of the tag
  (`v0.3.1` -> 0.3.1; suffix `-preview.N` sorts before the plain release), never by API order.
  Owner rule 12-07: a Preview player is also offered a newer **stable** release (`0.3.13-preview.N` < `0.3.13` <
  `0.3.14-preview.1`); the setting stays `preview`, so a later preview that is newer than the installed stable is offered
  again. Never a downgrade: only versions above the installed one and the channel's highest accepted version are offered.
  The manifest's `channel` must match the release, but Preview accepts `stable` and `preview` manifests (Stable only
  `stable`, Private only `private`; `UpdateRules.channel_accepts`). Manifests and schema 1 are unchanged: launchers up to
  0.2.4 still refuse a stable manifest on Preview until they have taken a release that carries this launcher.
- A candidate must offer exactly one asset named `update-manifest.json` and exactly one Windows player zip that the manifest
  names. Anything else: "no update available" with a diagnostic, never a guess.
- Release notes (the release body) are shown as plain text; no HTML or links are executed.

### Manifest (`update-manifest.json`, schema 1, new release asset)

```json
{
  "schema": 1,
  "project": "eaw-revised",
  "tag": "v0.3.2",
  "version": "0.3.2",
  "channel": "stable",
  "build_id": "<engine build identity>",
  "min_updater": 1,
  "archive": {"name": "eaw-revised-0.3.2-windows-x64-player.zip", "size": 113190745, "sha256": "<hex>"},
  "files": [
    {"path": "EAWR.exe", "size": 123, "sha256": "<hex>", "component": "game"},
    {"path": "launcher/project.godot", "size": 45, "sha256": "<hex>", "component": "launcher"}
  ],
  "notes": "plain text"
}
```

- **Per-file sha256** for every file in the folder (the same data as the folder's `SHA256SUMS`, plus size and component). The
  manifest also states the whole-archive hash and size.
- Strict parsing: unknown schema rejected; duplicate JSON keys rejected; `path` must be relative, forward-slash, no `..`,
  no drive, no empty segment, no alternate stream, unique case-insensitively; sizes are non-negative integers under limits
  (file count <= 20 000, expanded bytes <= 4 GiB, manifest <= 2 MiB); hashes are 64 lowercase hex characters;
  `tag`/`channel` must agree with the listing entry it came from; `build_id` is an opaque validated name.
- The release packager must produce this file (a change in the game repository, `tools/release/package_release.py`; not part
  of this work). Until it exists, a release without it is not updatable and the player sees "download manually".
- Asset URLs are taken from the listing's `browser_download_url`, HTTPS only, at most five redirects, host allowlist
  `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`; any other host fails closed.

## 4. Download and resume

- Starts only after the player clicks **Download** (sees version, build id, size, notes). Free space is checked first:
  `archive size + expanded size + current version size` must fit with 10 % margin, else a clear message, nothing written.
- The archive goes to `<updates>/staging/<version>.part` through Godot `HTTPRequest` with `download_file`. A sidecar
  `<version>.part.json` records the URL, expected size, sha256 and ETag/`Last-Modified` of the asset.
- **Resume**: when a `.part` exists and its sidecar still matches the manifest, request `Range: bytes=<have>-`. Accept only a
  `206` whose `Content-Range` starts at `<have>` and whose total equals the manifest size; a `200` (server ignored the range),
  a mismatch, or a part larger than expected deletes the part and restarts from zero. The whole archive is hashed at the end;
  a wrong hash deletes it and reports corruption (no retry loop; the player presses Download again).
- Every whole-file step of the download (the hash of a kept `.part`/`.next`, the copy that replaces a rename Windows
  refused, the append of a resumed piece) runs on a worker thread (launcher#128); each file is hashed once, and a cancel
  during such a step changes no file.
- Cancel keeps the part. Closing the launcher keeps it. A part older than 14 days or for another version is deleted.
- Transient failures (timeout, reset, 5xx): up to 3 automatic retries with backoff 2/8/30 s, each resuming.

## 5. Verify and stage (per-file)

1. Archive size and sha256 equal the manifest. Hash is computed from the bytes on disk after the transfer.
2. Extract into a **new** directory `<updates>/versions/<version>.new/` (same filesystem as the final place). Entries not in
   the manifest, or whose path fails the same path rules, abort the extraction (zip slip, absolute, `..`, links, case
   collisions). Bounded count and expanded bytes.
3. Hash **every extracted file** and compare with the manifest (`sha256` and `size`); any difference or any missing/extra
   file aborts and deletes the staging folder. This is what per-file hashes buy: the final tree is proven file by file, not
   only through the zip.
4. Rename `.new` to `versions/<version>/` and write `versions/<version>/.verified` (manifest hash, time). Only a folder with
   that marker can ever be selected.

(Reuse of unchanged files from the current version by hard link or copy is a later optimisation; correctness never depends on
it, and the first implementation extracts everything.)

## 6. Atomic swap, rollback, and replacing the running launcher

### Layout

```
<kit folder>/                   (the folder the player unzipped)
  updates/                      made by this kit, used by this kit only
    current.json                {"version", "build_id"}      <- the pointer
    previous.json               same shape, N-1
    state.json                  journal, highest accepted version per channel, ETag of listing.json, and this kit's
                                channel, release, last check, known update and dismissed version
    listing.json                cached release list
    staging/                    *.part, *.part.json
    versions/<version>/         complete verified player folders (".confirmed" once one has come up)
    helper/                     copy of the helper script (section 6.3)
  user data stays where it is today (Godot user:// and the game's user-data), NOT under versions/
```

The store is `updates/` in the folder the launcher runs from (`UpdateHome.store_root`); a version installed there
(`updates/versions/<v>/`, with its `.verified` marker) uses that same store. Two kits on one PC therefore never see each
other (game#10141: up to 0.2.6 one store in `user://updates` was shared, so a stable kit started whatever another kit had
installed). The other update settings (the on/off switch, check at start, proxy, private access) stay in the user data
folder, one per Windows user.

- **Channel per kit**: the choice in the UI is stored in that kit's `state.json` and changes that kit only; the per-user
  value older launchers wrote is ignored. Without a choice a kit follows its own release: a pre-release is **Preview**,
  any other **Stable** (a private test kit reports the plain game version, so **Private** is always a choice). The
  release is recorded by each start of the kit folder, so a version installed under it follows the same default. The last check, the known update and the
  dismissed version are per kit too. The AppImage keeps all of these per user.
- **Folder that cannot be written** (for example under Program Files): no checks and no hand-over; the update strip and
  the About panel say "Updates need a folder you can write to; move the game folder, for example to Documents, to get
  updates." The channel list is disabled there, because a choice could not be saved. The game works as usual. There is no
  fallback to the user data folder.
- **The old shared store** (`UpdateLegacy`, Windows): each kit looks at it once (`shared_store_checked` in its
  `state.json`), from outside it. A `versions/` that is a link or junction is never entered: the whole store stays.
  **If it holds a version newer than the kit's release** (a private test kit compares by
  the version in its tag; a name that cannot be compared counts as newer) the whole store is left as it is and one line
  is logged. Otherwise its installed versions and extraction leftovers are removed (only folders the updater made: a
  verified one, or `<version>.new` / `kit-<version>.new`), and when that empties `versions/`
  also `versions/`, `staging/`, `helper/`, `current.json`, `previous.json` and `state.json`; the bytes freed are logged
  and nothing else in user data is touched. Folders the issue #96 heal changed (the remembered one, and every folder in
  the native launcher log) get their start scene back from the heal's backup. While a program from the store runs (an
  executable or library cannot be opened for writing, or a version folder cannot be renamed) a later start tries again.
  A kit folder that cannot be written never touches it.
- **An install updated by 0.2.6 or older** is itself inside the old store when it first runs 0.2.7. It keeps working
  there (and heals as in 6.3a). Only a kit at least as new as everything in that store removes it.
- **Linux AppImage**: unchanged; the image is replaced in place and keeps `<name>.previous`.

### 6.1 Why not rename directories

Velopack's Windows apply does two renames (current -> old, new -> current) and a restore if the second fails; the restore can
itself fail and leave the app in a broken state. We do not swap directories at all: every version already sits in its own
folder, and **switching = replacing one small pointer file**.

### 6.2 Pointer swap

1. Write `current.json.tmp` in the same directory, flush, then replace `current.json` (rename over; on Windows
   `MoveFileEx(REPLACE_EXISTING)` through Godot `DirAccess.rename`, which replaces on Windows and POSIX). Before replacing,
   copy the old `current.json` to `previous.json` the same way.
2. A journal entry in `state.json` (`{"op":"switch","from","to","phase"}`) is written before and cleared after. On every start
   the updater reads `current.json`; if it is missing, unreadable, or points at a folder without `.verified`, it uses
   `previous.json`, then the newest verified folder that has come up before, and shows "the update did not complete; you
   are on version X".
   A half-written pointer is impossible to select: reading validates JSON, version name and `.verified`.
3. Nothing is deleted during the switch. After the new version has started and the player confirms it works (or after one
   clean start), cleanup removes versions older than N-1, only inside `updates/versions/`, only folders the updater created,
   never while a game or manager instance may use them (see 6.4).

**Rollback** = swap the two pointers (`previous` becomes `current`, the failed one becomes `previous`) with the same primitive.
It is offered after a failed start (the new version did not reach "ready" within 60 s, or crashed on the first run: a
`pending-confirm` flag in `state.json` that the new launcher clears when its main screen is ready) (the manual **Go back** button was removed, owner decision game#8883; the store keeps N-1 for that recovery). Rollback never lowers the "highest accepted version" watermark, so a rolled-back
version is not offered again automatically (the player can re-select it).

Crash points are the testable set: after download, after extraction, after `.verified`, after writing `current.json.tmp`, after
the rename, before/after journal clear. At each one the old version must still be selectable.

### 6.3 Replacing the running launcher (helper/wait pattern)

The launcher is a Godot project that the game's runtime starts with `--path launcher`; with the pointer scheme the *running*
process never has to overwrite itself. What needs a helper is **starting the new version after the old one exits** (and any
file the old one still holds open). MO2's `selfupdater.cpp` has no helper or wait (it runs an installer and quits); the
pattern comes from Velopack's `start_windows_impl.rs` (stub waits for the parent, then runs the new build) and is reimplemented.

1. The launcher writes the pointer swap (6.2), copies `helper/apply_update.gd` out of the project into `updates/helper/`
   (a copy, so it does not depend on the folder being replaced), and starts the helper: the same Godot runtime,
   `--headless --script <helper copy> -- --wait-pid <launcher pid> --start <command>`, no console window.
2. The launcher quits. The helper polls `OS.is_process_running(pid)` (up to 30 s), then verifies the target version has
   `.verified`, then starts the new launcher (`Revised Launcher` entry or `godot --path versions/<v>/launcher ...` with the same
   arguments) and exits. If the wait times out or the start fails, the helper restores `previous.json` and starts the old
   launcher (the folder was never changed).
3. The helper is a plain text script in the old and new versions; its source is covered by the per-file hashes of the version
   that shipped it. It runs with the user's rights; it contains no download or network code.

### 6.3a Every start path ends in the selected version (issue #96)

The native entry points (`Revised Launcher.exe`, the shortcut, `EAWR.exe --mods`) start the launcher project of the folder they
live in and never read `updates/`. So the pointer is honoured in the launcher itself:

- **Portable folder** (the unzipped player folder, not under `versions/`): at the start `UpdateHandover.on_start` resolves
  `current.json`, else `previous.json`, else the newest folder of this folder's own `updates/` that has come up before
  (`UpdateStore.resolve`). When that version is
  newer than the folder's own game release, the launcher restarts into it through the normal helper. The target lives under
  `versions/`, and a managed folder never hands over, so there is no loop. A start that reaches the main screen marks its
  version `.confirmed`. A version without that mark, however it was chosen, is handed over to at most twice (Install
  begins again),
  then the folder's own launcher runs. The launcher counts per version (`version_tries` in `state.json`); a healed
  folder's stub counts in the plain number `handoff_tries`, which that folder's own 0.2.6 launcher shares, so the two
  stop together. A corrupt pointer or a missing `.verified` marker falls back
  as above; nothing verified means the folder runs itself. A folder that is as new or newer than the selection stays.
- **Channel** (game#10141): on **Stable** a preview is never started. When the selection is a preview, the newest
  `.confirmed` stable below it is used if it is newer than the folder, else the folder itself; a stable that is only
  downloaded or has never come up is not used, and still waits for **Install**.
  The pointer is not changed, so **Preview** returns to the preview. Nothing is downgraded.
  Private kit names are not versions and behave as before.
- **Already split installs** (an older launcher in the original folder, which never reads the pointer), only while the
  version still lives in the old shared store: the FIRST start of the selected version (the start that confirms it) heals
  the ONE original folder that started the update (`UpdateOriginalHeal`). A kit's own store heals nothing.
  - *Where the folder comes from.* The 0.1.37 helper starts the new `EAWR.exe` with `--mods --user-data <native user-data>
    --game-root <..>` (`main.gd` `_restart_into`, native args). The native launcher appends `starting <folder>/godot/<engine>`
    to its own log `<user-data>/launcher/launcher.log` (`launcher_flow.cpp`, `log.line("starting ...")`; instances 2 to 8 use
    `<user-data>/instances/<n>/launcher/launcher.log`): the folder that holds `next-action.json`. The user-data folder is NOT
    the launcher's own `user://` (`EAWR Mods`): by default it is `%APPDATA%\Godot\app_userdata\EAWR Viewer`. The new version
    reads the log of its own session (`UpdateHandover.native_log`) and takes ONLY the start line directly before its own
    start line, and only when that line is a player folder (not a managed one): the session that was replaced. A managed
    version started from another managed version (versions/A to versions/B) uses the remembered original folder; for an
    older install without that record it walks back through the contiguous managed starts to the nearest earlier original,
    only if that folder already has our handover, backup and old starter. It does not skip an unrelated intervening folder.
    The chosen folder is retained in `state.json` for later updates, and every managed start retries an unfinished migration.
    If an older install has no remembered folder and its native log no longer contains the original, it cannot be located safely;
    starting the original folder once supplies its path again.
  - *What it does.* The folder is remembered in `state.json` (`heal_folder`), checked as a player folder (`EAWR.exe`,
    either `EAWR Mods.exe` or `Revised Launcher.exe`, `launcher/project.godot` named "EAWR Mods" or "Revised Launcher", `launcher/main.tscn`), and its start scene line changes
    to `res://handover/handover_stub.tscn`. The new text is written to `project.godot.tmp` in the same folder, read back, and
    renamed over `project.godot` (on Windows the rename may remove the target first, so a crash in that microsecond window could leave no `project.godot`; the backup is the way back). A failed or short write removes the temp file and leaves `project.godot` as it was (the
    kept `heal_folder` retries it at the next managed start). A backup `project.godot.before-handover` is taken from the
    file as it is just before the change. The stub and a copy of the helper go to `launcher/handover/`; after a failure the
    copied stub files or the backup may remain (nothing starts them). Once the selected version confirms, the new starter is copied into the original folder, its owned desktop shortcut is migrated, and the old starter is removed; failures are retried.
  - *Later starts do nothing.* Only the start that confirms a version picks a new heal target; a second start of the same
    version changes nothing. The heal also runs with updates switched off (the version is already installed; no network).
  - *Opt out and undo.* A file `launcher/handover.off` in the original folder keeps it untouched. To undo by hand, copy
    `project.godot.before-handover` over `project.godot` and delete `handover/`. Unzipping a new package over the folder
    restores `project.godot` too and leaves `handover/` orphaned and harmless.
  - The stub asks the native parent for the same `apply-update` restart the launcher writes and quits; with nothing to hand
    over to it opens the folder's own launcher. It needs the folder to be writable; if it is not, nothing changes and the
    player uses the selected version's own `Revised Launcher.exe`.
  - *Reach.* The heal belongs to the NEW version, so it runs in the first start of the next version that ships a launcher
    with this change; an old 0.1.37 launcher offers that version (the watermark is the installed version, so a newer one is
    offered). Players who already updated once with a 0.1.37 launcher run the updated version through its own `EAWR Mods.exe`
    under `%APPDATA%\Godot\app_userdata\EAWR Mods\updates\versions\<v>\` until then.

### 6.4 Running processes

Activation (the pointer swap plus relaunch) is refused while `game-running.json` / `launch-result.json` show a pending or
running game, or when those files are unreadable. The player is asked to close the game first. A download may continue while
the game runs; only activation waits. Cleanup of old folders also waits.

### 6.5 Profile layer roots

Profiles store absolute layer roots; a bundled `Revised/Data` root points into one version's folder. The engine re-resolves a
missing bundled root by key (existing behaviour of `builtin:revised`); retaining N-1 means the old root still exists after an
update, so an old profile keeps working on the old layer until the game re-resolves it. A version-aware remap in the engine is
a game-repository dependency tracked outside this note; the launcher never rewrites profile files (the service does).

## 7. Offline, proxy and failure behaviour

- Startup checks begin once the service reports the installed version, without blocking manager or Play. Listing and
  manifest requests share a five-second deadline. Offline, DNS failure, timeout, TLS error, rate limit and missing manifest
  are silent during an automatic check; a successful offer uses the normal update-available line. Manual checks show errors
  in that line, never a modal. Automatic checks keep the 12-hour spacing and cached listing/ETag. HTTP 403/429 defer both
  manual and automatic checks until Retry-After and X-RateLimit-Reset expire, capped at one hour (also the fallback when
  neither header is usable). Invalid or past values are ignored. Excessive deadlines saved by older launchers are shortened
  and persisted on load so the cap does not slide on restart; manual checks can always retry after that hour. Transcript
  playback never starts an automatic check.
- Proxy: Godot `HTTPRequest` honours the system proxy settings it can read; the launcher adds the optional setting
  `updates/proxy` (`host:port`, HTTP proxy, no credentials stored). No proxy autodiscovery beyond what the engine does.
- A failed or aborted update never changes the selected version. Disabling updates stops all requests and cancels an in-flight
  one at once.
- The check sends no identifying data (no user id, no mod names, no paths); only the ordinary request, a fixed `User-Agent`
  (`eawr-launcher/<version>`) and the cache validator.

## 8. Tests (no real network)

A local fake release server (`tools/fake_release_server.py`, Python standard library) serves a GitHub-shaped `/releases` listing,
a manifest and a zip built from a synthetic tree by the test; modes: ranges honoured, ranges ignored (200), truncated body, wrong
hash, a flipped byte in one file, extra file, zip slip entry, 404, 403 with `Retry-After`, redirect to an unlisted host, slow
response. GDScript unit tests cover the manifest/version/feed/pointer logic on temporary folders; a headless integration run
drives the real client against the fake server. No test touches the internet; the repo has no CI workflows.

## 9. Open owner question: manifest integrity

**Question for the owner.** The manifest and the archive travel over HTTPS from GitHub. Do we (A) trust **HTTPS plus the hash
manifest** (hashes inside a manifest hosted next to the archive: protects against corruption and a bad mirror/CDN edge, but not
against someone who can edit the release assets, e.g. a stolen GitHub account), or (B) require a **signed manifest** (a detached
signature the launcher checks against a public key built into it: also protects against a stolen account, costs a private key
that only the owner holds, a signing step in every release, a rotation plan, and a verifier in the launcher)?

This note does not choose. The first implementation is **A** and is built so that B is an additive step: the verifier is one
function applied to the manifest bytes before parsing, absent today. Releases remain unsigned binaries either way (owner
2026-10-16). See `docs/design/launcher-updater.md` in the game repository for the full B design (minisign, key custody,
rotation, sequence watermark).

## 10. Settings and UI

Settings in the shared `launcher-settings.json` (`user://`), all under an `updates` object: `enabled` (default `true` only when absent),
`check_on_start` (default `true` once enabled), `proxy` (default empty), `etag`, `retry_until`, `startup_notice_seen`.
Per kit, in its `updates/state.json` (section 6): `channel` (`stable`|`preview`|`private`, default from the kit's
release), `last_check`, `available_version`, `dismissed_version`, `highest` per channel. With `enabled` false the Updates tab shows one line and a switch; nothing
else runs. When enabled: **Check now**, current/candidate version and build id, notes, **Download**, progress with Cancel,
**Install and restart**. There is no manual go-back button (owner, game#8883); N-1 and the helper recovery stay. Texts are plain; status uses text, keyboard and controller focus follow layout.

**Where it sits (0.1.38, #8851).** The header shows `Game <version>`, then the launcher version and the game build's release date
(from the cached release listing; no date is shown when it is not cached), and an **About** button with an orange dot while an update
is known. Everything above (switch, channel Stable / Preview / Private, Check now, Download, Install, Private test kits) lives
in the About panel. Under the header an **update strip** is always on the main window and cannot be dismissed: *Update available: <version>*
with **Update now** and **What is new** (the channel is named when it is not Stable); a download with progress and **Cancel**; a failure with
its reason and **Retry**; and, with automatic checks off, the last known result with its date and **Check now**
(*No update known - last checked 28 Nov 2026*). With the switch off, **Check now** is a manual request for this session: it may check,
download and install on request, and nothing runs by itself; toggling the switch ends that. Checks on and nothing to report shows no strip.
Changing the channel checks the new channel at once, so the strip follows it.

## 11. Delivery

1. This note (PR 1, draft).
2. Client behind the setting (originally off by default; changed to default-on checks on 2026-11-17): version/feed/manifest/download/stage/pointer/helper and the Updates tab (PR 2).
3. Fake release server and tests (PR 3, may be folded into PR 2 if small).

## 12. References checked

Velopack `apply_windows_impl.rs` and `start_windows_impl.rs` (MIT): two-rename swap with restore, parent-wait stub.
MO2 `selfupdater.cpp` (GPL-3.0-or-later): downloads an installer, runs it, quits; no helper. GitHub REST Releases and rate-limit
documentation. Nothing from these is copied in this change.

## 13. Private test channel (owner decision 2026-11-20)

Invited testers can receive test kits that are not public. Kits are published as releases of a private repository (the
owner decides which one); each tester gets a read-only access token for that repository, created and handed out privately.
The launcher side is a third channel, **Private**, next to Stable and Preview; Stable and Preview behave exactly as before.

- **Setup.** The Updates strip has a **Private test kits...** button. It opens a box for the repository (`owner/name`) and
  the token. Both are stored only in the `updates` object of `launcher-settings.json` (`private_repo`, `private_token`).
  The public source names no private repository and holds no token. The Private choice stays greyed out until both are
  saved and valid; **Remove access** forgets both and returns to Stable. The token field hides its input and is emptied when
  saved; the saved token is never shown again.
- **Listing.** `GET /repos/<repo>/releases?per_page=30` with `Authorization: Bearer <token>`. Only non-draft releases whose
  tag is `kit-<version>` count (`<version>` parses like any release version, no leading `v`; use `<next version>-kit.<n>`).
  They are listed newest first by version, then publish time. Nothing else in the repository is ever offered, even a newer
  public-looking tag. Not cached on disk (no ETag): one request per check.
- **Assets.** The release's `url` (API asset address) is requested with `Accept: application/octet-stream`. GitHub answers
  302 to a signed download address on another host; that hop never carries the token. The token goes only to the first
  address and only when it is `https://api.github.com` (the loopback fake server in tests), never to another origin, never
  over plain http.
- **Manifest and verification.** Same `update-manifest.json` schema 1 as the public channel, with `channel: "private"` and
  `tag: "kit-<version>"`; channel and tag must agree with each other and with the listing, so a public manifest cannot be
  installed as a kit and the other way round. The whole archive hash, size and every file's hash are checked before
  anything is installed, and a mismatch refuses the install (section 5).
- **Folder.** A kit is stored under `versions/kit-<version>/` (its whole tag), so it can never share a folder, or a
  `.verified` marker, with a public version of the same number.
- **Warning and downgrade guards.** While Private is selected the strip shows "Private test kit" and a warning (not
  supported, may not load public saves or profiles, do not share). The player must answer an explicit yes before: a kit older
  than the installed version is downloaded or installed; a public build replaces an installed kit; the channel moves from
  Private back to Stable or Preview (or the access is removed) while a kit is the selected version. A public build that is
  older than the installed kit is offered only when the player then chooses Preview (section 15), and asks.
- **The token never appears** in a URL, a command line, a log or status line (every status and error text is redacted), the
  listing cache, staging files, pointers, the helper's arguments, or a crash report (the launcher writes none). It lives in
  `launcher-settings.json` in the launcher's user data folder, plain text, like every other launcher setting, so it is as
  private as that folder; a tester who stops using the channel presses Remove access, and the owner revokes it per tester.
- **Tests** use the fake release server's `private_*` modes (a dummy token and repository, a second origin for the
  redirect) and assert that the dummy token reaches only the API origin and appears in no output, status line or file but
  the settings file.

## 14. Going back from a preview to stable (launcher#223)

**Offer.** On the Stable channel, an installed preview that is newer than every stable is offered the newest stable
(`UpdateFeed.older_stable`), never below a stable this install already accepted, and never for a private test kit.
It is never pushed at startup: choosing Stable asks, and the strip keeps the offer. The question says that saves
made in the preview may not load and are kept. Nothing of the player's (profiles, mods, settings, saves) is moved.

**The choice is not a switch.** On a preview, picking Stable is kept as `wanted_channel`; the saved `channel`, which
the hand-over and already published folder launchers read, stays until a stable has started. A No, a failed download
or a stable that never starts therefore leaves the next start on the same preview. Going back sets the kit's saved
channel to Preview for the same reason.

**Windows folder installs** (`UpdateDowngrade`). The older release goes into the shared store of launchers before
game#10141 (`user://updates`), not into the kit's `updates/`: a stable launcher from before #10141 does not know a
kit store, so it would never confirm its start there and the hand-over would give up on it. The folder the player
unzipped gets the issue #96 hand-over start scene, which follows the shared store; `launcher/handover.off` refuses
the whole step before anything is downloaded. The per-user channel is set to Stable (what those launchers read) and
the shared `state.json` keeps no per-kit values. It carries `chosen_stable`, which stops the one-time removal of the
old store. Kits published before this do not know that mark: a newer one unzipped later can still remove the store,
and the old folder then starts its own release again.

**Rollback.** A stable that never comes up after going back is tried twice from the old folder, then that folder
starts its own launcher. A preview that the folder installed itself is handed over to again; a folder that followed
the shared store starts its own release. The two tries hold for the switch itself: once 0.3.14.2 has started, it
rewrites the folder's stub with its own, which retries a later unconfirmed version every time.
Switching back to Preview installs into the same shared store. **Linux** replaces the AppImage as for any update and
forgets the preview as an accepted version, so Preview offers it again.

## 15. Leaving a private test kit for Preview (launcher#226)

**Cause.** A kit's build is labelled `<release>-kit.N`, but its `game_release` is the plain release, which ranks above
every preview of that release. Choosing Preview therefore found nothing newer.

**Knowing a kit.** A kit unzipped by hand has no `kit-<tag>` folder to show what it is, so the service's `engine_build`
decides (`UpdateRules.is_kit_build`): its label is the release version with a suffix that is not `-preview.N` or `-rcN`.

**Offer.** On a kit, choosing Preview takes the channel's newest public release, whatever its number and whatever this
folder accepted before. A release that does not rank above the kit is flagged `downgrade`: the question says saves made
in the kit may not load and are kept. Any public release chosen this way needs a yes and is never installed by itself.

**The same way as section 14.** The release goes into the shared store, the unzipped folder gets the hand-over start
scene, and the shared store carries `chosen_stable` (now: "the player switched into this store"). The kit folder keeps
its saved channel, so a No, a failed download or a release that never comes up leaves the kit as it was; the choice is
kept as `wanted_channel`. The new release reads its own channel in the shared store (a stable taken on Preview is told
`preview`). This holds for a higher-numbered preview too: in the kit's own `updates/` it would need the saved channel
changed before it had started. **Private** still works from the new release and installs the kit into the same store.
**Linux** saves `preview` just before the image is swapped.

**Limits.** The fix has to be in the launcher the kit carries. Folders that already follow the shared store follow the
switch too, and section 14's note about kits published earlier removing that store applies here.

## 16. macOS

### Step 1: find the update, open its page (implemented)

- The Mac launcher reads the same release list, with the same channels, spacing and off switch. It reads only
  `update-manifest-macos.json`, which has the form of the Linux sidecar: `platform` "macos-arm64" and one zip (name, size,
  SHA-256). A release without that file has no Mac app and is passed over silently; the newest release that has one counts.
- **Open download page** replaces **Update now** and **Download**. It opens the release's page in the browser. Nothing is
  downloaded, verified or replaced by the launcher; the zip's SHA-256 is in `SHA256SUMS.txt` on that page.
- The browser marks the download as quarantined, so macOS asks the player to allow the new app once. That is wanted while the
  app is unsigned: the player's own yes is the only check that does not come from the release itself.
- State lives in the user data folder, not in `updates/` beside the launcher: that folder would be inside the app, which the
  player replaces, which macOS may run from a read-only copy, and whose signature a new file inside it would break.
- Undo is the player's: keep the old app until the new one works. Settings and saves are outside the app.

### Step 2: replace the app (design only)

Not built: every item under "To prove" decides whether it is safe, and none can be answered without a Mac.

1. **Refuse early** and fall back to step 1: the app path contains `/AppTranslocation/` (macOS runs a read-only copy), the folder
   that holds the app is not writable (a standard user in `/Applications`), there is no space for three copies, or a game runs.
2. **Download** the zip into a hidden staging folder beside the app (same volume), with the existing resume and SHA-256 check.
3. **Unpack** with `/usr/bin/ditto -x -k`, which keeps the execute permissions. Require exactly one `EAWR.app`, the expected
   bundle identifier and version, and `codesign --verify --deep --strict` on it. Then run the new launcher's self-check.
4. **Swap after quitting.** The engine loads project files by path while it runs, so a shell watchdog outside the app waits for the
   manager and the native launcher to end, renames `EAWR.app` to `EAWR.app.previous` and the new one into place. That is two
   renames, so a journal beside the app records the phase and the next start repairs an interrupted swap.
5. **Confirm or roll back** as for the AppImage: the new app confirms within the time limit, else the watchdog ends it, puts
   `EAWR.app.previous` back and starts that. The AppImage watchdog itself cannot be reused: it reads `/proc`, and it copies one
   file where this renames a folder.

**Quarantine.** An app that does not set `LSFileQuarantineEnabled` does not mark its downloads, so a replaced app would start with
no question from macOS. For an unsigned app that removes the last independent check: whoever can change a release can change its
hash too. Step 2 should therefore wait for a Developer ID signature and notarisation, and then require the new app to
carry the same team identifier as the running one.

**To prove on a real Mac**

| Question | Why it matters |
|---|---|
| Does macOS (App Management, 13 and newer) let an ad-hoc signed app, or a shell it started, rename its own bundle in `/Applications`? | It may ask for a permission or refuse; an ad-hoc signature has no team identifier to match |
| Does the replaced app start without a question, with its execute permissions and signatures intact? | Else every update ends in the rollback |
| What does a refused start look like to the watchdog? | The time limit must not run out while the player reads a macOS dialog |
| Does the path test find a translocated app? | Else the swap changes a temporary copy |
| Do kill, sleep and power loss between the renames recover? | The app must never be missing |

A hosted macOS runner can check the permissions, signatures, renames and rollback of a scripted swap. It cannot show the Gatekeeper and
App Management dialogs a player gets.
