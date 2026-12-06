# Hold ’til Dawn gameplay guide

Survive five nights on the island. Use daylight to prepare the outpost and find the locator radio parts. At night, defend the generator and keep the crew on its feet. **Play Solo** opens a local crew lobby with Medium difficulty and no automatic bots. Choose zero to four bots and their roles in the crew slots before starting. In an online crew, make sure someone selects Engineer before everyone marks Ready.

<!-- system-one-rules:start -->
## Rules every teammate needs

- **Survival and extraction.** The match ends if the generator is destroyed or nobody on the crew is standing. Install all three locator radio parts at the outpost’s dedicated radio table and complete the five-second repair in daylight before night 5 starts. On night 5, clear a landing pad for the helicopter. A clear pad always needs 10 consecutive seconds; the central countdown shows the pad and seconds remaining. If all pads are blocked at arrival, a generator above half HP buys 60 seconds to clear one.
- **Daylight and expeditions.** Gather, craft and go on expeditions by day. Dusk is the warning to return and take defensive positions. Humans can vote to shorten the day. One reusable key costs 10 wood and 10 stone and opens every chest while carried. Opening the chest and taking its contents are separate actions. Both landmark and scattered chests can contain radio parts. Chest contents are hidden until opened. A part takes a bag slot until it is stored, dropped or installed.
- **Defense.** Doors A, B and C are west, north and east. The announced lanes receive attacks. A breach lets enemies reach the generator. Engineers use crafted Repair kits to restore up to 100 HP to the generator, a door or a tower over three seconds. Previously broken doors have a reduced repair cap, and enemies inside can block their repair. Cover the repairer when a door is under pressure. On nights 2 and 4, kill the boss before dawn.
- **Roles and recovery.** The Scout starts with a bow and moves faster, which makes them a good expedition runner. The Engineer repairs and builds towers. The Healer starts with healing flasks and revives downed allies faster. Any role can throw a carried flask to create a five-second healing area for standing, unpoisoned teammates. Any regular crew member can revive a downed ally before they bleed out. A dead ally requires a Revival kit. Reviving takes time and leaves the rescuer exposed.
- **Team decisions.** Keep an endangered generator and the last standing teammate protected. When the outpost is stable, send a runner to a reachable chest while somebody else prepares supplies or repairs. Compare expedition and return time against daylight. Keep Repair kits with the Engineer and share spare crafting materials and healing items. Account for the humans already covering doors or doing an interaction.
<!-- system-one-rules:end -->

## Your first day

1. **Read the HUD.** Check the announced door, generator and door HP, and the day timer. Open the island map with **M** and use the chest markers to plan a route.
2. **Split the work.** Send a runner with a key to a reachable chest. Keep someone near the outpost to gather wood or stone and prepare for the first attack. Put surplus materials in the shared chest near the north wall so teammates can pick them up for crafting.
3. **Prepare a route home.** Travel back through a bridge or the road you already know. Leave time for enemies, blocked paths and a dusk warning that can come early if teammates vote to skip. If you are short on time, head back with what you have and finish the expedition the next day.

## Find the radio

At the workbench, press **C** and craft a **Chest key** for **10 wood and 10 stone**. Stand close to a locked chest and hold **E** for 2 seconds. Walking away, attacking, taking damage or releasing **E** interrupts the unlock. The key is kept after unlocking. Only opened chests appear on the map.

Drag the radio battery, antenna assembly or locator circuit from the chest into a free bag slot. The crew’s HUD tracks recovered parts. Take useful materials or equipment while you are there. Check another chest if you still need a part.

Bring each part to the separate radio table in the southeast of the outpost. Stand close and press **C** to open its panel, then press **E** to install the parts you carry. Once all three are installed, press **E** again in daylight to start the five-second repair. Stay still and avoid attacking or taking damage while it completes. Finish before dusk on day 5. During the final night, assign somebody to protect a clear landing pad as the crew holds the outpost.

## Fight the night

Defend the announced doors and reposition when the pressure shifts. If a gate falls, stop the enemies inside before they can finish the generator. As Engineer, carry a crafted Repair kit and tap **E** near a damaged door or tower from outside, or near the generator from inside. Stay in place for the three-second repair.

Regular enemies wind up before a melee hit on you and before every spit, so step back to avoid the hit. Grunts come for anyone repairing, reviving or standing alone outside, while Spitters back away and aim ahead of a runner, so keep moving sideways and close the distance. Wreckers ignore players and go straight for a door or a tower, so kill them first to save the door.

Stay out of the marked area when a boss telegraphs an attack. On nights 2 and 4, make sure somebody keeps dealing damage to the boss while the rest of the crew handles adds and breaches. Check the night progress bar for how much of the quota is left. Clearing a quota can end the night early.

Use a bandage with **Q** when you have room to finish healing. As Healer, carry a Healing flask anywhere in your bag, press **E** to aim, then left-click to throw without changing the selected item. Nearby chests, resources and teammates needing revival take priority over aiming. Right-click or Esc cancels aiming. The area heals standing, unpoisoned teammates within 1.8 tiles for five seconds, including the thrower if they stand in it. Hold **E** near a downed ally to revive them. The Healer takes 10 seconds and other roles take 20, so have someone cover the channel. To revive someone who has already died, carry a Revival kit to them and hold **E** for 3 seconds. Protect the last standing player so the team still has a chance to recover.

## Controls at a glance

Keys can be changed in Controls, on the title screen or the Esc pause screen. The controls help panel (H) always shows the current keys. **How to play**, on the title screen and the Esc pause screen, shows each rule with a short clip.

| Action | Default control |
| --- | --- |
| Move and aim | **WASD**, mouse |
| Attack with selected weapon | Left mouse button |
| Start gathering or begin a repair | Tap **E** nearby and stand still |
| Unlock a chest or revive | Hold **E** nearby |
| Choose a hotbar slot | **1–4** or mouse wheel |
| Open inventory or nearby storage | **Tab** |
| Pick up dropped items | **G** |
| Drop an item | Drag it out of the bag or hotbar |
| Open the nearby workbench or radio panel | **C** |
| Place a tower as Engineer | **T**, then left-click the site. **B** shows the shortcut. |
| Use a bandage | **Q** |
| Aim / throw a carried Healing flask (Healer, any selected slot) | E, then left-click |
| Enter or exit through a closed door at night as Engineer | Hold **F** |
| Open the island map | **M** |
| Vote to shorten the day | **V** |

Crafting recipes show what you can make with your current materials and unlocked tier. Stone spear and Stone armour are available from day one. Clearing night 1 unlocks the Long spear. Defeating the first boss unlocks the Titanium blade, Stun maul, Explosive arrows and Titanium armour. The Engineer can build towers with a hammer, wood and titanium, subject to the day’s tower limit. See the repository’s [play modes and implementation notes](../README.md#play) for setup and more detailed mechanics.

Crafted bows and the Scout bow have infinite normal arrows (18 damage). Only explosive arrows are crafted: 3 wood + 3 stone per arrow, for 50 blast damage. Load them into a bow and right-click to switch ammunition. Better held melee weapons gather resources faster. A Chest key costs 10 wood + 10 stone and is reusable; only unlocked chests appear on either map. Engineers may build towers on helipads.
