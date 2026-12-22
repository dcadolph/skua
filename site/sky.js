// The app's hero sky (HeroScene.swift), drawn at page size. One still per
// scene; only the rain streaks move.
const SKY = {
  sunrise: { top: [140, 56, 56], low: [235, 140, 77], cover: 0, sun: [255, 217, 128] },
  day: { top: [33, 112, 209], low: [92, 163, 235], cover: 0.45, sun: [255, 219, 89] },
  rain: { top: [36, 51, 82], low: [66, 89, 128], deck: [[92, 105, 128], [117, 128, 148]], rain: true },
  night: { top: [3, 5, 23], low: [13, 20, 51], stars: true },
};
const rgb = (c, a = 1) => `rgba(${c.map(Math.round).join(",")},${a})`;
const dim = (c, k) => c.map((v) => v * (1 - k));
const unit = (i, seed) => { const v = Math.sin(i * 12.9898 + seed * 78.233) * 43758.5453; return v - Math.floor(v); };

// soft draws at a fraction of the size and scales it up, which blurs without
// canvas filters (Safari has none).
function soft(ctx, W, H, k, make, draw) {
  const small = make(Math.ceil(W / k), Math.ceil(H / k)), s = small.getContext("2d");
  s.scale(1 / k, 1 / k); draw(s);
  const mid = make(Math.ceil(W / 3), Math.ceil(H / 3)), m = mid.getContext("2d");
  m.imageSmoothingEnabled = true; m.imageSmoothingQuality = "high"; m.drawImage(small, 0, 0, mid.width, mid.height);
  ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = "high"; ctx.drawImage(mid, 0, 0, W, H);
}

// geo is Bonxie's box on the page: x and y of her feet, her width, top and right.
function drawSky(ctx, W, H, name, geo, make) {
  const s = SKY[name], u = geo.w;
  const fill = (y0, y1, stops) => { const g = ctx.createLinearGradient(0, y0, 0, y1); stops.forEach(([o, c]) => g.addColorStop(o, c)); return g; };
  ctx.clearRect(0, 0, W, H);
  ctx.fillStyle = fill(0, geo.y, [[0, rgb(s.top)], [1, rgb(s.low)]]); ctx.fillRect(0, 0, W, H);

  if (s.stars) for (let i = 0; i < Math.min(170, W / 8); i++) {
    ctx.fillStyle = `rgba(255,255,255,${0.25 + 0.6 * unit(i, 3)})`;
    ctx.beginPath(); ctx.arc(unit(i, 1) * W, unit(i, 2) * geo.y * 0.92, 0.6 + unit(i, 4), 0, 7); ctx.fill();
  }
  const r = Math.max(24, u * 0.13), sx = Math.min(W - r * 1.2, geo.right + r * 1.4), sy = geo.top + u * (name === "sunrise" ? 0.62 : 0.34);
  if (s.stars) {
    const g = ctx.createRadialGradient(sx, sy, 0, sx, sy, r * 2.6);
    g.addColorStop(0, "rgba(255,255,255,.2)"); g.addColorStop(1, "rgba(255,255,255,0)");
    ctx.fillStyle = g; ctx.fillRect(sx - r * 3, sy - r * 3, r * 6, r * 6);
    // The crescent: the disc, less a second disc.
    ctx.save(); ctx.beginPath(); ctx.rect(sx - r * 2, sy - r * 2, r * 4, r * 4); ctx.arc(sx + r * 0.34, sy - r * 0.12, r * 0.78, 0, 7); ctx.clip("evenodd");
    ctx.fillStyle = "#ebedfa"; ctx.beginPath(); ctx.arc(sx, sy, r * 0.8, 0, 7); ctx.fill(); ctx.restore();
  }
  const sky = geo.y;
  if (s.deck) soft(ctx, W, H, 16, make, (c) => {
    const base = sky * 0.5, q = sky * 0.15, g = c.createLinearGradient(0, 0, 0, base + q);
    g.addColorStop(0, rgb(s.deck[0])); g.addColorStop(1, rgb(s.deck[1])); c.fillStyle = g;
    c.fillRect(-9, -9, W + 64, base + 9); // Past the edge, or the blur leaves a seam.
    for (let x = 0, i = 0; x < W + q * 2; x += q * 1.5, i++) { c.beginPath(); c.ellipse(x, base, q * 1.1, q * (0.35 + 0.45 * unit(i, 45)), 0, 0, 7); c.fill(); }
  });
  if (s.cover) soft(ctx, W, H, 11, make, (c) => {
    const n = Math.max(4, Math.round(W / 210)), k = sky * 0.085;
    for (let i = 0; i < n; i++) {
      const x = (i + 0.5 + (unit(i, 58) - 0.5) * 0.5) / n * W, y = sky * (0.12 + ((i * 0.618 + 0.35) % 1) * 0.62), z = k * (0.8 + 0.5 * unit(i, 124));
      const g = c.createLinearGradient(0, y - z, 0, y + z * 0.7);
      g.addColorStop(0, "rgba(255,255,255,.44)"); g.addColorStop(1, "rgba(204,214,230,.34)"); c.fillStyle = g;
      c.beginPath(); c.ellipse(x, y + z * 0.1, z * 1.6, z * 0.6, 0, 0, 7); c.ellipse(x, y - z * 0.15, z * 0.9, z * 0.8, 0, 0, 7); c.ellipse(x + z * 0.85, y - z * 0.05, z * 0.75, z * 0.65, 0, 0, 7); c.fill();
    }
  });
  // The scrim keeps white words readable on the brightest sky.
  if (!s.stars) { ctx.fillStyle = fill(0, sky, [[0, "rgba(5,10,25,.5)"], [0.55, "rgba(5,10,25,.36)"], [1, "rgba(5,10,25,.05)"]]); ctx.fillRect(0, 0, W, sky);
    if (W >= 760) { const g = ctx.createLinearGradient(0, 0, W * 0.72, 0); g.addColorStop(0, "rgba(5,10,25,.42)"); g.addColorStop(0.5, "rgba(5,10,25,.33)"); g.addColorStop(1, "rgba(5,10,25,0)"); ctx.fillStyle = g; ctx.fillRect(0, 0, W * 0.72, sky); }
  }

  if (s.sun) {
    const g = ctx.createRadialGradient(sx, sy, 0, sx, sy, r * 3.4);
    g.addColorStop(0, rgb(s.sun, 0.55)); g.addColorStop(1, rgb(s.sun, 0));
    ctx.fillStyle = g; ctx.fillRect(sx - r * 4, sy - r * 4, r * 8, r * 8);
    ctx.strokeStyle = ctx.fillStyle = rgb(s.sun); ctx.lineWidth = r / 7; ctx.lineCap = "round";
    for (let i = 0; i < 12; i++) { const a = i * Math.PI / 6; ctx.beginPath(); ctx.moveTo(sx + Math.cos(a) * r * 1.35, sy + Math.sin(a) * r * 1.35); ctx.lineTo(sx + Math.cos(a) * r * 1.85, sy + Math.sin(a) * r * 1.85); ctx.stroke(); }
    ctx.beginPath(); ctx.arc(sx, sy, r, 0, 7); ctx.fill();
  }

  // Two ridges. She stands on the crest of the near one.
  const { x, y } = geo, ridge = (pts, c) => { ctx.fillStyle = c; ctx.beginPath(); ctx.moveTo(0, H); pts(); ctx.lineTo(W, H); ctx.closePath(); ctx.fill(); };
  ridge(() => { ctx.lineTo(0, y - u * 0.16); ctx.bezierCurveTo(W * 0.3, y - u * 0.36, W * 0.62, y + u * 0.04, W, y - u * 0.24); }, rgb(dim(s.low, 0.42)));
  const near = dim(s.low, 0.66);
  ridge(() => {
    ctx.lineTo(0, y + u * 0.1); ctx.bezierCurveTo(x * 0.4, y + u * 0.14, x * 0.68, y - 5, x, y - 5);
    ctx.bezierCurveTo(x + (W - x) * 0.4, y - 5, x + (W - x) * 0.7, y + u * 0.08, W, y + u * 0.1);
  }, fill(y, H, [[0, rgb(near)], [1, "#08090d"]]));
  ctx.fillStyle = "rgba(0,0,0,.28)"; ctx.beginPath(); ctx.ellipse(x + u * 0.05, y, u * 0.34, u * 0.022, 0, 0, 7); ctx.fill();
  if (s.stars) { // her headlamp
    // The point sits behind the lamp, so the beam leaves it as wide as the lens.
    const lx = geo.left + u * 0.404, ly = geo.top + u * 0.17, L = u * 0.6, a = -2.54;
    const g = ctx.createRadialGradient(lx, ly, 0, lx, ly, L); g.addColorStop(0, "rgba(255,240,200,.62)"); g.addColorStop(1, "rgba(255,240,200,0)");
    ctx.fillStyle = g; ctx.beginPath(); ctx.moveTo(lx, ly); ctx.arc(lx, ly, L, a - 0.24, a + 0.24); ctx.closePath(); ctx.fill();
  }
}

// drawRain adds the streaks for one moment.
function drawRain(ctx, W, geo, t) {
  ctx.strokeStyle = "rgba(255,255,255,.3)"; ctx.lineWidth = 1.2; ctx.beginPath();
  for (let i = 0; i < Math.min(150, W / 8); i++) {
    const y = (t * (340 + 220 * unit(i, 6)) + 900 * unit(i, 7)) % (geo.y * 1.04), x = unit(i, 5) * W;
    ctx.moveTo(x, y); ctx.lineTo(x - 4, y + 16);
  }
  ctx.stroke();
}
