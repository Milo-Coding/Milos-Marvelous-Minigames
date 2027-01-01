// Permanent upgrades for Rolling Fort, Bow Rider and Ice Survive. The same
// rules as Core/Upgrades.swift, so change both together.
//
// An upgrade is {id, title, costs: [cheapest…], effect(level)}; the length of
// costs is its cap. Progress is {balance, levels: {id: level}, spent}.
import { data } from "./store.js";

export const upgrades = {
  load(gameID) { return data.get(gameID + ".upgrades") ?? { balance: 0, levels: {}, spent: 0 }; },
  level(p, id) { return p.levels[id] ?? 0; },
  /** The next level's cost, or null at the cap. */
  nextCost(p, u) { return u.costs[upgrades.level(p, u.id)] ?? null; },
  earn(gameID, amount) { return update(gameID, (p) => { p.balance += Math.max(0, amount); }); },
  buy(gameID, u) {
    return update(gameID, (p) => {
      const cost = upgrades.nextCost(p, u);
      if (cost == null || cost > p.balance) return;
      p.balance -= cost;
      p.spent += cost;
      p.levels[u.id] = upgrades.level(p, u.id) + 1;
    });
  },
  /** Gives back exactly what was spent, for free. */
  refundAll(gameID) { return update(gameID, (p) => { p.balance += p.spent; p.spent = 0; p.levels = {}; }); },
};

function update(gameID, change) {
  const p = upgrades.load(gameID);
  change(p);
  data.set(gameID + ".upgrades", p);
  return p;
}
