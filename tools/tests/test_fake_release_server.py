import hashlib
import urllib.error
import json
import sys
import unittest
import urllib.request
import zipfile
import io
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import fake_release_server as fake  # noqa: E402


class FakeReleaseServerTests(unittest.TestCase):
    def _get(self, server, path, headers=None):
        request = urllib.request.Request(f"http://127.0.0.1:{server.server_address[1]}{path}", headers=headers or {})
        return urllib.request.urlopen(request, timeout=10)

    def test_manifest_describes_the_served_zip(self):
        server, _ = fake.start("ok")
        try:
            manifest = json.load(self._get(server, f"/dl/{fake.TAG}/update-manifest.json"))
            body = self._get(server, f"/dl/{fake.TAG}/{fake.ARCHIVE}").read()
            self.assertEqual(manifest["archive"]["sha256"], hashlib.sha256(body).hexdigest())
            self.assertEqual(manifest["archive"]["size"], len(body))
            with zipfile.ZipFile(io.BytesIO(body)) as archive:
                for entry in manifest["files"]:
                    data = archive.read(f"{fake.TOP}/{entry['path']}")
                    self.assertEqual(entry["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(manifest["signature"], "")
        finally:
            server.shutdown()
            server.server_close()

    def test_range_and_etag(self):
        server, _ = fake.start("ok")
        try:
            partial = self._get(server, f"/dl/{fake.TAG}/{fake.ARCHIVE}", {"Range": "bytes=10-"})
            self.assertEqual(partial.status, 206)
            self.assertTrue(partial.headers["Content-Range"].startswith("bytes 10-"))
            listing = self._get(server, "/repos/EaW-Revised/EaW-Revised/releases?per_page=30")
            self.assertEqual(listing.headers["ETag"], '"L1"')
            with self.assertRaises(urllib.error.HTTPError) as caught:
                self._get(server, "/repos/EaW-Revised/EaW-Revised/releases", {"If-None-Match": '"L1"'})
            self.assertEqual(caught.exception.code, 304)
        finally:
            server.shutdown()
            server.server_close()

    def test_modes_that_must_break_things(self):
        for mode in ("corrupt_archive", "flipped_file"):
            server, _ = fake.start(mode)
            try:
                manifest = json.load(self._get(server, f"/dl/{fake.TAG}/update-manifest.json"))
                body = self._get(server, f"/dl/{fake.TAG}/{fake.ARCHIVE}").read()
                matches = manifest["archive"]["sha256"] == hashlib.sha256(body).hexdigest()
                self.assertEqual(matches, mode == "flipped_file", mode)
            finally:
                server.shutdown()
                server.server_close()

    def test_private_mode_needs_the_token_and_redirects_assets_to_another_origin(self):
        server, _ = fake.start("private_ok")
        try:
            base = f"/repos/{fake.PRIVATE_SLUG}/releases"
            with self.assertRaises(urllib.error.HTTPError) as caught:
                self._get(server, base + "?per_page=30")
            self.assertEqual(caught.exception.code, 401)
            bearer = {"Authorization": "Bearer " + fake.DUMMY_TOKEN}
            listing = json.load(self._get(server, base + "?per_page=30", bearer))
            self.assertIn(fake.KIT_TAG, [entry["tag_name"] for entry in listing])
            asset = next(a for e in listing if e["tag_name"] == fake.KIT_TAG for a in e["assets"] if a["name"] == fake.KIT_ARCHIVE)
            self.assertTrue(asset["url"].startswith(f"http://127.0.0.1:{server.server_address[1]}"))

            class NoFollow(urllib.request.HTTPRedirectHandler):
                def redirect_request(self, *args, **kwargs):  # keep the 302 visible
                    return None

            opener = urllib.request.build_opener(NoFollow)
            request = urllib.request.Request(asset["url"], headers={**bearer, "Accept": "application/octet-stream"})
            with self.assertRaises(urllib.error.HTTPError) as redirected:
                opener.open(request, timeout=10)
            self.assertEqual(redirected.exception.code, 302)
            location = redirected.exception.headers["Location"]
            self.assertNotEqual(location.split("/cdn")[0], f"http://127.0.0.1:{server.server_address[1]}")
            body = urllib.request.urlopen(location, timeout=10).read()
            self.assertEqual(len(body), len(server.release.zip_bytes))
            self.assertEqual([r["authorization"] for r in server.requests if r["origin"] == "cdn"], [None])
        finally:
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    unittest.main()
