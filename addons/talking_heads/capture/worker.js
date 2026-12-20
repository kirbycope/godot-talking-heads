// Camera frames enter as transferable bitmaps. Only tracking data returns to the renderer.
import { lipGap, tonguePose, TongueTrack } from "./vrm-tongue.js";

// MediaPipe normally posts usage metrics. Limit the worker to reading its own local assets.
const localFetch = self.fetch.bind(self);
self.fetch = (input, options) => {
  const url = new URL(input instanceof Request ? input.url : input, location.href);
  const method = options?.method || input.method || "GET";
  if (url.origin !== location.origin || !url.pathname.startsWith(new URL("./mediapipe/",location.href).pathname) || method !== "GET") {
    return Promise.reject(new Error("Only local tracking files are allowed"));
  }
  return localFetch(input, { ...options, redirect: "error", mode: "same-origin" });
};

async function start() {
  const { FilesetResolver, HolisticLandmarker } = await import("./mediapipe/vision_bundle.js");
  const files = await FilesetResolver.forVisionTasks(new URL("./mediapipe",location.href).href, true);
  const tracker = await HolisticLandmarker.createFromOptions(files, {
    runningMode: "VIDEO", outputFaceBlendshapes: true,
    baseOptions: { modelAssetPath: new URL("./mediapipe/holistic.bin",location.href).href, delegate: "CPU" }
  });
  const tongue = new TongueTrack();
  let canReadPixels = true;
  self.onmessage = ({ data: { frame, time, hasTongue } }) => {
    try {
      const result = tracker.detectForVideo(frame, time);
      const points = result.faceLandmarks[0];
      const shapes = result.faceBlendshapes[0]?.categories || [];
      const expressions = Object.fromEntries(shapes.map(s => [s.categoryName, s.score]));
      if (points) expressions.lipGap = lipGap(frame, points);
      if (hasTongue && canReadPixels) {
        try {
          const pose = tongue.update(points && tonguePose(frame, points, expressions), time);
          expressions.tongueOut = pose.out;
          expressions.tongueYaw = pose.yaw;
          expressions.tongueCurl = pose.curl;
          expressions.tongueRoll = pose.roll;
        } catch {
          // Pixel readback is optional. Keep tracking available.
          canReadPixels = false;
        }
      }
      self.postMessage({
        pose: result.poseWorldLandmarks[0], visibility: result.poseLandmarks[0]?.map(p => p.visibility),
        hands: [result.leftHandWorldLandmarks[0], result.rightHandWorldLandmarks[0]],
        head: points && [33, 263, 10, 152].map(i => points[i]), aspect: frame.width / frame.height,
        expressions
      });
    } catch {
      self.postMessage({ error: "Tracking stopped. Restart the camera and try again." });
    } finally {
      frame.close();
    }
  };
  self.postMessage({ ready: true });
}
start().catch(error => {
  console.warn("Motion capture", error);
  self.postMessage({ error: "Could not load the local tracker. Reload in a browser with WebAssembly support." });
});
