"""Local capture bridge. Only JSON observations go down the pipe to Godot."""
import argparse
import json
from pathlib import Path
import sys
import time

ROOT = Path(__file__).resolve().parent


def emit(value):
    print(json.dumps(value, separators=(",", ":"), allow_nan=False), flush=True)


def native():
    """Optional native camera-only backend using an installed MediaPipe Tasks wheel."""
    import cv2
    import mediapipe as mp
    from mediapipe.tasks.python import vision, BaseOptions
    options = vision.HolisticLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(ROOT / "mediapipe/holistic.bin")),
        running_mode=vision.RunningMode.VIDEO, output_face_blendshapes=True)
    cap = cv2.VideoCapture(0)
    try:
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        with vision.HolisticLandmarker.create_from_options(options) as tracker:
            last = -1
            while True:
                ok, pixels = cap.read()
                if not ok:
                    raise RuntimeError("camera disconnected")
                image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(pixels, cv2.COLOR_BGR2RGB))
                last = max(last + 1, time.monotonic_ns() // 1000000)
                result = tracker.detect_for_video(image, last)
                def xyz(p):
                    return [round(v, 5) for v in (p.x, p.y, p.z)]
                data = dict(camera="on", microphone="off", face=None, body={},
                            aspect=image.width / image.height)
                if result.face_landmarks:
                    data["face"] = {c.category_name:c.score for c in result.face_blendshapes or []}
                    data["head"] = [xyz(result.face_landmarks[i]) for i in (33,263,10,152)]
                if result.pose_world_landmarks:
                    data["body"] = {i:xyz(result.pose_world_landmarks[i])
                                    for i in (11,12,13,14,15,16,23,24,25,26,27,28)
                                    if (result.pose_landmarks[i].visibility or 0) > .5}
                emit(data)
    finally:
        cap.release()


def browser(camera, mic, fixture=None):
    """Run the offline web tracker in Chromium. No HTTP listener or video stream to Godot."""
    from playwright.sync_api import sync_playwright
    origin = "http://127.0.0.1/"
    types = {".js":"text/javascript", ".wasm":"application/wasm", ".bin":"application/octet-stream"}
    files = {origin+p.relative_to(ROOT).as_posix():p for p in ROOT.rglob("*") if p.suffix in types}
    def route(request):
        url = request.request.url
        if url == origin:
            return request.fulfill(body="<html></html>", content_type="text/html")
        if url in files:
            return request.fulfill(path=files[url], content_type=types[files[url].suffix])
        if fixture and url == origin+"test.jpg":
            return request.fulfill(path=fixture, content_type="image/jpeg")
        return request.abort()
    with sync_playwright() as pw:
        instance = pw.chromium.launch(args=["--disable-background-networking"])
        context = instance.new_context(service_workers="block")
        if not fixture:
            context.grant_permissions((["camera"] if camera else []) + (["microphone"] if mic else []), origin=origin)
        context.route("**/*", route)
        page = context.new_page()
        page.goto(origin)
        if fixture:
            page.evaluate("""() => { navigator.mediaDevices.getUserMedia = async()=>{
              const c=document.createElement('canvas'), g=c.getContext('2d'), img=new Image();
              img.src='test.jpg'; await img.decode(); c.width=640; c.height=480;
              const k=Math.min(c.width/img.width,c.height/img.height);
              const draw=()=>g.drawImage(img,(640-img.width*k)/2,0,img.width*k,img.height*k);
              draw(); setInterval(draw,80); return c.captureStream(12);
            }}""")
        page.evaluate("async opts=>{window.tracker=(await import('./camera.js')).capture(...opts)}", [camera,mic])
        try:
            previous = None
            while True:
                data = page.evaluate("tracker.read()")
                status = data["camera"], data["microphone"]
                if "face" in data or mic or status != previous:
                    emit(data)
                    previous = status
                if fixture and data.get("face"):
                    return
                if data.get("camera") in ("denied","error") or data.get("microphone") in ("denied","error"):
                    raise RuntimeError("Device or tracker unavailable")
                time.sleep(.025)
        finally:
            page.evaluate("tracker.stop()")
            instance.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--camera",action="store_true")
    parser.add_argument("--mic",action="store_true")
    parser.add_argument("--opencv",action="store_true")
    parser.add_argument("--fixture",type=Path)
    args = parser.parse_args()
    if not (args.camera or args.mic or args.fixture):
        parser.error("select a device")
    if args.opencv and (args.mic or args.fixture):
        parser.error("OpenCV mode is for camera capture only")
    try:
        if args.opencv:
            native()
        else:
            browser(bool(args.camera or args.fixture), args.mic, args.fixture)
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
