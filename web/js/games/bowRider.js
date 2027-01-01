// Bow Rider: ride out from a camp that grows into a citadel.
import { heroDefense } from "./heroDefense.js";

export default heroDefense({
  id: "bowRider",
  tint: "rgb(51,115,217)",
  currency: "Renown",
  icon: "🎖️",
  shop: "Armory",
  rules: `Your horse carries you; your archer shoots on its own. Drag anywhere to ride, and defend the Base in the middle.

• Enemies drop gold when they fall. Ride over it, then stand on a pad to spend it on your archers, walls, hero and more.
• Upgrade the Base from a Camp all the way to a Citadel. Each step gets stronger walls, opens new plots and lets everything else go up further.
• Each step also lets you clear the fog from one of the four lands around home. A land has a gold mine that pays by itself and room for an archer camp, but it's one more way in for the enemy, and brings a few more of them.
• Bowmen stop and shoot from a distance. Keep moving and their arrows miss. A Warlord comes every 5 waves.

If your hero falls, it's back at the Base after 5 seconds. The run ends when the Base falls. Your score is waves survived, and every run earns Renown. Spend it in the Armory on upgrades that last for good. You can get all of it back at any time.`,
});
