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
        const {TongueTrack, tonguePose} = await import('./capture/vrm-tongue.js');
        const frame = new OffscreenCanvas(80,80), ctx = frame.getContext('2d');
        const at = (x,y) => ({x:x/80,y:y/80});
        const points = {61:at(20,20),291:at(60,20),13:at(40,20),14:at(40,43),17:at(40,51)};
        ctx.fillStyle = '#a56f52'; ctx.fillRect(0,0,80,80);
        ctx.fillStyle = '#9f5b66'; ctx.fillRect(32,38,16,13);
        ctx.fillStyle = '#984945'; ctx.fillRect(32,51,16,16);
        if (tonguePose(frame,points,{jawOpen:1})) throw Error('Warm chin mistaken for tongue');
        ctx.fillStyle = '#9f5b66'; ctx.fillRect(32,51,16,12);
        if (!tonguePose(frame,points,{jawOpen:1})) throw Error('Missed visible extension');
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
