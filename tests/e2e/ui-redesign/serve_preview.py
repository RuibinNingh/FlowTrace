"""Loopback-only static host for the synthetic Flutter UI acceptance build."""

import argparse
import re
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18207)
    parser.add_argument("--build", default="ui-redesign-preview")
    args = parser.parse_args()
    if not re.fullmatch(r"(ui-redesign|ux-overhaul)-preview[a-z0-9-]*", args.build):
        parser.error("build must be a ui-redesign-preview* or ux-overhaul-preview* directory")
    root = Path(__file__).resolve().parents[3]
    directory = root / "work/flowtrace-dev" / args.build
    ThreadingHTTPServer(("127.0.0.1", args.port), partial(Handler, directory=directory)).serve_forever()
