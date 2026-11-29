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

## Visual style (v1)
Placeholder colored isometric diamonds/boxes, one color per building type, simple labels.
Sprite-swappable by design: every building/tile points to a data entry with a `sprite` path
so real art can replace shapes later without code changes.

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
