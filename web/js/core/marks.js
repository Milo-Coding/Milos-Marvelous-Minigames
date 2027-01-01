// One mark per color index, shared by every game that sorts by color, so that
// nothing relies on hue alone. The same order as ColorMark.swift. They show in
// Colorblind Mode only: anything with the class "colormark" hides without it.
import { prefs } from "./store.js";

let isOn = prefs.get("colorblind", false);
const apply = () => document.body.classList.toggle("colorblind", isOn);
apply();
export const colorblind = {
  get isOn() { return isOn; },
  /** A "colorblind" event on window tells canvases to draw again. */
  set isOn(on) { isOn = on; prefs.set("colorblind", on); apply(); dispatchEvent(new Event("colorblind")); },
};

const PATHS = [
  "M12 21C5 15.5 2 12 2 8a5 5 0 0 1 10-1.5A5 5 0 0 1 22 8c0 4-3 7.500-10 13Z", // heart
  "M12 2C16 8 19 11 19 15a7 7 0 0 1-14 0C5 11 8 8 12 2Z", // drop
  "M3 5c9-2 18 0 18 9 0 5-5 7-9 6-5-1-8-6-9-15ZM12 12l9 9-2 1-8-9Z", // leaf
  "M12 1.500l3.200 6.900 7.500.9-5.500 5.200 1.400 7.400L12 18.200l-6.600 3.700 1.400-7.400L1.300 9.300l7.500-.9Z", // star
  "M15 2a10 10 0 1 0 7 13A9 9 0 0 1 15 2Z", // moon
  "M12 11c4 0 7 4 7 7.500S15 21 12 21s-7 1-7-2.500S8 11 12 11ZM5 7a2.300 3 0 1 1 0 .1ZM9.600 3.800a2.300 3 0 1 1 0 .1ZM14.400 5a2.300 3 0 1 1 4.600 0 2.300 3 0 1 1-4.600 0ZM0 10a2.300 3 0 1 1 4.600 0 2.300 3 0 1 1-4.600 0ZM19.400 10a2.300 3 0 1 1 4.600 0 2.300 3 0 1 1-4.600 0Z", // paw
  "M14 1 4 14h7l-2 9L20 9h-7Z", // bolt
  "M12 1l8.500 11L12 23 3.500 12Z", // diamond
  "M7 19a5 5 0 0 1-.5-10A6.500 6.500 0 0 1 19 10.500 4.300 4.300 0 0 1 18.500 19Z", // cloud
  "M13 1c1 5 7 7 7 14a8 8 0 0 1-16 0c0-4 2-6 4-8 0 3 1 4 2 4 2-3 1-7 3-10Z", // flame
  "M2 6l5.500 5L12 3l4.500 8L22 6l-2 14H4Z", // crown
  "M12 2a10 10 0 1 0 .01 0Z", // circle
];

/** A color's mark centered at (x, y), to go inside an SVG. */
export const mark = (color, x, y, size, fill, more = "") =>
  `<path class="colormark" d="${PATHS[color % PATHS.length]}" transform="translate(${x - size / 2} ${y - size / 2}) scale(${size / 24})" fill="${fill}" ${more}/>`;

/** The mark as an SVG of its own. */
export const markSVG = (color, size, fill) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" style="display:block" aria-hidden="true">${mark(color, 12, 12, 24, fill)}</svg>`;
