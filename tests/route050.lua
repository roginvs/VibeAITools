dofile("tests/mock.lua")
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL " .. msg) end
end
local function has(s, part) return type(s) == "string" and s:find(part, 1, true) ~= nil end

MOCK.skills = { { name = "Ювелирное дело", rank = 374, max = 450 } }
MOCK.bags = { [0] = {} }
MOCK.prices = {}
MOCK.load()
local VP = VibeProf
local prof = VP.professions.jc
local db = VP.InitDB()
local known = {}
for spell in pairs(prof.recipes) do known[spell] = true end
db.recipes.jc = known
db.recipesScanned = { jc = true }

local function refresh(skill, max)
  MOCK.skills[1].rank = skill
  MOCK.skills[1].max = max or 450
  VP.Refresh()
end
local function tip() return table.concat(VP.Tooltip.Build(VP.decision, VP.plan), "\n") end
local function win()
  VP.UI.ShowWindow()
  VP.UI.UpdateWindow(VP.decision, VP.plan)
  return VP.UI.window.fullText or ""
end

check(prof.target == 450, "target is 450")
local last = prof.steps[1].from
for i, st in ipairs(prof.steps) do
  if i > 1 then check(st.from == last, "continuous route at " .. st.id) end
  last = st.to
end
check(last == 450, "route ends at 450")

local products, protected = {}, { [36923] = true, [42225] = true, [42154] = true, [42142] = true,
  [42306] = true, [20970] = true, [41596] = true, [20815] = true }
for _, st in ipairs(prof.steps) do
  if st.from >= 375 then
    for _, o in ipairs(st.options) do
      for _, part in ipairs(o.parts) do
        local r = prof.recipes[part[1]]
        check(r and r.source == "trainer" and not r.design, st.id .. ": trainer recipe " .. part[1])
        check(r.colours[1] <= st.from and r.colours[4] >= part[2], st.id .. ": skill range " .. r.name)
        products[r.item] = true
        for _, rg in ipairs(r.reagents) do protected[rg[1]] = true end
        for id in pairs({ [r.item] = true }) do end
        db.choices = { jc = { [st.id] = o.id } }
        MOCK.bags = { [0] = {} }
        local plan = VP.Planner.Build("jc")
        refresh(st.from, 450)
        plan = VP.plan
        check(plan.current and plan.current.step.id == st.id, "step at " .. st.from)
        check(plan.current.option.id == o.id, "selected option " .. o.id)
        for _, rg in ipairs(r.reagents) do
          local want = rg[2] * plan.current.crafts
          if rg[1] == 36923 then
            check((plan.buyNow[rg[1]] or 0) == want, "Chalcedony reserve included")
          else
            check((plan.buyNow[rg[1]] or 0) == want, st.id .. " " .. r.name .. ": buy " .. tostring(plan.buyNow[rg[1]]) .. " expected " .. want)
          end
        end
      end
    end
  end
end
db.choices = { jc = {} }

-- Unknown recipe at 390 points to the trainer.
db.recipes.jc[53947] = nil
MOCK.known = {}
db.choices = { jc = { nr390 = "n36918" } }
ClassTrainerFrame = MOCK.newRegion("frame", "ClassTrainerFrame")
ClassTrainerFrame:Show()
MOCK.trainer = { { name = prof.recipes[53947].name, category = "available", sub = "" } }
refresh(390)
check(has(VP.UI.Instruction(VP.decision, VP.plan), "Яркий алый рубин"), "train new recipe: " .. tostring(VP.UI.Instruction(VP.decision, VP.plan)))
ClassTrainerFrame:Hide()
MOCK.trainer = {}
db.recipes.jc[53947] = true
db.choices = { jc = {} }

-- Cheapest raw gem when none is owned.
AUCTIONATOR_PRICE_DATABASE = { ["WoW Circle 3.3.5a x1_Alliance"] = {} }
for _, st in ipairs(prof.steps) do
  if st.from >= 375 then
    for _, o in ipairs(st.options) do
      for _, rg in ipairs(prof.recipes[o.parts[1][1]].reagents) do
        AUCTIONATOR_PRICE_DATABASE["WoW Circle 3.3.5a x1_Alliance"][prof.items[rg[1]]] = 100000
      end
    end
  end
end
AUCTIONATOR_PRICE_DATABASE["WoW Circle 3.3.5a x1_Alliance"]["Небесный сапфир"] = 10000
MOCK.bags = { [0] = {} }
refresh(390)
check(VP.plan.current.parts[1].spell == 53953, "cheapest gem chosen at 390")
MOCK.bags = { [0] = { { id = 36933, count = 5 } } }
refresh(390)
check(VP.plan.current.parts[1].spell == 54007, "owned gem preferred at 390")

-- Rank cap at 375.
MOCK.bags = { [0] = {} }
refresh(375, 375)
check(VP.plan.rankNeeded and VP.plan.rankNeeded.name == "Великий мастер", "Grand Master rank needed at skill cap 375")

-- Milestone only once.
db.milestones = nil
refresh(374)
check(not has(tip(), "Цель 375 достигнута"), "no milestone before 375")
refresh(375)
check(VP.UI.hint and has(VP.UI.hint.text:GetText(), "Цель 375 достигнута"), "on-screen milestone at 375")
check(VP.plan.state == "level" and VP.plan.current.step.id == "nr375", "continue after 375")
VP.UI.ShowHint("другая подсказка")
refresh(376)
check(VP.UI.hint.text:GetText() == "другая подсказка", "milestone not repeated")
for _, skill in ipairs({ 375, 400, 449, 450 }) do
  refresh(skill)
  check(has(tip(), "Цель 375 достигнута"), "tooltip milestone at " .. skill)
  check(has(win(), "Цель 375 достигнута"), "window milestone at " .. skill)
end

MOCK.load()
VP = VibeProf
prof = VP.professions.jc
db = VP.InitDB()
refresh(400)
check(db.milestones and db.milestones["jc:375"], "milestone survives reload")
check(not (VP.UI.hint and has(VP.UI.hint.text:GetText(), "Цель 375 достигнута")), "no repeated milestone after reload")

refresh(450)
check(VP.plan.state == "done", "done at 450")
check(next(VP.plan.buyNow) == nil and next(VP.plan.buyTotal) == nil, "nothing to buy at 450")
check(has(tip(), "Ювелирное дело прокачано до 450"), "tooltip finished at 450")
check(has(win(), "Ювелирное дело прокачано до 450"), "window finished at 450")
check(has(VP.UI.Instruction(VP.decision, VP.plan), "Ювелирное дело прокачано до 450"), "instruction finished at 450")

-- Selling and protection.
MOCK.bags = { [0] = {} }
for id in pairs(products) do MOCK.prices[id] = 10000; table.insert(MOCK.bags[0], { id = id, count = 1 }) end
for id in pairs(protected) do MOCK.prices[id] = 10000; table.insert(MOCK.bags[0], { id = id, count = 1 }) end
for _, id in pairs({ 20816, 20817, 20963, 21752 }) do
  MOCK.prices[id] = 10000; table.insert(MOCK.bags[0], { id = id, count = 1 }); protected[id] = true
end
for _, skill in ipairs({ 375, 420, 450 }) do
  refresh(skill)
  local list = VP.Sell.BuildList(VP.plan)
  local ids = {}
  for _, e in ipairs(list) do ids[e.id] = true end
  for id in pairs(products) do check(ids[id], "product sellable at " .. skill .. ": " .. id .. " " .. tostring(prof.items[id])) end
  for id in pairs(protected) do check(not ids[id], "protected at " .. skill .. ": " .. id .. " " .. tostring(prof.items[id])) end
end

-- Mithril is no longer needed after 225.
refresh(375)
check((VP.plan.buyTotal[3860] or 0) == 0, "no mithril after 375")

print(string.format("%d checks, %d failures", checks, fails))
if fails > 0 then os.exit(1) end
