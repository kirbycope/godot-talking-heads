"""Start a loopback-only server for the exported demo. Requires Python 3.10+."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import webbrowser


class DemoHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm",
                      ".js": "text/javascript"}


def serve():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent / "build"
    for file in ("index.html", "index.wasm", "index.pck", "capture/worker.js",
                 "capture/mediapipe/holistic.bin", "capture/mediapipe/vision_wasm_module_internal.wasm"):
        if not (root / file).is_file():
            parser.error(f"Missing {file}. Export the Web preset to {root} first.")
    with ThreadingHTTPServer(("127.0.0.1", args.port), partial(DemoHandler, directory=str(root))) as server:
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Talking Heads is running at {url}  Press Ctrl+C to stop.", flush=True)
        if not args.no_browser:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    serve()
