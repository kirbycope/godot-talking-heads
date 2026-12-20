"""Check the exported Godot demo in Chromium without opening a real camera."""
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright
from serve_web import DemoHandler


def check(browser, url):
    page = browser.new_page(viewport={"width": 1280, "height": 800})
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("response", lambda r: errors.append(r.url) if r.status >= 400 else None)
    page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(url) else route.abort())
    page.add_init_script("""
        navigator.mediaDevices.getUserMedia = async () => {
          const c = document.createElement("canvas");
          c.width = 320; c.height = 240;
          const g = c.getContext("2d");
          setInterval(() => g.fillRect(0,0,c.width,c.height), 100);
          return window.fakeStream = c.captureStream(10);
        };
        let capture;
        Object.defineProperty(window, 'thCapture', {
          get: () => capture,
          set: value => {
            capture = value;
            if (!value) return;
            const read = value.read;
            value.read = () => {
              const observation = read();
              if (observation.camera === "on" && observation.face === null) window.processed = true;
              return observation;
            };
          }
        });
    """)
    page.goto(url)
    page.locator("#status").wait_for(state="detached")
    page.wait_for_timeout(1000)
    page.mouse.click(317, 478)
    page.wait_for_function("window.processed", timeout=45000)
    page.mouse.click(317, 478)
    page.wait_for_function("!window.thCapture && fakeStream.getVideoTracks()[0].readyState === 'ended'")
    page.evaluate("""async () => {
        const {TongueTrack} = await import('./capture/vrm-tongue.js');
        const track = new TongueTrack();
        const out = track.update({out:1, yaw:-.5, curl:.3, roll:.1}, 100).out;
        if (!(out > 0 && out < 1 && track.update(null, 180).out === out &&
              track.update(null, 450).out < out)) throw Error('Tongue smoothing or release failed');
    }""")
    if errors:
        raise RuntimeError(errors)
    print("Passed: Godot webcam toggle, local worker, empty frame, camera release and tongue smoothing.")


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent / "build"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(DemoHandler, directory=str(root))) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        with sync_playwright() as playwright:
            browser = playwright.chromium.launch(args=["--enable-unsafe-swiftshader"])
            check(browser, f"http://127.0.0.1:{server.server_port}/")
            browser.close()
        server.shutdown()
