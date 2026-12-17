// Bow Rider: defend the Base on horseback.
import { heroDefense } from "./heroDefense.js";

export default heroDefense({
  id: "bowRider",
  variant: "bowRider",
  tint: "rgb(51,115,217)",
  rules: "Ride out from your Base and defend it. Drag anywhere to steer your horse; your archer shoots the nearest enemy in range on its own. Enemies walk in from every side to tear down the Base, and drop gold when they fall: ride over it to pick it up. Stand on a pad by the Base to spend gold on Archers, a Catapult, Frost that slows enemies, stronger Walls, or your Hero, up to level 10; a pad rests a moment after each level. If your Hero falls, it's back at the Base after 5 seconds. A Warlord comes every 5 waves. The game ends when the Base falls; your score is how many waves you survived. Every wave's enemies are tougher and hit harder than the last, and drop a little more gold. Harder difficulties send more enemies that toughen faster.",
});
