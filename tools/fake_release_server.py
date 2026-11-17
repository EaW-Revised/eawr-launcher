#!/usr/bin/env python3
"""A local fake of the GitHub release feed for the updater tests (Python 3 standard library only).

    python tools/fake_release_server.py --mode truncate_once      # prints "PORT <n>" and serves until killed

It serves, on 127.0.0.1 only, a GitHub-shaped release listing, an update-manifest.json and a synthetic player zip
that the server builds itself. No real network is ever used. `mode` makes it misbehave in one named way:

  ok               everything correct
  truncate_once    the first full archive request ends half way (the client must resume with a Range request)
  ignore_range     the first archive request ends half way and the Range request is answered 200 with the whole file
  corrupt_archive  archive bytes differ from the manifest's archive hash
  flipped_file     archive hash is right but one file inside differs from its per-file hash
  extra_file       the zip holds a file the manifest does not list
  zip_slip         the zip holds an entry that escapes the folder
  archive_404      the archive is missing
  listing_403      the listing answers 403 with Retry-After
  redirect_foreign the archive redirects to a host that is not allowed
  redirect_ok      the archive redirects once to another path on the same server
  preview_only     only a preview release exists
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import threading
import time
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOP = "eaw-revised-0.3.2-windows-x64-player"
ARCHIVE = f"{TOP}.zip"
TAG = "v0.3.2"
MODES = {"ok", "truncate_once", "ignore_range", "corrupt_archive", "flipped_file", "extra_file", "zip_slip",
         "archive_404", "listing_403", "listing_429", "listing_huge_retry", "listing_huge_reset",
         "slow_listing", "redirect_foreign", "redirect_ok", "preview_only"}


def tree() -> dict[str, bytes]:
    files = {
        "EAWR.exe": b"exe bytes " * 5000,
        "launcher/project.godot": b'config/version="0.1.18"',
        "launcher/src/main.gd": b"extends Control",
        "eawr_mods_service.exe": b"service bytes " * 4000,
        "Revised/Data/XML/GameObjects.xml": b"<Objects/>",
    }
    return files


def component(path: str) -> str:
    if path.startswith("launcher/"):
        return "launcher"
    if path.startswith("Revised/"):
        return "layers"
    if path.startswith("eawr_mods_service"):
        return "service"
    return "game"


def build_zip(files: dict[str, bytes], extra: dict[str, bytes] | None = None) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_STORED) as archive:
        for name, data in {**files, **(extra or {})}.items():
            archive.writestr(zipfile.ZipInfo(f"{TOP}/{name}", (1980, 1, 1, 0, 0, 0)), data)
    return buffer.getvalue()


class Release:
    """The files, the zip served, and the manifest that describes the files the server SHOULD serve."""

    def __init__(self, mode: str) -> None:
        self.mode = mode
        files = tree()
        self.manifest_files = files
        served = dict(files)
        extra = None
        if mode == "flipped_file":
            served["launcher/src/main.gd"] = b"extends Node  # not what the manifest says"
        if mode == "extra_file":
            extra = {"unlisted.txt": b"surprise"}
        if mode == "zip_slip":
            extra = {"../escape.txt": b"x"}
        self.zip_bytes = build_zip(served, extra)
        # archive hash in the manifest: of the served bytes, except corrupt_archive, which lies
        self.archive_sha = hashlib.sha256(self.zip_bytes).hexdigest()
        self.served_zip = self.zip_bytes
        if mode == "corrupt_archive":
            damaged = bytearray(self.zip_bytes)
            damaged[len(damaged) // 2] ^= 0xFF
            self.served_zip = bytes(damaged)

    def manifest(self) -> dict:
        return {
            "schema": 1, "project": "eaw-revised", "tag": TAG, "version": TAG[1:],
            "channel": "preview" if self.mode == "preview_only" else "stable",
            "build_id": "build-abc", "min_updater": 1, "signature": "",
            "archive": {"name": ARCHIVE, "size": len(self.zip_bytes), "sha256": self.archive_sha},
            "files": [{"path": path, "size": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                       "component": component(path)} for path, data in self.manifest_files.items()],
            "notes": "Fake release notes.",
        }


class Handler(BaseHTTPRequestHandler):
    server_version = "fake-release/1"
    protocol_version = "HTTP/1.1"

    def log_message(self, *_args: object) -> None:  # silence
        pass

    @property
    def state(self) -> "FakeServer":
        return self.server  # type: ignore[return-value]

    def _send(self, code: int, body: bytes = b"", headers: dict[str, str] | None = None) -> None:
        self.send_response(code)
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        state = self.state
        state.requests.append({"path": self.path, "range": self.headers.get("Range"),
                               "if_none_match": self.headers.get("If-None-Match"),
                               "user_agent": self.headers.get("User-Agent")})
        release = state.release
        if self.path.startswith("/repos/EaW-Revised/EaW-Revised/releases"):
            return self._listing()
        if self.path == f"/dl/{TAG}/update-manifest.json":
            return self._send(200, json.dumps(release.manifest()).encode("utf-8"), {"Content-Type": "application/json"})
        if self.path == f"/dl/{TAG}/{ARCHIVE}":
            return self._archive()
        if self.path == "/dl/real/" + ARCHIVE:
            return self._serve_bytes(release.served_zip)
        self._send(404, b"not found")

    def _listing(self) -> None:
        state = self.state
        if state.release.mode in ("listing_huge_retry", "listing_huge_reset") and not state.rate_limited:
            state.rate_limited = True
            headers = ({"Retry-After": "3153600000"} if state.release.mode == "listing_huge_retry"
                       else {"X-RateLimit-Reset": "999999999999999999999999999999"})
            return self._send(429, b'{"message": "rate limited"}', headers)
        if state.release.mode == "slow_listing":
            time.sleep(6)  # The automatic check must give up while the UI continues processing frames.
            return
        if state.release.mode in ("listing_403", "listing_429"):
            status = 429 if state.release.mode == "listing_429" else 403
            return self._send(status, b'{"message": "rate limited"}', {"Retry-After": "120"})
        if self.headers.get("If-None-Match") == '"L1"':
            return self._send(304, b"", {"ETag": '"L1"'})
        base = f"http://127.0.0.1:{state.server_address[1]}/dl/{TAG}"
        release = {
            "tag_name": TAG, "draft": False, "prerelease": state.release.mode == "preview_only",
            "body": "Fake release notes.",
            "assets": [{"name": "update-manifest.json", "browser_download_url": f"{base}/update-manifest.json"},
                       {"name": ARCHIVE, "browser_download_url": f"{base}/{ARCHIVE}"}],
        }
        older = {"tag_name": "v0.3.1", "draft": False, "prerelease": False, "body": "older", "assets": []}
        self._send(200, json.dumps([older, release]).encode("utf-8"), {"ETag": '"L1"', "Content-Type": "application/json"})

    def _archive(self) -> None:
        mode = self.state.release.mode
        if mode == "archive_404":
            return self._send(404, b"gone")
        if mode == "redirect_foreign":
            return self._send(302, b"", {"Location": "https://evil.example/payload.zip"})
        if mode == "redirect_ok":
            return self._send(302, b"", {"Location": f"http://127.0.0.1:{self.state.server_address[1]}/dl/real/{ARCHIVE}"})
        self._serve_bytes(self.state.release.served_zip)

    def _serve_bytes(self, data: bytes) -> None:
        state = self.state
        mode = state.release.mode
        range_header = self.headers.get("Range")
        if range_header and mode != "ignore_range":
            start = int(range_header.split("=")[1].split("-")[0])
            if start >= len(data):
                return self._send(416, b"", {"Content-Range": f"bytes */{len(data)}"})
            chunk = data[start:]
            return self._send(206, chunk, {"Content-Range": f"bytes {start}-{len(data) - 1}/{len(data)}",
                                           "Accept-Ranges": "bytes"})
        if mode in ("truncate_once", "ignore_range") and not state.truncated:
            state.truncated = True
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data[: len(data) // 2])
            self.wfile.flush()
            self.close_connection = True
            return
        self._send(200, data, {"Accept-Ranges": "bytes"})


class FakeServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, mode: str) -> None:
        super().__init__(("127.0.0.1", 0), Handler)
        self.release = Release(mode)
        self.requests: list[dict] = []
        self.truncated = False
        self.rate_limited = False


def start(mode: str) -> tuple[FakeServer, threading.Thread]:
    if mode not in MODES:
        raise SystemExit(f"unknown mode {mode}")
    server = FakeServer(mode)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, thread


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", default="ok", choices=sorted(MODES))
    args = parser.parse_args()
    server, thread = start(args.mode)
    print(f"PORT {server.server_address[1]}", flush=True)
    thread.join()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
