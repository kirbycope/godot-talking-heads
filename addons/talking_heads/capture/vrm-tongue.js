// The mouth corners define the local frame. Units are 1/40 of its width,
// so turning the head or changing camera distance does not steer the tip.
const size = 40, rows = 60, width = 64, mid = width/2;
let ctx;
const clamp = (x,lo=-1,hi=1) => Math.min(hi,Math.max(lo,x));

export function lipGap(frame, points) {
  const distance = (a,b)=>Math.hypot((points[a].x-points[b].x)*frame.width,
    (points[a].y-points[b].y)*frame.height);
  return clamp(distance(13,14)/Math.max(1,distance(61,291)),0,1);
}

// Follow the connected band across the lip, including a tip that points
// sideways. No camera pixels or mouth crops leave the worker.
export function tonguePose(frame, points, scores = {}) {
  if (scores.mouthPucker > .5 || scores.mouthFunnel > .55) return null;
  const {width:w,height:h} = frame;
  const a = points[61], b = points[291], top = points[13];
  const dx = (b.x-a.x)*w, dy = (b.y-a.y)*h, span = Math.hypot(dx,dy);
  if (span < 18) return null;
  const scale = size/(span*span);
  const row = p => Math.round(scale*(dx*(p.y-top.y)*h-dy*(p.x-top.x)*w));
  const inside = row(points[14]), outside = row(points[17]);
  if (inside < 4 || outside < inside || outside > rows-7) return null;
  ctx ??= new OffscreenCanvas(width,rows).getContext("2d",{willReadFrequently:true});
  if (!ctx) return null;
  const bottom = Math.min(rows,outside+19);
  ctx.resetTransform();
  ctx.clearRect(0,0,width,bottom);
  ctx.translate(mid,0);
  ctx.transform(dx*scale,-dy*scale,dy*scale,dx*scale,0,0);
  ctx.drawImage(frame,-top.x*w,-top.y*h);
  const pixels = ctx.getImageData(0,0,width,bottom).data;
  const pink = i => {
    const r=pixels[i], g=pixels[i+1], b=pixels[i+2];
    return (r+b-2*g)/(r+g+b+1);
  };
  let skin=0;
  for (let y=outside;y<outside+6;y++)
    for (let x=14;x<19;x++) skin+=pink(4*(y*width+mid+x))+pink(4*(y*width+mid-1-x));
  const threshold=Math.max(.075,skin/60+.025);
  let center=mid, root=mid, misses=0, last=outside, area=0;
  let tip=mid, tilt=0, breadth=0;
  for (let y=inside-3;y<bottom;y++) {
    // Prefer the nearest continuous run over isolated lip, beard or skin pixels.
    const radius=y<=inside?15:12;
    let best=-Infinity, left=0, right=0, run=0;
    const begin=Math.max(1,Math.round(center)-radius), end=Math.min(width-1,begin+2*radius);
    for (let x=begin;x<=end;x++) {
      const i=4*(y*width+x);
      const r=pixels[i], g=pixels[i+1], b=pixels[i+2];
      // A warm chin or a dark beard can score redder than the tongue.
      // Require a pink band through the lip and beyond it. Normalize the
      // blue-green difference by redness so shadows alone cannot extend it.
      if (x<end && r>48 && r>g*1.14 && b-g>Math.max(1,.04*(r-g)) &&
          pink(i)>threshold) {
        run++;
      } else {
        const score=run-Math.abs(x-run/2-center)*.72;
        if (run>=4 && score>best && Math.abs(x-run/2-center)<=(y<=inside?11:6)) {
          best=score; left=x-run; right=x;
        }
        run=0;
      }
    }
    if (!right) {
      if (++misses>1) break;
      continue;
    }
    misses=0;
    center=(left+right)/2;
    if (y<=inside) root=center;
    if (y<=outside) continue;
    last=y;
    area+=right-left;
    breadth=Math.max(breadth,right-left);
    // The slope of the distal centre line gives a small visual twist.
    if (area>right-left) tilt=.62*tilt+.38*(center-tip);
    tip=area===right-left?center:tip*.42+center*.58;
  }
  if (area<16 || last-outside<3 || breadth<5) return null;
  const reach=last-outside;
  const offset=tip-mid;
  const length=Math.hypot(reach,offset*.55);
  return {
    // Extension comes solely from the visible portion past the lip.
    out:clamp(.19+length*.057,0,1),
    yaw:clamp((offset-.24*(root-mid))/13),
    curl:clamp((9-reach)/10,-.65,.65),
    roll:clamp((tilt-.12*(tip-root))*.45,-.75,.75)
  };
}

// Hold through short gaps in color evidence. Smooth actual motion in seconds
// rather than counting successful frames, which varies widely across phones.
export class TongueTrack {
  constructor() {
    this.pose={out:0,yaw:0,curl:0,roll:0};
    this.seen=-Infinity;
  }

  update(next, time) {
    const dt=clamp((time-(this.last??time-50))/1000,.001,.12);
    this.last=time;
    if (next) this.seen=time;
    else if (time-this.seen<180) return this.pose;
    for (const key in this.pose) {
      const rate=key==="out"?(next?16:10):12;
      const v=this.pose[key]+((next?.[key]||0)-this.pose[key])*(1-Math.exp(-rate*dt));
      this.pose[key]=Math.abs(v)<.005?0:v;
    }
    return this.pose;
  }
}
