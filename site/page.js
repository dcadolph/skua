{
  const $ = (id) => document.getElementById(id), all = (q) => [...document.querySelectorAll(q)];

  // The sample day. The lines are the app's own: the first three from
  // eventLine in Plans.swift, the last from voiceLines in voicebank.go.
  const DAY = [
    { what: "Morning run at 7:30 AM", grade: "Good", sky: "sunrise", art: "clear", alt: "Bonxie, a round cream and gray seabird, with reading glasses on a cord and a green notebook under her wing.", line: "Sky's on your side for this one. Go do your thing." },
    { what: "Lunch outside at 12:30 PM", grade: "Good", sky: "day", art: "clear", alt: "Bonxie with her reading glasses and green notebook.", line: "A shower could wander by. Tuck a jacket in your bag and carry on." },
    { what: "Soccer practice at 5:30 PM", grade: "Rough", sky: "rain", art: "rain", alt: "Bonxie in a yellow oilskin coat and hat.", line: "Rain sits right on it. You're likely locked in, so pack real cover and mind the footing." },
    { what: "Nothing planned at 9:00 PM", grade: "", sky: "night", art: "night", alt: "Bonxie looking up with a headlamp on.", line: "Clear tonight, 58°. Step out and look up before bed." },
  ];
  const sky = $("sky"), was = $("was"), hero = sky.parentElement, bird = $("bird"), still = $("still");
  const calm = matchMedia("(prefers-reduced-motion: reduce)");
  let at = 2, plate = null, geo = null, W = 0, H = 0, seen = true, held = calm.matches, last = 0, going = false;
  const make = (w, h) => Object.assign(document.createElement("canvas"), { width: Math.max(1, w), height: Math.max(1, h) });

  function measure() {
    const h = hero.getBoundingClientRect(), b = bird.getBoundingClientRect(), dpr = Math.min(2, devicePixelRatio || 1);
    W = h.width; H = h.height;
    geo = { left: b.left - h.left, right: b.right - h.left, top: b.top - h.top, w: b.width, x: b.left - h.left + b.width * 0.45, y: b.bottom - h.top };
    for (const c of [sky, was]) { c.width = Math.round(W * dpr); c.height = Math.round(H * dpr); }
    plate = make(sky.width, sky.height);
  }
  function paint() {
    const c = plate.getContext("2d");
    c.setTransform(plate.width / W, 0, 0, plate.height / H, 0, 0);
    drawSky(c, W, H, DAY[at].sky, geo, make);
    frame(performance.now());
  }
  function frame(now) {
    const c = sky.getContext("2d");
    c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(plate, 0, 0);
    if (DAY[at].sky === "rain") { c.setTransform(sky.width / W, 0, 0, sky.height / H, 0, 0); drawRain(c, W, geo, now / 1000); }
  }
  function run(now) {
    going = seen && !held && !document.hidden && DAY[at].sky === "rain";
    if (!going) return;
    if (now - last > 38) { last = now; frame(now); }
    requestAnimationFrame(run);
  }
  const start = () => { if (!going) requestAnimationFrame(run); };

  function pick(i) {
    const d = DAY[i];
    was.getContext("2d").drawImage(sky, 0, 0);
    was.style.transition = "none"; was.style.opacity = 1; was.offsetWidth; was.style.transition = ""; was.style.opacity = 0;
    at = i;
    all("#day button").forEach((b, n) => b.setAttribute("aria-pressed", n === i));
    all("#bird img").forEach((m) => { const on = m.dataset.o === d.art; m.classList.toggle("on", on); m.alt = on ? d.alt : ""; });
    $("what").textContent = d.what; $("line").textContent = d.line;
    $("chip").textContent = d.grade; $("chip").className = "chip " + d.grade; $("chip").hidden = !d.grade;
    still.classList.toggle("gone", d.sky !== "rain"); // Keeps its space, so the page below holds still.
    paint(); start();
  }
  all("#day button").forEach((b, i) => { b.onclick = () => pick(i); });
  still.hidden = calm.matches;
  still.onclick = () => { held = !held; still.textContent = held ? "Let it rain" : "Stop the rain"; start(); };
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; start(); }).observe(hero);
  document.addEventListener("visibilitychange", start);
  new ResizeObserver(() => { measure(); paint(); start(); }).observe(hero);

  // One switch turns the whole log.
  all("#page p[data-p]").forEach((p) => { p.dataset.b = p.textContent; });
  all(".voice button").forEach((b) => { b.onclick = () => {
    all(".voice button").forEach((o) => o.setAttribute("aria-pressed", o === b));
    all("#page p[data-p]").forEach((p) => { p.textContent = p.dataset[b.dataset.v]; });
  }; });

  // The six palettes, on one phone. Colors are Theme.swift's.
  const LOOKS = [["Storm", "#19212f", "#ff7d32"], ["Beach", "#04242c", "#edcc8c"], ["Night", "#121221", "#a89edb"], ["Forest", "#1c230c", "#ccea66"], ["Dusk", "#2e1445", "#ff859e"], ["Paper", "#f5f2eb", "#d94d26"]];
  LOOKS.forEach(([name, g, a], i) => {
    const b = document.createElement("button"), dot = document.createElement("i");
    b.type = "button"; b.setAttribute("aria-pressed", i === 0); dot.style.cssText = `--g:${g};--a:${a}`;
    b.append(dot, name); $("looks").append(b);
    b.onclick = () => {
      all("#looks button").forEach((o) => o.setAttribute("aria-pressed", o === b));
      $("phone").src = `img/phone-${name.toLowerCase()}.webp`; $("phone").alt = `Skua on an iPhone, in the ${name} look.`;
    };
  });

  // A phone can't open a Mac download, so it gets a way to send the page on.
  if (matchMedia("(hover: none) and (pointer: coarse)").matches) { $("go-mac").hidden = true; $("go-phone").hidden = false; }
  all(".send").forEach((a) => { a.onclick = async (e) => {
    e.preventDefault();
    if (navigator.share) {
      try { return await navigator.share({ title: "Skua", url: location.href }); } catch (err) { if (err.name === "AbortError") return; }
    }
    try { await navigator.clipboard.writeText(location.href); a.textContent = "Link copied"; } catch { a.textContent = "It's at skuaweather.com"; }
  }; });
}
