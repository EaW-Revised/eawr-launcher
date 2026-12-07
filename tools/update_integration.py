"""Updater integration scenarios: the real GDScript client against the local fake release server.

Used by tools/run_tests.py. Each scenario starts tools/fake_release_server.py in a named mode (a thread in this
process, 127.0.0.1 only), runs project/tests/update_integration.tscn headless once, and checks both what the client
reported and which requests the server saw. No real network is used.
"""
from __future__ import annotations

import json
import re
from typing import Callable

import fake_release_server as fake


def ok(value: dict, key: str) -> bool:
    return bool(value.get(key, {}).get("ok"))


def installed(result: dict, version: str = "0.3.2") -> bool:
    return result["versions"] == [version] and result["current"].get("version") == version


def untouched(result: dict) -> bool:
    return result["versions"] == [] and result["current"] == {}


def kit_installed(result: dict) -> bool:
    return installed(result, fake.KIT_TAG)


def only_token_where_allowed(requests: list[dict]) -> bool:
    """The bearer token goes to the API origin and never to the second (download) origin."""
    bearer = "Bearer " + fake.DUMMY_TOKEN
    api = [r for r in requests if r["origin"] == "api"]
    cdn = [r for r in requests if r["origin"] == "cdn"]
    return bool(api) and all(r["authorization"] == bearer for r in api) and bool(cdn) \
        and all(r["authorization"] is None for r in cdn)


def archive_requests(requests: list[dict]) -> list[dict]:
    return [r for r in requests if r["path"].endswith(fake.ARCHIVE)]


# name -> (server mode, flow, channel, check(result, requests) -> failure text or "")
Scenario = tuple[str, str, str, Callable[[dict, list[dict]], str]]


def _expect(condition: bool, text: str) -> str:
    return "" if condition else text


PRIVATE_PATH = fake.PRIVATE_SLUG
SCENARIOS: dict[str, Scenario] = {
    "huge_retry_after_allows_manual_check_after_one_hour": ("listing_huge_retry", "bounded_backoff", "stable", lambda r, q: _expect(
        not ok(r, "check") and r["delay"] == 3600 and not ok(r, "during") and ok(r, "after")
        and r["after"].get("update") and len(q) == 3 and untouched(r),
        "a persisted 100-year Retry-After must still allow a real manual request after one hour")),
    "huge_reset_allows_manual_check_after_one_hour": ("listing_huge_reset", "bounded_backoff", "stable", lambda r, q: _expect(
        not ok(r, "check") and r["delay"] == 3600 and not ok(r, "during") and ok(r, "after")
        and r["after"].get("update") and len(q) == 3 and untouched(r),
        "an overflowing reset header must still allow a real manual request after one hour")),
    "legacy_saved_backoff_does_not_slide_on_restart": ("ok", "legacy_backoff", "stable", lambda r, q: _expect(
        r["check"].get("skipped") and r["delay"] == 3600 and not ok(r, "during") and ok(r, "after")
        and r["after"].get("update") and len(q) == 2 and untouched(r),
        "an old excessive saved deadline must be persisted with a finite cap and allow manual recovery")),
    "startup_panel_offers_without_downloading": ("ok", "panel_startup", "stable", lambda r, q: _expect(
        untouched(r) and r["responsive"] and not r["busy"] and r["download_offered"]
        and r["status"] == "Version 0.3.2 is available." and "GitHub" in r["notice"]
        and len(q) == 2 and not archive_requests(q),
        "startup should offer the version once without blocking the panel or downloading")),
    "startup_notes_fall_back_to_the_release_body": ("empty_notes", "panel_startup", "stable", lambda r, q: _expect(
        r["notes"] == "0.3.2\nRelease body from the listing." and untouched(r) and not archive_requests(q),
        "an empty manifest notes field must show the release body in the panel after the startup check")),
    "manual_check_notes_fall_back_to_the_release_body": ("empty_notes", "panel_manual", "stable", lambda r, q: _expect(
        r["notes"] == "0.3.2\nRelease body from the listing." and untouched(r),
        "an empty manifest notes field must show the release body in the panel after Check now")),
    "manifest_notes_win_over_the_release_body": ("ok", "panel_startup", "stable", lambda r, q: _expect(
        r["notes"] == "0.3.2\nFake release notes." and untouched(r),
        "notes from the manifest are shown as before")),
    "startup_prompt_shows_once_and_no_does_not_install": ("ok", "panel_prompt_no", "stable", lambda r, q: _expect(
        r["prompt_visible"] and r["prompt_text"] == "Update ready: 0.3.2 on stable. Update now?"
        and r["dismissed"] == "0.3.2" and not r["prompt_again"] and untouched(r) and not archive_requests(q),
        "startup asks once; No remembers the version, asks no more for it and downloads nothing")),
    "startup_prompt_yes_downloads_and_installs": ("ok", "panel_prompt_yes", "stable", lambda r, q: _expect(
        r["prompt_visible"] and r["restarts"] == ["0.3.2"] and installed(r),
        "Yes runs the normal download and install and asks for the restart")),
    "startup_prompt_never_for_manual_check": ("ok", "panel_manual", "stable", lambda r, q: _expect(
        not r["prompt_visible"] and r["download_offered"] and untouched(r),
        "a manual Check now keeps its old behaviour and never pops the question")),
    "startup_prompt_offline_is_silent": ("ok", "panel_offline", "stable", lambda r, q: _expect(
        not r["prompt_visible"] and q == [], "offline startup shows no question")),
    "startup_offline_is_silent": ("ok", "auto_offline", "stable", lambda r, q: _expect(
        not ok(r, "check") and r["messages"] == ["Could not check for updates right now."] and untouched(r) and q == [],
        "offline automatic checks say one quiet line and make no requests to the release server")),
    "startup_panel_offline_is_silent": ("ok", "panel_offline", "stable", lambda r, q: _expect(
        r["status"] == "Could not check for updates right now." and r["responsive"] and not r["busy"] and untouched(r) and q == [],
        "offline startup leaves the panel usable with one quiet line")),
    "startup_timeout_keeps_ui_responsive": ("slow_listing", "panel_timeout", "stable", lambda r, q: _expect(
        r["status"] == "Could not check for updates right now." and r["responsive"] and not r["busy"] and r["deadline"] == 0
        and r["frames"] > 10 and 4500 <= r["elapsed_ms"] < 6500 and len(q) == 1 and untouched(r),
        "a slow startup check must end in five seconds while UI frames continue")),
    "startup_switch_off_cancels_check": ("slow_listing", "panel_cancel", "stable", lambda r, q: _expect(
        r["status"] == "Updates are off." and r["responsive"] and not r["busy"] and not r["enabled"]
        and r["elapsed_ms"] < 2000 and len(q) <= 1 and untouched(r),
        "switching off during a check must cancel it without further requests or an error status")),
    "startup_explicit_opt_out": ("ok", "panel_opt_out", "stable", lambda r, q: _expect(
        r["status"] == "Updates are off." and r["notice"] == "" and untouched(r) and q == [],
        "explicit off must suppress both startup traffic and the first-run note")),
    "startup_check_on_start_opt_out": ("ok", "panel_no_start", "stable", lambda r, q: _expect(
        r["status"] == "" and untouched(r) and q == [],
        "an explicit check-on-start opt-out must suppress startup traffic")),
    "startup_spacing_and_etag_cache": ("ok", "auto_twice", "stable", lambda r, q: _expect(
        ok(r, "check") and ok(r, "check2") and not r["check2"].get("skipped") and ok(r, "check3")
        and any(x["if_none_match"] for x in q) and untouched(r) and not archive_requests(q),
        "a pending update is rechecked inside the spacing and rechecks reuse the listing etag")),
    "startup_403_backs_off_even_manual": ("listing_403", "auto_rate", "stable", lambda r, q: _expect(
        not ok(r, "check") and r["messages"] == ["Could not check for updates right now."] and r["check2"].get("skipped")
        and not ok(r, "check3") and r["retry_until"] > 0 and len(q) == 1 and untouched(r),
        "403 says one quiet line at startup and prevent both automatic and manual retry storms")),
    "startup_429_backs_off_even_manual": ("listing_429", "auto_rate", "stable", lambda r, q: _expect(
        not ok(r, "check") and r["messages"] == ["Could not check for updates right now."] and r["check2"].get("skipped")
        and not ok(r, "check3") and r["retry_until"] > 0 and len(q) == 1 and untouched(r),
        "429 says one quiet line at startup and prevent both automatic and manual retry storms")),
    "recover_complete_part_without_sidecar": ("ok", "recover_part", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r) and len(archive_requests(q)) == 1 and r["staging"] == [],
        "a manifest-matching part needs no sidecar and no second archive request")),
    "recover_complete_response_without_sidecar": ("ok", "recover_next", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r) and len(archive_requests(q)) == 1 and r["staging"] == [],
        "a manifest-matching response is verified and installed without downloading again")),
    "happy_path": ("ok", "full", "stable", lambda r, q: _expect(
        ok(r, "check") and ok(r, "fetch") and ok(r, "activate") and installed(r)
        and all(x["user_agent"].startswith("eawr-launcher/") for x in q) and r["staging"] == [],
        "check, download, stage and activate should all succeed and leave no staging files")),
    "resume_after_broken_transfer": ("truncate_once", "full", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r) and any(x["range"] for x in archive_requests(q)),
        "a broken transfer should be resumed with a Range request and finish")),
    "range_ignored_restarts": ("ignore_range", "full", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r) and any(x["range"] for x in archive_requests(q)),
        "a server that ignores Range must still end with a verified install")),
    "corrupt_archive_refused": ("corrupt_archive", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r) and "activate" not in r,
        "an archive that does not match the manifest hash must install nothing")),
    "flipped_file_refused": ("flipped_file", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r) and "activate" not in r,
        "one file that differs from its per-file hash must install nothing")),
    "unlisted_file_refused": ("extra_file", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r), "a file the manifest does not list must be refused")),
    "zip_slip_refused": ("zip_slip", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r), "an entry that escapes the folder must be refused")),
    "missing_archive_no_retry_storm": ("archive_404", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r) and len(archive_requests(q)) == 1,
        "a 404 on the archive fails once, without retries")),
    "rate_limited_listing": ("listing_403", "full", "stable", lambda r, q: _expect(
        not ok(r, "check") and "120" in r["check"]["error"] and untouched(r),
        "a 403 with Retry-After is reported with the wait and installs nothing")),
    "foreign_redirect_refused": ("redirect_foreign", "full", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and untouched(r), "a redirect to a host that is not allowed must fail closed")),
    "allowed_redirect_followed": ("redirect_ok", "full", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r), "a redirect inside the allowlist is followed")),
    "stable_ignores_preview": ("preview_only", "full", "stable", lambda r, q: _expect(
        ok(r, "check") and not r["check"].get("update") and untouched(r),
        "the stable channel must not offer a pre-release")),
    "preview_channel_offers_preview": ("preview_only", "full", "preview", lambda r, q: _expect(
        ok(r, "fetch") and installed(r), "the preview channel installs a pre-release")),
    "preview_channel_takes_newer_stable": ("ok", "full", "preview", lambda r, q: _expect(
        ok(r, "fetch") and ok(r, "activate") and installed(r) and r["channel"] == "preview"
        and r["state"]["highest"].get("preview") == "0.3.2",
        "a preview-channel install takes the newer stable release, stays on the preview channel and records it")),
    "cancel_while_verifying_installs_nothing": ("ok", "cancel_stage", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and "cancelled" in r["fetch"]["error"] and untouched(r) and "activate" not in r
        and r["version_dirs"] == [],
        "a cancel during the archive check or extraction must leave no version folder, half-extracted or verified")),
    "cancel_during_transfer_is_not_retried": ("stall_archive", "cancel_transfer", "stable", lambda r, q: _expect(
        not ok(r, "fetch") and "cancelled" in r["fetch"]["error"] and len(archive_requests(q)) == 1
        and fake.ARCHIVE + ".part" in r["staging"] and untouched(r),
        "a player Cancel during the transfer ends the download at once (no retry) and keeps what arrived")),
    "stale_unverified_folder_replaced": ("ok", "stale", "stable", lambda r, q: _expect(
        ok(r, "fetch") and installed(r), "an unverified leftover folder of the same version is replaced")),
    "part_survives_unreachable_and_refusal_is_final": ("ok", "unreachable", "stable", lambda r, q: _expect(
        not r["unreachable"]["ok"] and not r["refused"]["ok"] and r["refused"].get("refused") is True
        and r["part_size"] == 10 and q == [],
        "a failed connection keeps the partial file and a refused host is flagged non-retryable")),
    "disabled_makes_no_request": ("ok", "disabled", "stable", lambda r, q: _expect(
        not ok(r, "check") and q == [] and untouched(r), "with updates off the client must send nothing")),
    "private_lists_kits_and_installs": ("private_ok", "private_full", "stable", lambda r, q: _expect(
        ok(r, "check") and ok(r, "fetch") and ok(r, "activate") and kit_installed(r)
        and r["kits"] == [fake.KIT_TAG, "kit-0.3.3-kit.1"] and only_token_where_allowed(q)
        and q[0]["path"].startswith(f"/repos/{fake.PRIVATE_SLUG}/releases") and r["channel"] == "private"
        and r["leaks"] == [] and r["settings_has_token"] and r["on_kit"] and r["leave_after"] != ""
        and any("Private test kit" in m for m in r["messages"]) and r["staging"] == [],
        "only kit-* tags are listed newest first, the kit installs, the token reaches only the API origin and is stored only in settings")),
    "private_panel_asks_before_leaving_a_kit": ("private_ok", "private_panel_leave", "stable", lambda r, q: _expect(
        r["private_enabled"] and r["selected_before"] == 2 and r["asked"] and r["channel_while_asking"] == "private"
        and r["channel_after_no"] == "private" and r["selected_after_no"] == 2 and r["channel_after_yes"] == "stable"
        and r["channel_without_kit"] == "private" and untouched(r),
        "leaving Private while a kit is in use must ask; no keeps Private, yes leaves it; with no kit in use it does not ask")),
    "private_panel_shows_install_after_a_kit_download": ("private_ok", "private_panel_kit", "stable", lambda r, q: _expect(
        r["offered"] and r["fetch_before"] and not r["install_before"]
        and not r["fetch_after"] and r["install_after"] and r["restarts"] == [fake.KIT_TAG]
        and kit_installed(r) and only_token_where_allowed(q) and r["leaks"] == [],
        "after a kit is downloaded the panel hides Download and shows Install, and Install selects the kit folder")),
    "private_panel_older_kit_asks_on_download": ("private_older", "private_panel_older", "stable", lambda r, q: _expect(
        r["offered"] and r["fetch_before"] and r["asked"] and "older" in r["ask_text"]
        and "cancel" in r["status_after_no"].lower() and r["fetch_after_no"] and not r["install_after_no"]
        and r["versions_after_no"] == [] and r["staging_after_no"] == []
        and r["install_after"] and not r["fetch_after"] and r["restarts"] == ["kit-0.3.0-kit.1"]
        and installed(r, "kit-0.3.0-kit.1")
        and len([x for x in q if x["path"].endswith("/cdn/archive")]) == 1 and r["leaks"] == [],
        "Download of an older kit asks first; a no downloads nothing and says so, a yes downloads once and Install appears")),
    "private_older_kit_asks_first": ("private_older", "private_older", "stable", lambda r, q: _expect(
        ok(r, "check") and r["gate"].get("confirm") and not r["gate"]["ok"] and r["leave_before"] == ""
        and ok(r, "fetch") and ok(r, "activate") and installed(r, "kit-0.3.0-kit.1") and r["leaks"] == [],
        "a kit older than the installed version must ask before it downloads, then install")),
    "private_bad_token_refused": ("private_bad_token", "private_full", "stable", lambda r, q: _expect(
        not ok(r, "check") and "did not accept" in r["check"]["error"] and untouched(r) and len(q) == 1
        and r["leaks"] == [] and "fetch" not in r,
        "a token the server rejects must show a plain message, install nothing and not leak")),
    "private_wrong_channel_manifest_refused": ("private_wrong_channel", "private_full", "stable", lambda r, q: _expect(
        not ok(r, "check") and untouched(r) and "fetch" not in r,
        "a kit whose manifest says another channel must be refused before any download")),
    "private_corrupt_archive_refused": ("private_corrupt_archive", "private_full", "stable", lambda r, q: _expect(
        ok(r, "check") and not ok(r, "fetch") and untouched(r) and "activate" not in r and r["leaks"] == [],
        "a kit archive that does not match the manifest hash must install nothing")),
    "private_flipped_file_refused": ("private_flipped_file", "private_full", "stable", lambda r, q: _expect(
        ok(r, "check") and not ok(r, "fetch") and untouched(r) and "activate" not in r,
        "a kit file that differs from its per-file hash must install nothing")),
    "private_empty_listing": ("private_empty", "private_full", "stable", lambda r, q: _expect(
        ok(r, "check") and not r["check"].get("update") and r["kits"] == [] and untouched(r),
        "a repository without kit-* releases offers nothing, even with a newer public-looking tag")),
    "private_unselectable_without_token": ("private_ok", "private_no_token", "stable", lambda r, q: _expect(
        r["channel"] == "stable" and all(x["authorization"] is None for x in q) and untouched(r)
        and not any(PRIVATE_PATH in x["path"] for x in q),
        "without a saved repository and token the channel stays Stable and nothing private is requested")),
    "second_check_uses_etag": ("ok", "twice", "stable", lambda r, q: _expect(
        ok(r, "check") and ok(r, "fetch") and ok(r, "activate") and r["etag_first"] == '"L1"'
        and ok(r, "check2") and not r["check2"].get("update") and installed(r)
        and [(x["if_none_match"], x["status"]) for x in q if "/releases?" in x["path"]]
        == [(None, 200), (r["etag_first"], 304)]
        and len(q) == 4,
        "a second check is conditional (If-None-Match) and offers nothing already installed")),
}


def run_all(godot: str, project, run_godot, results) -> None:
    for name, (mode, flow, channel, check) in SCENARIOS.items():
        server, _thread = fake.start(mode)
        try:
            url = f"http://127.0.0.1:{server.server_address[1]}"
            code, output = run_godot(godot, project, ["res://tests/update_integration.tscn", "--",
                                                       f"--server={url}", f"--flow={flow}", f"--channel={channel}"])
            match = re.search(r"^INTEGRATION-RESULT (.*)$", output, re.MULTILINE)
            if code != 0 or not match:
                results.add(f"update_integration::{name}", False, f"exit {code}, no result line: {output[-300:]}")
                continue
            failure = check(json.loads(match.group(1)), list(server.requests))
            if fake.DUMMY_TOKEN in output or fake.DUMMY_TOKEN in match.group(1):
                failure = "the dummy token appeared in the output or the result: " + failure
            if failure:
                failure += ' | ' + ' / '.join(l for l in output.splitlines() if 'UPDATE-DEBUG' in l) + f" | result {match.group(1)[:700]} | requests {[(r['path'][-30:], r['range'], r['if_none_match']) for r in server.requests]}"
            results.add(f"update_integration::{name}", failure == "", failure)
        finally:
            server.shutdown()
            server.server_close()


def _wait_for(path, seconds: float = 15.0) -> bool:
    import time
    deadline = time.time() + seconds
    while time.time() < deadline:
        if path.exists():
            return True
        time.sleep(0.2)
    return path.exists()


def run_helper_tests(godot: str, project, run_godot, results) -> None:
    """The restart helper (project/src/updater/apply_update_helper.gd) with a stand-in program for the launcher."""
    import sys
    import tempfile
    from pathlib import Path
    for name in ("starts_the_new_launcher", "restores_the_pointer_when_the_new_one_cannot_start"):
        work = Path(tempfile.mkdtemp(prefix="eawr-helper-"))
        try:
            root = work / "updates"
            (root / "versions" / "0.3.1").mkdir(parents=True)
            (root / "versions" / "0.3.2").mkdir(parents=True)
            for version in ("0.3.1", "0.3.2"):
                (root / "versions" / version / ".verified").write_text("{}", encoding="utf-8")
            (root / "current.json").write_text('{"version": "0.3.2"}', encoding="utf-8")
            (root / "previous.json").write_text('{"version": "0.3.1"}', encoding="utf-8")
            new_marker, old_marker = work / "new.txt", work / "old.txt"
            writer = lambda marker: ["-c", f"open({str(marker)!r}, 'w').write('x')"]  # noqa: E731
            broken = name.startswith("restores")
            command = ["--script", "res://src/updater/apply_update_helper.gd", "--", "--root", str(root),
                       "--wait-pid", "0", "--exe", str(work / "missing.exe") if broken else sys.executable]
            for argument in ([] if broken else writer(new_marker)):
                command += ["--arg", argument]
            command += ["--old-exe", sys.executable]
            for argument in writer(old_marker):
                command += ["--old-arg", argument]
            code, output = run_godot(godot, project, command)
            if broken:
                restored = '"0.3.1"' in (root / "current.json").read_text(encoding="utf-8")
                passed = code == 0 and restored and _wait_for(old_marker) and not new_marker.exists()
            else:
                passed = code == 0 and _wait_for(new_marker) and not old_marker.exists()
            results.add(f"update_helper::{name}", passed, f"exit {code}: {output[-300:]}")
        finally:
            import shutil
            shutil.rmtree(work, ignore_errors=True)
