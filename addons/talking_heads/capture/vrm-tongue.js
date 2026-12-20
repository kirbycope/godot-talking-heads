// Holistic supplies lip landmarks but no tongue shape. Look for a continuous
// pink patch across the lower lip, relative to the skin either side of it.
// All pixels stay in the worker, including this small, roll-corrected crop.
const size = 40;
let ctx;

export function tongueVisible(frame, points) {
  const { width, height } = frame;
  const a = points[61], b = points[291], top = points[13];
  const dx = (b.x - a.x) * width, dy = (b.y - a.y) * height;
  const span = Math.hypot(dx, dy);
  if (span < 26) return false;
  const scale = size / (span * span);
  const row = p => Math.round(scale * (dx * (p.y - top.y) * height - dy * (p.x - top.x) * width));
  const inside = row(points[14]), outside = row(points[17]);
  if (inside < 4 || outside < inside || outside > size - 7) return false;
  ctx ??= new OffscreenCanvas(size, size).getContext("2d", { willReadFrequently: true });
  if (!ctx) return false;
  ctx.resetTransform();
  ctx.clearRect(0, 0, size, size);
  ctx.translate(size / 2, 0);
  ctx.transform(dx * scale, -dy * scale, dy * scale, dx * scale, 0, 0);
  ctx.drawImage(frame, -top.x * width, -top.y * height);
  const pixels = ctx.getImageData(0, 0, size, size).data;
  const pink = (x, y) => {
    const i = (y * size + x) * 4;
    const r = pixels[i], g = pixels[i+1], b = pixels[i+2];
    return (r + b - 2*g) / (r + g + b + 1);
  };
  let skin = 0;
  for (let y = outside; y < outside + 6; y++) {
    for (let x = 2; x < 7; x++) skin += pink(x, y) + pink(size - 1 - x, y);
  }
  const threshold = Math.max(.075, skin / 60 + .055);
  let misses = 0;
  for (let y = inside - 3; y <= outside + 4; y++) {
    let count = 0;
    for (let x = 14; x < 26; x++) {
      const i = (y * size + x) * 4;
      if (pixels[i] > 55 && pixels[i] > pixels[i + 1] * 1.14 && pink(x, y) > threshold) count++;
    }
    if (count < 6 && ++misses > 1) return false;
  }
  return true;
}
