// One frame in flight. The page hands Godot only the newest observation.
export function capture(camera, microphone) {
  let stream, audio, analyser, wave, worker, video, next, timer, stopped = false;
  let last = -1, pending = null;
  const state = { camera: camera ? "starting" : "off", microphone: microphone ? "starting" : "off" };
  function closeCamera() {
    clearTimeout(timer);
    cancelAnimationFrame(next);
    worker?.terminate();
    stream?.getVideoTracks().forEach(t => t.stop());
    if (video) video.srcObject = null;
    pending = null;
  }
  function fail() {
    if (!stopped) state.camera = "error";
    closeCamera();
  }
  async function send(time) {
    if (stopped || !video.srcObject) return;
    if (video.readyState < 2 || last === video.currentTime) {
      next = requestAnimationFrame(send);
      return;
    }
    last = video.currentTime;
    try {
      const frame = await createImageBitmap(video);
      if (stopped || !video.srcObject) return frame.close();
      worker.postMessage({frame,time,hasTongue:true}, [frame]);
    } catch { fail(); }
  }
  async function start() {
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        video: camera && {width:{ideal:640},height:{ideal:480}}, audio:microphone
      });
      if (stopped) return stream.getTracks().forEach(t=>t.stop());
      if (microphone) {
        audio = new AudioContext();
        analyser = audio.createAnalyser();
        analyser.fftSize = 1024;
        wave = new Float32Array(analyser.fftSize);
        audio.createMediaStreamSource(stream).connect(analyser);
        state.microphone = "on";
      }
      if (!camera) return;
      video = document.createElement("video");
      video.muted = video.playsInline = true;
      video.srcObject = stream;
      stream.getVideoTracks()[0].onended = fail;
      await video.play();
      if (stopped) return;
      worker = new Worker(new URL("./worker.js", import.meta.url), {type:"module"});
      timer = setTimeout(fail,45000);
      worker.onerror = fail;
      worker.onmessage = ({data})=>{
        if (stopped) return;
        if (data.error) return fail();
        clearTimeout(timer);
        timer = setTimeout(fail,15000);
        state.camera = "on";
        if (!data.ready) {
          const xyz = p => [p.x, p.y, p.z].map(v => Math.round(v*10000)/10000);
          pending = {face:data.head ? data.expressions : null, head:data.head?.map(xyz),
            aspect:data.aspect, body:{}};
          if (data.pose) for (const i of [11,12,13,14,15,16,23,24,25,26,27,28]) {
            if (data.visibility[i] > .5) pending.body[i] = xyz(data.pose[i]);
          }
        }
        next = requestAnimationFrame(send);
      };
    } catch (err) {
      if (stopped) return;
      const reason = err.name === "NotAllowedError" ? "denied" : "error";
      if (camera) state.camera = reason;
      if (microphone) state.microphone = reason;
      closeCamera();
      stream?.getTracks().forEach(t => t.stop());
      audio?.close();
    }
  }
  start();
  return {
    read() {
      if (analyser && state.microphone === "on") {
        analyser.getFloatTimeDomainData(wave);
        let sum = 0;
        for (const v of wave) sum += v*v;
        state.level = Math.sqrt(sum/wave.length);
      }
      const result = {...state,...pending};
      pending = null;
      return result;
    },
    stop() {
      stopped = true;
      closeCamera();
      audio?.close();
      stream?.getTracks().forEach(t=>t.stop());
    }
  };
}
