extends RefCounted

const Seasons = preload("res://scripts/sim/seasons.gd")
const Defense = preload("res://scripts/sim/defense.gd")
## The monthly rules, run in order: workforce -> production -> imports -> garrison ->
## supply houses -> exports -> house growth -> budget. `sim` is the CitySim node.


static func empty_stats() -> Dictionary:
	return {
		"income": 0, "expense": 0, "tax": 0, "upkeep": 0, "trade_in": 0, "trade_out": 0,
		"labor": 0, "jobs": 0, "unemployed": 0, "immigration_blocked": false,
		"made": {}, "used": {}, "traded": {},
		# Breakdowns for the advisor ("Why?") panels:
		"income_by": {},   # "tax" / "export:<good>" -> denarii
		"cost_by": {},     # "upkeep:<building id>" / "import:<good>" -> denarii
		"made_by": {},     # good -> {building id: amount}
		"used_by": {},     # good -> {building id or "house": amount}
		"jobs_by": {},     # building id -> [filled, total]
	}


static func _add(d: Dictionary, key: String, amount: float) -> void:
	d[key] = d.get(key, 0.0) + amount


static func _add2(d: Dictionary, outer: String, key: String, amount: float) -> void:
	if not d.has(outer):
		d[outer] = {}
	_add(d[outer], key, amount)


static func run(sim) -> void:
	var st := empty_stats()
	for g in GameData.goods_order:
		st["made"][g] = 0.0
		st["used"][g] = 0.0
		st["traded"][g] = 0.0
	var houses := []
	for b in sim.buildings.values():
		if sim.type_of(b) == "house":
			houses.append(b)
	houses.sort_custom(func(a, c): return a["uid"] < c["uid"])

	_workforce(sim, st)
	var cap: Dictionary = sim.storage_capacity()
	_production(sim, st, cap)
	var trade_left := _trade_capacity(sim)
	if sim.embargo_months > 0:   # scenario event: trade routes closed
		trade_left = 0.0
		sim.embargo_months -= 1
	trade_left = _imports(sim, st, cap, trade_left)
	Defense.monthly(sim, st)   # soldiers eat and are armed before the houses are supplied
	_supply_houses(sim, st, houses)
	_exports(sim, st, trade_left)
	_grow_houses(sim, st, houses)
	_budget(sim, st)
	for g in GameData.goods_order:
		# Stock above capacity (e.g. a scenario's starting supplies) is kept; it just can't grow.
		sim.stock[g] = maxf(sim.stock[g], 0.0)
	sim.stats = st


# ---------- workforce ----------

## Residents provide workers. If there are more jobs than workers, every building
## gets the same share of its workers.
static func _workforce(sim, st: Dictionary) -> void:
	var labor := int(sim.population * float(GameData.econ("worker_share", 0.4)))
	var jobs := 0
	for b in sim.buildings.values():
		if b["connected"]:
			jobs += sim.workers_of(b)
	var fill := 0.0 if jobs == 0 else minf(1.0, float(labor) / jobs)
	for b in sim.buildings.values():
		b["staff"] = sim.workers_of(b) * fill if b["connected"] else 0.0
		var w: int = sim.workers_of(b)
		if w > 0:
			var entry: Array = st["jobs_by"].get(b["id"], [0.0, 0])
			st["jobs_by"][b["id"]] = [entry[0] + b["staff"], entry[1] + w]
	st["labor"] = labor
	st["jobs"] = jobs
	st["unemployed"] = maxi(0, labor - jobs)


# ---------- production ----------

static func _production(sim, st: Dictionary, cap: Dictionary) -> void:
	var uids: Array = sim.buildings.keys()
	uids.sort()   # oldest first: raw producers usually feed workshops built later
	for u in uids:
		var b: Dictionary = sim.buildings[u]
		var def: Dictionary = sim.def_of(b)
		if def.get("type", "") != "producer":
			continue
		var produces: Dictionary = Defense.produces_for(sim, b, def)   # a Smithy may forge weapons
		var consumes: Dictionary = def.get("consumes", {})
		var rate: float = sim.staff_ratio(b)
		var mult: float = Seasons.output_mult(sim, b, sim.month)   # harvest season, flood, drought
		var short := roundi(sim.workers_of(b) - float(b.get("staff", 0.0)))
		var status := "Working" if rate >= 0.999 else "Short %d workers" % short
		if not b["connected"]:
			status = "No road access"
		elif rate <= 0.0:
			status = "Idle: no workers"
		else:
			for g in consumes:
				var need := float(consumes[g])
				var have: float = sim.stock.get(g, 0.0)
				if need > 0.0 and have < need * rate:
					rate = have / need
					var gname := GameData.good_name(g).to_lower()
					status = ("Idle: no %s in storage" % gname) if rate <= 0.0 else ("Slowed: not enough %s" % gname)
			for g in produces:
				var amount := float(produces[g]) * mult
				var space: float = cap.get(g, 0.0) - sim.stock.get(g, 0.0)
				if amount > 0.0 and space < amount * rate:
					rate = maxf(0.0, space / amount)
					status = "Storage full for %s - build a %s" % [GameData.good_name(g).to_lower(), "Granary" if g == "food" else "Warehouse"]
		if rate > 0.0:
			for g in consumes:
				var used := float(consumes[g]) * rate
				sim.stock[g] -= used
				st["used"][g] += used
				_add2(st["used_by"], g, b["id"], used)
			for g in produces:
				var made := float(produces[g]) * mult * rate
				sim.stock[g] += made
				st["made"][g] += made
				_add2(st["made_by"], g, b["id"], made)
		if b["connected"] and rate > 0.0 and mult <= 0.001 and status.begins_with("Working"):
			status = "Working - nothing to harvest this month"
		elif status.begins_with("Working") and Defense.makes_weapons(sim, b):
			status += " - forging weapons for the garrison"
		b["making"] = produces.keys()
		b["output"] = rate * mult
		b["season_mult"] = mult
		b["status"] = status


# ---------- trade ----------

static func _trade_capacity(sim) -> float:
	var total := 0.0
	for b in sim.buildings.values():
		if sim.type_of(b) == "trade":
			total += float(sim.def_of(b).get("trade_capacity", 0)) * sim.staff_ratio(b)
	return total


## Import: buy until the store holds the "keep" amount.
static func _imports(sim, st: Dictionary, cap: Dictionary, capacity: float) -> float:
	for g in GameData.goods_order:
		var t: Dictionary = sim.trade[g]
		var price := float(GameData.goods[g].get("buy_price", 0)) * float(sim.mods.get("buy_mult", 1.0))
		if t["mode"] != "import" or price <= 0.0 or capacity < 1.0:
			continue
		var amount: float = minf(t["keep"] - sim.stock[g], cap[g] - sim.stock[g])
		amount = floorf(minf(minf(amount, capacity), maxf(sim.funds, 0.0) / price))
		if amount <= 0.0:
			continue
		sim.stock[g] += amount
		sim.funds -= amount * price
		st["trade_out"] += amount * price
		_add(st["cost_by"], "import:" + g, amount * price)
		st["traded"][g] += amount
		capacity -= amount
	return capacity


## Export: sell everything above the "keep" amount.
static func _exports(sim, st: Dictionary, capacity: float) -> void:
	for g in GameData.goods_order:
		var t: Dictionary = sim.trade[g]
		var price := float(GameData.goods[g].get("sell_price", 0)) * float(sim.mods.get("sell_mult", 1.0))
		if t["mode"] != "export" or price <= 0.0 or capacity < 1.0:
			continue
		var amount := floorf(minf(sim.stock[g] - t["keep"], capacity))
		if amount <= 0.0:
			continue
		sim.stock[g] -= amount
		sim.funds += amount * price
		st["trade_in"] += amount * price
		_add(st["income_by"], "export:" + g, amount * price)
		st["traded"][g] -= amount
		capacity -= amount


# ---------- houses ----------

## A house only consumes goods that its current or next tier needs.
static func _house_wants(h: Dictionary, good: String) -> bool:
	var tiers := GameData.housing_tiers
	for i in [h["tier"], h["tier"] + 1]:
		if i < tiers.size() and tiers[i].get("needs", []).has(good):
			return true
	return false


static func _supply_houses(sim, st: Dictionary, houses: Array) -> void:
	var covered := {}  # service ("water", "entertainment", ...) -> {house uid: true}
	var access := {}   # house uid -> {good: true}
	for b in sim.buildings.values():
		var def: Dictionary = sim.def_of(b)
		var service: String = def.get("service", "")
		if service == "market":
			for u in sim.houses_served_by(b):
				if not access.has(u):
					access[u] = {}
				for g in def.get("distributes", []):
					access[u][g] = true
		elif service != "":
			if not covered.has(service):
				covered[service] = {}
			covered[service].merge(sim.houses_served_by(b))
	for h in houses:
		for service in GameData.services:
			h[service] = covered.get(service, {}).has(h["uid"])
		var here: Dictionary = access.get(h["uid"], {})
		h["market"] = here.keys()   # goods a market can bring here (for the advisor)
		for g in GameData.goods_order:
			var per: float = Seasons.per_resident(g, sim.month)
			if per <= 0.0:
				if Seasons.is_seasonal(g):
					h[g] = true   # not needed in this season (e.g. firewood in summer)
				continue
			h[g] = false
			if h["pop"] <= 0 or not here.has(g) or not _house_wants(h, g):
				continue
			var need: float = h["pop"] * per
			if sim.stock[g] >= need:
				sim.stock[g] -= need
				st["used"][g] += need
				_add2(st["used_by"], g, "house", need)
				h[g] = true


static func _best_tier(h: Dictionary) -> int:
	var tiers := GameData.housing_tiers
	for i in range(tiers.size() - 1, -1, -1):
		var ok := true
		for need in tiers[i].get("needs", []):
			if not h.get(need, false):
				ok = false
				break
		if ok:
			return i
	return 0


static func _grow_houses(sim, st: Dictionary, houses: Array) -> void:
	var econ := GameData.economy
	var labor: int = st["labor"]
	st["immigration_blocked"] = sim.population >= int(econ.get("unemployment_grace_pop", 40)) \
		and labor > 0 and float(st["unemployed"]) / labor > float(econ.get("max_unemployment", 0.35))
	var blocked: bool = st["immigration_blocked"] or sim.mods.get("block_immigration", false)
	var unrest := int(sim.mods.get("extra_emigration", 0))   # unhappy Plebs leave
	var total := 0
	for h in houses:
		var tiles: int = h["w"] * h["h"]   # people move per tile of housing, so big plots fill as fast
		var target := _best_tier(h)
		if target > h["tier"]:
			h["tier"] += 1          # grow one step per month
		elif target < h["tier"]:
			h["tier"] = target      # decline immediately
		var cap: int = sim.house_capacity(h)
		if not h["connected"]:
			h["pop"] = maxi(0, h["pop"] - int(econ.get("emigration_per_month", 1)) * tiles)
		elif h["pop"] > cap:
			h["pop"] = cap
		elif h["pop"] < cap and not blocked:
			h["pop"] = mini(cap, h["pop"] + int(econ.get("immigration_per_month", 2)) * tiles)
		if unrest > 0:
			h["pop"] = maxi(0, h["pop"] - unrest * tiles)
		total += h["pop"]
	sim.population = total


# ---------- budget ----------

static func _budget(sim, st: Dictionary) -> void:
	var tax: float = sim.population * float(GameData.econ("tax_per_resident", 0.4)) * float(sim.mods.get("tax_mult", 1.0))
	var upkeep := 0.0
	for b in sim.buildings.values():
		var u := float(sim.def_of(b).get("upkeep", 0))
		upkeep += u
		if u > 0.0:
			_add(st["cost_by"], "upkeep:" + b["id"], u)
	_add(st["income_by"], "tax", tax)
	sim.funds += tax - upkeep
	st["tax"] = roundi(tax)
	st["upkeep"] = roundi(upkeep)
	st["income"] = roundi(tax + st["trade_in"])
	st["expense"] = roundi(upkeep + st["trade_out"] + float(st.get("garrison_pay", 0.0)))
