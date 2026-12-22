# PROVINCIA (working title) — Game Design

2D isometric ancient-Roman city-builder for Windows, built in Godot 4 (GDScript).
Original IP: no names, art, text, music or code from Caesar IV or any other game.
Mechanics inspired by the classic city-building genre are fine; everything else is original.

## Title candidates
1. **Provincia** (current working title)
2. **Via Aurea** (The Golden Road)
3. **Urbs Nova** (New City)
4. **Legatus**
5. **Imperium Foundations**

## Core fantasy
You are a newly appointed Legatus (governor). Found cities, feed and house the people,
grow trade, keep order, and earn the favor of the Senate to climb toward the highest office.

## Story (working)
Year 112 AD. Rome's old provinces are rich; the frontier is neglected. After a political
rival maneuvers you out of the capital, you are "promoted" to a remote Balkan province:
a river valley with fertile land, rich ore in the mountains, and a hostile border.
Your rival expects you to fail. Your story is turning dust into a showcase province
while exposing who in the Senate is starving the frontier of funds.

### Campaign (v1 = 3 scenarios, expandable)
1. **The River Town** — Found the first settlement on a river plain (inspired by the real Roman colony of Scupi, near modern Skopje). Teaching scenario: roads, housing, food, water, basic trade. Goal: population + prosperity targets.
2. **The Iron Road** — Mines in the hills, industry, a road to the coast, first foreign trade routes. Goal: export quota + Senate favor.
3. **Winter at the Border** — Plague, supply crisis, and border raids. Goal: survive, defend, and reveal the conspiracy letter chain.
Future: coastal city, desert trade route, capital-scale finale, map editor scenarios.

## Core mechanics (v1)
- Grid-based isometric map, roads required for service coverage.
- **Coverage by road distance** (no wandering "walkers"): service buildings cover houses within N road tiles.
- Housing evolves through tiers when needs are met: water, food, religion, entertainment, goods.
- Goods and industry: farms/mines -> workshops -> markets. Warehouses and granaries.
- Workforce: buildings need workers; unemployment and labor shortage matter.
- Economy: taxes, wages, upkeep, trade (import/export prices), Senate favor, city rating.
- Hazards: fire, disease, crime, raids (later), disaster events.
- Advisors panel: labor, finance, trade, health, security, Senate.
- Scenarios have win/lose goals and time limits.

## Signature Features
Three systems that set Provincia apart from classic Roman city-builders. Built in this order,
one at a time, before any art polish. All numbers and texts live in JSON data files.

### 1. Transparent Advisor ("Why?" system)
The city never hides its reasons. Anything the player can see can explain itself in plain language.
- **Houses** say exactly what blocks the next level, with distances and limits:
  "Needs food: nearest Market is 13 road tiles away (max 10)".
- **Workplaces** state their condition: "Idle: no clay in storage", "Short 4 workers", "No road access".
- **Top-bar numbers** (Denarii, Population, Workers, Wheat) open a short breakdown on click:
  income and costs by source, production and consumption by building type.
- **Alerts**: a list of the 3–5 most important problems right now. Clicking one moves the camera
  to the place and selects the building.
- Clicking a building pins its explanation, so the player can read it while moving the camera.

### 2. Seasons and the River
The year has a rhythm, and the river is both a gift and a threat.
- Four seasons per year, shown in the top bar and as a subtle tint on the map.
- Farms produce mostly at the summer/autumn harvest; granaries must carry the city through winter.
- Winter raises demand: a new good, **Firewood**, cut by a **Woodcutter** on forest tiles.
- Random yearly river events: a **good flood** (fertile soil, bonus harvest for farms near the river),
  a **bad flood** (damages buildings in the flood zone beside the river), and **drought** (smaller harvest).
  The player is warned one season ahead.
- Harvest curves, event chances and damage are all data (JSON).

### 3. Factions and Political Decisions
The governor answers to people, not only to numbers.
- Four factions, each with an approval meter from 0 to 100:
  - **Plebs**: food, jobs, entertainment, low taxes.
  - **Merchants**: trade, markets, roads, low tariffs.
  - **Veterans**: security, land, military spending.
  - **Senate**: tribute paid, goals met, prestige buildings.
- Approval changes the game: low Plebs bring unrest and emigration; low Merchants give worse trade prices;
  low Veterans weaken security; low Senate cuts funding and can end in dismissal (scenario loss).
- Every few months a **decision event** offers 2–3 choices with clear trade-offs, for example
  "Grain shortage: open the granaries / sell grain abroad / ask the Senate for aid".
  At least 15 events, written in the governor's voice; some hint at the rival's conspiracy in Rome.
- A **Factions panel** shows each meter and why it is rising or falling, using the advisor system.
- **Policies** the player sets in that panel: taxes, tariffs, military spending and tribute to Rome.
  Each has a money effect and a faction effect.
- New buildings for faction needs: **Theatre** (entertainment), **Guard Post** (security), **Basilica** (prestige).
- Factions react to seasons and the river: a hungry or cold winter, full granaries before winter,
  a great flood survived with or without losses, a good flood, a drought.

### 4. Defense as Logistics
Combat in classic Roman city-builders was shallow: whoever has more troops wins. Provincia has
**no tactical battles**. Defense is a building and supply puzzle: where you build walls and towers,
and whether you can keep a garrison fed, armed and paid.

**Step 1 - Defenses and garrison**
- **Palisade** (drawn in lines like roads). Roads can't cross it, except through a **Gate**,
  which is placed on a palisade tile and works as both wall and road.
- **Watchtower**: adds defense in a radius and (step 2) spots raiders early. Needs a few workers.
- **Barracks**: houses a garrison (its workers are the soldiers). Every month each barracks needs
  wheat and weapons from the stores, plus soldiers' pay. Supplied and paid, garrison strength rises
  month by month; hungry, unarmed or unpaid, it falls, and the Veterans grow angry.
- **Weapons** come from the existing chain: Iron Mine -> Smithy. A Smithy forges weapons instead of
  tools whenever the armoury holds less than a few months of the garrison's needs (no micromanagement).
- **Defense rating** (0-100) for every tile: palisade nearby + watchtower in range (scaled by its staff)
  + garrison in range (scaled by its strength). Shown as a coloured map overlay while any defense
  tool is selected, and explained by the advisor:
  "Weak defense (25): no watchtower within 8 tiles, garrison unsupplied".

**Step 2 - Raids and diplomacy**
- Raiders come from a defined **hostile map edge**. Watchtowers spot them early: a yellow inbox card
  ("raiders sighted - 3 months until they arrive"), then a red card when they arrive.
- The yellow card offers alternatives: **pay tribute** (denarii), **negotiate** (needs Senate or
  Merchant favor), or **prepare** (rely on your defenses).
- On arrival, the defense rating where they strike is compared with raid strength: **repelled**,
  **looted** (goods stolen from the stores, buildings damaged), or **houses burned**. The red card says
  exactly what was lost and why.
- Raid size grows with city wealth and time, and scales with scenario difficulty.
- Factions react: Veterans like strong defense and repelled raids; Plebs hate burned homes; the
  Senate dislikes paying barbarians too much tribute.
- "Winter at the Border" uses this system: a hostile border edge, 2-3 escalating raids, and the
  Naso chain tied to the missing supplies.
- All numbers live in data/defense.json and data/raids.json.

### Message inbox (how events reach the player)
Decisions and story events never stop the game. They arrive as small cards on the right side
(subject + one-line preview) and slide in from the right; clicking a card opens the full text and choices.
- **Green**: optional (a traveller's gift, a kind word from a senator). Ignored, it simply expires.
- **Yellow**: a decision with a deadline ("3 months left"). Ignored, its default outcome happens; the card says which.
- **Red**: important (Senator Naso's chain, floods, raids, dismissal warning). Pulses; slows 3x to 1x.
  A menu option makes red events pause the game instead (off by default).
- At most 5 cards are shown; the rest collapse into "+N more".
- Decisions come every 8–12 months, minor green events every 4–6 months.
  Each event has `priority`, `expires_in_months` and `default_choice` in data/decisions.json.
- Scenario intro, victory and defeat are still full-screen story windows.

## Visual style (v1)
Placeholder colored isometric diamonds/boxes, one color per building type, simple labels.
Sprite-swappable by design: every building/tile points to a data entry with a `sprite` path
so real art can replace shapes later without code changes.

### Art and animation (first pass)
- Tiles are 128x64. Housing plots are 2x2 (4x the people of the old 1-tile plot), Market 3x3.
- Raw art goes in `assets/sprites/raw/`; `tools/import_sprites` trims it, checks transparency,
  finds the plinth, scales it to its footprint and writes the anchor to `data/sprites.json`.
  Buildings without art keep their coloured box.
- Fountain: a better Well that adds appeal (Plebs like living within 3 tiles of one).
- Life (decoration only, never affects the rules): rippling water in wells and fountains,
  chimney smoke, river movement, and small citizens walking the roads. Numbers in `data/effects.json`.

## Data-driven design
Buildings, goods, housing tiers, scenarios and campaign text live in JSON/Resource files,
not hard-coded, so new content is added without touching code.

## Roadmap
- **Phase 1 – Core prototype:** isometric map, camera pan/zoom, road + building placement, housing growth, food + water, basic budget. One sandbox map.
- **Phase 2 – Systems:** goods/industry, workforce, trade, advisors, fire/disease events, save/load.
- **Phase 3 – Campaign:** scenario goals/win-lose, 3 scenarios, story dialogue screens, simple map editor.
- **Phase 4 – Polish:** real art, audio, UI polish, balance, installer.

## Open questions for the owner
- Final title.
- Difficulty target (relaxed vs demanding).
- Whether to add a military/combat layer or keep it mostly about building.
