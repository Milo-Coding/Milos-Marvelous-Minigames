// Where a game's permanent upgrades are bought, on its start screen. The same
// job as Workshop.swift.
import { h } from "./ui.js";
import { upgrades } from "./upgrades.js";
import { sound } from "./sound.js";

/** list is the game's upgrades, each with an icon; redraw() shows what changed. */
export function workshop(gameID, list, { title, currency, icon, tint }, redraw) {
  const p = upgrades.load(gameID);
  return h("div.optioncard.workshop", { style: { "--tint": tint } },
    h("div.line", h("b", title), h("b.mono.balance", { "aria-label": `${p.balance} ${currency}` }, `${icon} ${p.balance.toLocaleString()}`)),
    list.map((u) => {
      const level = upgrades.level(p, u.id), cost = upgrades.nextCost(p, u);
      return h("div.line",
        h("span.badge" + (level ? ".on" : ""), { "aria-hidden": true }, u.icon),
        h("div.what", h("b", u.title), h("span.pips", { role: "img", "aria-label": `Level ${level} of ${u.costs.length}` }, u.costs.map((_, i) => h("i" + (i < level ? ".on" : "")))), h("small", u.effect(Math.max(1, level)))),
        h("button.chunky", { disabled: cost == null || cost > p.balance, style: { "--face": tint }, "aria-label": cost == null ? `${u.title}, full` : `Buy ${u.title} for ${cost} ${currency}`,
          on: { click: () => { upgrades.buy(gameID, u); sound.play("buy"); redraw(); } } }, cost == null ? "Full" : `${icon} ${cost}`));
    }),
    h("div.line", h("small", { style: { flex: 1 } }, `Every run earns ${currency}, and upgrades last for good.`),
      p.spent > 0 && h("button.linkbtn", { on: { click: () => { upgrades.refundAll(gameID); sound.play("whoosh"); redraw(); } } }, "Refund All")));
}
