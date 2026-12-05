class_name HowToPlayTopics
extends RefCounted

const TOPICS := [
	{
		"id": "objective",
		"title": "OBJECTIVE",
		"text": "Survive five nights. By day, gather, craft and find the three locator radio parts. At night, defend the generator. The match ends if the generator is destroyed or nobody on the crew is standing.",
	},
	{
		"id": "keys_and_chests",
		"title": "KEYS & CHESTS",
		"text": "Open the workbench with {craft} and craft a Chest key: 4 wood and 4 stone. Stand by a locked chest and hold {interact} for 2 seconds. Moving, attacking or taking damage interrupts the unlock. Drag what you need into your bag.",
	},
	{
		"id": "radio",
		"title": "RADIO",
		"text": "Bring each part to the radio table in the southeast of the outpost. Press {craft} to open it and {interact} to install. With all three installed, press {interact} in daylight and stay still for 5 seconds. Finish before night 5.",
	},
	{
		"id": "roles",
		"title": "ROLES",
		"text": "Scout: starts with a bow and moves faster, the expedition runner. Engineer: repairs and builds towers. Healer: starts with healing flasks and revives faster. An online crew needs an Engineer before everyone marks Ready.",
	},
	{
		"id": "repair_and_towers",
		"title": "REPAIR & TOWERS",
		"text": "Engineer only. Carry a Repair kit and tap {interact} near a damaged door, tower or the generator, then stay in place for 3 seconds to restore up to 100 HP. Press {build}, then left-click a site to place a tower.",
	},
	{
		"id": "revive",
		"title": "REVIVE",
		"text": "Hold {interact} near a downed ally to revive them: 10 seconds as Healer, 20 seconds as any other role. An ally who has already died needs a Revival kit and a 3-second hold. Have someone cover you.",
	},
	{
		"id": "night_and_bosses",
		"title": "NIGHT & BOSSES",
		"text": "Doors A, B and C are west, north and east. Defend the announced doors. Enemies wind up before they hit, so step back. Kill Wreckers first to save the door. Stay out of marked areas. Bosses arrive on nights 2 and 4.",
	},
	{
		"id": "helicopter",
		"title": "HELICOPTER",
		"text": "On night 5, clear a landing pad for the helicopter and keep it clear for 10 consecutive seconds. The central countdown shows the pad and the seconds remaining.",
	},
]


static func clip_path(id: String) -> String:
	return "res://art/handbook/%s.ogv" % id
