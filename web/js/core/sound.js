// The shared sound effects, made by tools/make_sounds.swift. Web Audio obeys
// the phone's silent switch.
import { prefs } from "./store.js";

const NAMES = ["tap", "whoosh", "bump", "star", "win", "lose", "buy", "pour", "pop1", "pop2", "pop3", "pop4", "pop5", "pop6"];
const buffers = new Map();
let audio = null;

/** Browsers only allow sound after a touch or key, so loading waits for one. */
function wake() {
  const Audio = window.AudioContext || window.webkitAudioContext;
  if (!Audio) return;
  if (!audio) {
    audio = new Audio();
    for (const name of NAMES) {
      fetch(`sounds/${name}.wav`).then((r) => r.arrayBuffer()).then((b) => audio.decodeAudioData(b))
        .then((b) => buffers.set(name, b)).catch(() => {});
    }
  }
  if (audio.state !== "running") audio.resume().catch(() => {});
}
addEventListener("pointerdown", wake, true);
addEventListener("keydown", wake, true);

export const sound = {
  get isOn() { return prefs.get("sound", true); },
  set isOn(on) { prefs.set("sound", on); },
  play(name) {
    const buffer = buffers.get(name);
    if (!buffer || !this.isOn || audio.state !== "running") return;
    const source = audio.createBufferSource();
    source.buffer = buffer;
    source.connect(audio.destination);
    source.start();
  },
  /** A pop for the nth success in a row, rising to the sixth. */
  pop(n) { this.play("pop" + Math.min(6, Math.max(1, n))); },
};
