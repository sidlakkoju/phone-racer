"""Serves a web export locally: python3 serve.py <directory> [port].

Sends no-cache headers so a rebuilt export is picked up on reload. Listens on
all interfaces so a phone on the same network can open it too.
"""
import functools
import http.server
import sys


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm", ".pck": "application/octet-stream", ".webmanifest": "application/manifest+json"}

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main():
    directory = sys.argv[1]
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8060
    server = http.server.ThreadingHTTPServer(("", port), functools.partial(Handler, directory=directory))
    print(f"Serving {directory} on http://localhost:{port}")
    server.serve_forever()


if __name__ == "__main__":
    main()
