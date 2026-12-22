// Jam Buster's art as SVG. The app's version (JamBusterArt.swift) uses the
// same numbers, so change both together.

const TURN = { right: 0, down: 90, left: 180, up: -90 };

/** Mixes a "#rrggbb" color with white (`to` 255) or black (`to` 0). */
const mix = (hex, to, by) => `rgb(${[1, 3, 5].map((i) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - by) + to * by)).join(",")})`;

/**
 * A vehicle seen from above, with an arrow on top showing where it will drive:
 * a sedan, sports car or pickup, or a box truck if it's 3 cells long. `along`
 * and `across` are its size in pixels. Drawn pointing right, 100 units across,
 * then turned.
 */
export function vehicleSVG(v, color, along, across) {
  const style = v.length === 3 ? "truck" : ["sedan", "sports", "pickup"][v.id % 3], truck = style === "truck";
  const L = (100 * along) / across, f = L / 2 - 4, h = 37, turn = TURN[v.direction];
  const GLASS = "rgb(33,48,69)", dark = (by) => mix(color, 0, by), light = (by) => mix(color, 255, by);
  const box = (x0, y0, x1, y1, r, fill, more = "") => `<rect x="${x0}" y="${y0}" width="${x1 - x0}" height="${y1 - y0}" rx="${r}" fill="${fill}" ${more}/>`;
  const line = (x0, y0, x1, y1, w, c) => `<path d="M${x0} ${y0}L${x1} ${y1}" stroke="${c}" stroke-width="${w}"/>`;
  const both = (draw) => draw(-1) + draw(1);
  // The light always comes from the top left of the screen.
  const lit = v.direction === "right" || v.direction === "up" ? -1 : 1, paint = `jam-${v.id}`;
  const painted = (x0, y0, x1, y1, r) => box(x0, y0, x1, y1, r, `url(#${paint})`, `stroke="${dark(0.5)}" stroke-width="2.5"`);
  let art = `<linearGradient id="${paint}" gradientUnits="userSpaceOnUse" x1="0" x2="0" y1="${lit * h}" y2="${-lit * h}"><stop offset="0" stop-color="${light(0.35)}"/><stop offset=".5" stop-color="${color}"/><stop offset="1" stop-color="${dark(0.25)}"/></linearGradient>`;

  // Shadow, down and to the right on screen.
  const a = (-turn * Math.PI) / 180, sx = 3 * Math.cos(a) - 6 * Math.sin(a), sy = 3 * Math.sin(a) + 6 * Math.cos(a);
  art += `<g fill="rgba(0,0,0,.35)" transform="translate(${sx} ${sy})">${truck ? box(-f, -h - 1, f - 70, h + 1, 6, "inherit") + box(f - 62, -33, f, 33, 14, "inherit") : box(-f, -h, f, h, 22, "inherit")}</g>`;

  for (const x of truck ? [-f + 34, -f + 70, f - 32] : [-f + 36, f - 38]) art += both((k) => box(x - 15, k * h - 6, x + 15, k * h + 6, 4, "rgb(23,23,23)"));
  const mirror = truck ? f - 26 : style === "pickup" ? f - 50 : f - 60;
  art += both((k) => box(mirror - 6, k * (h + 3) - 4, mirror + 6, k * (h + 3) + 4, 3, dark(0.3)));

  let arrow;
  if (style === "sedan") {
    art += painted(-f, -h, f, h, 24) + both((k) => line(f - 44, k * 21, f - 12, k * 15, 2, "rgba(0,0,0,.18)"));
    art += box(-f + 22, -30, f - 46, 30, 16, GLASS) + box(-f + 38, -29, f - 72, 29, 11, light(0.14));
    arrow = -17;
  } else if (style === "sports") {
    art += painted(-f, -h, f, h, 31) + both((k) => box(f - 44, k * 8 - 4, f - 4, k * 8 + 4, 1, "rgba(255,255,255,.9)")
      + box(-f + 12, k * 8 - 4, -f + 28, k * 8 + 4, 1, "rgba(255,255,255,.9)") + box(f - 36, k * 23 - 2.5, f - 20, k * 23 + 2.5, 2.5, "rgba(0,0,0,.4)"));
    art += box(-f - 1, -h + 1, -f + 11, h - 1, 4, dark(0.5)) + box(-f + 26, -30, f - 44, 30, 21, GLASS) + box(-f + 42, -27, f - 74, 27, 14, light(0.14));
    arrow = -16;
  } else if (style === "pickup") {
    art += painted(-f, -h, f, h, 15) + both((k) => line(f - 34, k * 19, f - 8, k * 19, 2, "rgba(0,0,0,.18)")) + box(-f + 9, -29, -8, 29, 5, "rgb(43,43,43)");
    for (const y of [-20, 0, 20]) art += line(-f + 12, y, -11, y, 2, "rgba(255,255,255,.1)");
    art += box(0, -31, f - 36, 31, 11, GLASS) + box(11, -30, f - 60, 30, 7, light(0.14));
    arrow = (-f + 1) / 2;
  } else {
    art += box(f - 74, -15, f - 56, 15, 2, "rgb(38,38,38)") + painted(f - 62, -33, f, 33, 14) + box(f - 36, -28, f - 16, 28, 6, GLASS) + painted(-f, -h - 1, f - 70, h + 1, 6);
    for (let x = -f + 12; x < f - 74; x += 24) art += line(x, -h + 2, x, h - 2, 2, "rgba(0,0,0,.13)");
    art += both((k) => line(-f + 4, k * (h - 6), f - 74, k * (h - 6), 2.5, "rgba(255,255,255,.35)"));
    arrow = -35;
  }

  // A glint on the windshield, then the lights.
  const g = truck ? f - 34 : style === "pickup" ? f - 57 : style === "sports" ? f - 66 : f - 68;
  art += `<path d="M${g} -20l14 7v10l-14 -7z" fill="rgba(255,255,255,.3)"/>`;
  art += both((k) => {
    const y = k * (style === "sports" ? 20 : 25);
    return box(f - 9, y - 6, f - 1, y + 6, 3, "rgb(255,242,166)") + box(-f + 1, y - 6, -f + 7, y + 6, 2, "rgb(204,15,15)");
  });

  // The arrow, outlined so it reads on every color.
  const z = truck ? 1.25 : 1, head = `M${arrow - 19 * z} 0H${arrow + 18 * z}M${arrow + 2 * z} ${-16 * z}L${arrow + 18 * z} 0L${arrow + 2 * z} ${16 * z}`;
  for (const [c, w] of [["rgba(0,0,0,.4)", 16], ["#fff", 9.5]]) art += `<path d="${head}" fill="none" stroke="${c}" stroke-width="${w * z}" stroke-linecap="round" stroke-linejoin="round"/>`;

  const flat = v.direction === "left" || v.direction === "right", [w, hgt] = flat ? [L, 100] : [100, L];
  return `<svg viewBox="${-w / 2} ${-hgt / 2} ${w} ${hgt}" width="${flat ? along : across}" height="${flat ? across : along}" style="display:block;overflow:visible"><g transform="rotate(${turn})">${art}</g></svg>`;
}

/** The parking lot: worn asphalt, with a painted cross where cells meet. */
export function lotSVG(cells, side) {
  // The same specks every time.
  let seed = 7, art = "", marks = "";
  const next = () => (seed = (seed * 1103 + 12345) % 65536) / 65536, s = side / cells, arm = s * 0.1;
  const dot = (r, fill) => { const x = next() * side, y = next() * side; art += `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="${r().toFixed(2)}" fill="${fill}"/>`; };
  for (let i = 0; i < 5; i++) dot(() => side * (0.04 + next() * 0.05), "url(#jam-oil)");
  for (let i = 0; i < 240; i++) dot(() => 0.4 + next() * 0.7, i % 2 ? "rgba(0,0,0,.2)" : "rgba(255,255,255,.13)");
  for (let r = 1; r < cells; r++) for (let c = 1; c < cells; c++) marks += `M${c * s - arm} ${r * s}h${2 * arm}M${c * s} ${r * s - arm}v${2 * arm}`;
  return `<svg width="${side}" height="${side}" style="position:absolute;inset:0;background:linear-gradient(rgb(87,92,102),rgb(64,69,77))">
    <radialGradient id="jam-oil"><stop offset="0" stop-opacity=".22"/><stop offset="1" stop-opacity="0"/></radialGradient>
    ${art}<path d="${marks}" stroke="rgba(255,255,255,.28)" stroke-width="1.5" stroke-linecap="round"/></svg>`;
}

/** An eight-pointed impact star, `size` pixels wide. */
export function starSVG(size) {
  const points = (r) => [...Array(16)].map((_, i) => { const d = i % 2 ? r / 2 : r; return `${(Math.cos((i * Math.PI) / 8) * d).toFixed(1)},${(Math.sin((i * Math.PI) / 8) * d).toFixed(1)}`; }).join(" ");
  return `<svg viewBox="-50 -50 100 100" width="${size}" height="${size}" style="display:block"><polygon points="${points(50)}" fill="#ff9500"/><polygon points="${points(31)}" fill="#ffcc00"/></svg>`;
}
