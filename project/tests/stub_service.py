"""Test-only stand-in for eawr_mods_service: speaks the envelope over stdin/stdout, logs to stderr.

    python stub_service.py [serve|exit-early]

serve       answers hello and shutdown, "die" exits 1 without an answer, unknown methods with EAWR-MODS-SVC-0004; before the hello answer it
            writes 256 KiB to stderr, more than a pipe buffer holds, so a client that does not drain stderr
            hangs; exits 0 after shutdown or at end of stdin
exit-early  writes one stderr line and exits 1 without reading anything
Lives under project/tests/, which the release zip leaves out.
"""
import json
import sys


def write(message: dict) -> None:
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if mode == "exit-early":
        sys.stderr.write("stub: exiting before hello\n")
        sys.stderr.flush()
        return 1
    for raw in sys.stdin.buffer:
        line = raw.decode("utf-8").strip()
        if not line:
            continue
        request = json.loads(line)
        method = request.get("method")
        if method == "hello":
            for index in range(4096):
                sys.stderr.write(f"stub: log line {index:05d} " + "x" * 48 + "\n")
            sys.stderr.flush()
            write({"id": request["id"], "result": {
                "protocol": {"major": 1, "minor": 1}, "service_version": "0.0.0",
                "engine_build": "0.0.0+stub", "game_release": "0.0.0", "capabilities": ["hello", "shutdown"]}})
        elif method == "die":
            return 1
        elif method == "shutdown":
            write({"id": request["id"], "result": {}})
            return 0
        else:
            write({"id": request["id"], "error": {"code": "EAWR-MODS-SVC-0004", "message": "unknown method"}})
    return 0


if __name__ == "__main__":
    sys.exit(main())
