-- VibeAITools - Enchanting leveling mode ("Наложение чар" tab)
-- Builds a plan, decides the next action and performs enchanting-specific clicks.

local VP = _G.VibeProf
local preferOrange -- 0.13.12, defined below EN.Build
local EN = {}
VP.Enchant = EN

local function db() return VP.InitDB() end
local function n(t, id) return tonumber(t and t[id]) or 0 end

function EN.On()
  return VP.Modes and VP.Modes.Current() == "ench"
end

function EN.Prof() return VP.professions.ench end

function EN.Name(id)
  local live = VP.Safe(GetItemInfo, id)
  if type(live) == "string" and live ~= "" then return live end
  return EN.Prof().items[id] or ("item:" .. tostring(id))
end

function EN.InForm()
  local f = VP.Safe(GetShapeshiftForm)
  return (tonumber(f) or 0) > 0
end

local function countOwned(plan, id)
  return n(plan.bags, id) + n(plan.bank, id) + n(plan.mail, id) + n(plan.transit, id)
end
EN.CountOwned = countOwned

function EN.Knows(spell)
  local prof = EN.Prof()
  local r = prof.recipes[spell]
  if r and r.source == "auto" then return true end
  if VP.Safe(IsSpellKnown, spell) then return true end
  local d = db()
  if d.recipes and d.recipes.ench and d.recipes.ench[spell] then return true end
  if VP.Earn and VP.Earn.VibeExportKnows and VP.Earn.VibeExportKnows(prof, spell) then return true end
  return false
end

-- Expected skill gain per craft from colour thresholds.
local function gain(recipe, skill)
  local c = recipe.colors
  if skill < c[2] then return 1 end
  if skill < c[3] then return 0.5 end
  if skill < c[4] then return 0.25 end
  return 0
end

-- Expected crafts to advance from fromSkill to toSkill using recipe colour thresholds.
local function craftsToReach(recipe, fromSkill, toSkill)
  if not recipe or fromSkill >= toSkill then return 0, fromSkill end
  local s = fromSkill
  local count = 0
  local guard = 0
  while s < toSkill and guard < 2000 do
    guard = guard + 1
    local g = gain(recipe, math.floor(s + 1e-6))
    if g <= 0 then break end
    s = s + g
    count = count + 1
  end
  return count, s
end
EN.CraftsToReach = craftsToReach

local function isRodStep(prof, step)
  if step and step.kind == "craft" and step.item and prof and prof.rods then
    for i, r in ipairs(prof.rods) do
      if r.item == step.item then return true, i end
    end
  end
  return false, 0
end

local function rodTierOwned(plan)
  local prof = EN.Prof()
  local best = 0
  for i, r in ipairs(prof.rods) do
    if n(plan.bags, r.item) > 0 or n(plan.bank, r.item) > 0 then best = i end
  end
  return best
end

local function vellumFor(step)
  local prof = EN.Prof()
  return prof.vellum[step.slot or "armor"][step.req or 0]
end
EN.VellumFor = vellumFor

local function usesScrolls(step, spell)
  if not step or step.kind ~= "enchant" then return false end
  if not EN.OwnGearOn or not EN.OwnGearOn() then return true end
  if EN.OwnTarget and EN.OwnTarget(spell) then return false end
  return true
end

local function isYieldMat(prof, id)
  if not prof or not prof.yields or not id then return false end
  for _, y in ipairs(prof.yields) do
    if y.dust == id or y.extra == id then return true end
  end
  return false
end

function EN.Build()
  local prof = EN.Prof()
  local base = VP.Planner.InventoryPlan()
  local plan = { prof = prof, bags = base.bags or {}, bank = base.bank or {}, owned = {}, mail = base.mail or {},
    transit = base.transit or {}, buyNow = {}, enchMode = true, state = "level" }
  for id, c in pairs(plan.bags) do plan.owned[id] = (plan.owned[id] or 0) + c end
  for id, c in pairs(plan.bank) do plan.owned[id] = (plan.owned[id] or 0) + c end
  local learned, skill, maxRank = VP.Planner.GetSkill(prof)
  plan.learned, plan.skill, plan.maxRank = learned, skill, maxRank
  if not learned then plan.state = "learn"; return plan end
  if skill >= prof.target then plan.state = "done"; return plan end

  local step, stepIdx
  for i, s in ipairs(prof.steps) do
    if skill >= s.from and skill < s.to then step, stepIdx = s, i; break end
  end
  if not step then stepIdx = #prof.steps; step = prof.steps[stepIdx] end
  plan.step = step
  local spell = step.spell
  if step.alt and not EN.Knows(spell) and EN.Knows(step.alt) then spell = step.alt end
  plan.spell = spell
  plan.recipe = prof.recipes[spell]
  plan.gain = gain(plan.recipe, skill)

  -- Cap the segment at the current rank limit (trainer needed beyond maxRank).
  local segLimit = (maxRank and maxRank > skill) and math.min(prof.target, maxRank) or prof.target
  local curTo = math.min(step.to, segLimit)
  local curRod = isRodStep(prof, step)
  local curCrafts = 1
  if not curRod then
    local c = craftsToReach(plan.recipe, skill, math.max(skill + 1, curTo))
    curCrafts = math.max(1, c)
  end
  plan.crafts = curCrafts

  -- 0.13.8: sum reagents (and vellum when using scrolls) over the whole upcoming route
  -- segment until the next recipe/trainer/rod boundary, minus bags/bank/mail/transit,
  -- and cap by current gold when reference prices are known.
  local simSkill = skill
  local simRod = rodTierOwned(plan)
  local segment, gross, vellumGross, order, seen = {}, {}, {}, {}, {}
  local function track(id)
    if id and not seen[id] then seen[id] = true; order[#order + 1] = id end
  end

  for i = stepIdx, #prof.steps do
    local s = prof.steps[i]
    if simSkill >= segLimit then break end
    local sSpell = s.spell
    if s.alt and not EN.Knows(sSpell) and EN.Knows(s.alt) then sSpell = s.alt end
    local sRecipe = prof.recipes[sSpell]
    if not sRecipe then break end
    if i > stepIdx then
      if not EN.Knows(sSpell) then break end
      if (s.rod or 0) > simRod then break end
      if s.from > simSkill then break end
    end
    local sTo = math.min(s.to, segLimit)
    if sTo <= simSkill then break end
    local rod, rodTier = isRodStep(prof, s)
    local c = rod and 1 or craftsToReach(sRecipe, simSkill, sTo)
    if c <= 0 then break end
    for _, rg in ipairs(sRecipe.reagents) do
      gross[rg[1]] = (gross[rg[1]] or 0) + rg[2] * c
      track(rg[1])
    end
    if usesScrolls(s, sSpell) then
      local v = vellumFor(s)
      if v then
        vellumGross[v] = (vellumGross[v] or 0) + c
        track(v)
      end
    end
    if rod and rodTier > simRod then simRod = rodTier end
    segment[#segment + 1] = { step = s, spell = sSpell, recipe = sRecipe, crafts = c, from = simSkill, to = sTo }
    simSkill = sTo
    if i == stepIdx and not EN.Knows(sSpell) then break end
  end

  plan.segment = segment
  plan.segmentTo = simSkill
  plan.gross = gross
  plan.vellumGross = vellumGross
  plan.needOrder = order

  local needFull, need = {}, {}
  for _, id in ipairs(order) do
    local total = (gross[id] or 0) + (vellumGross[id] or 0)
    local miss = total - countOwned(plan, id)
    if miss > 0 then needFull[id] = miss end
  end

  local money = GetMoney and tonumber(GetMoney()) or nil
  if money and money >= 0 then
    local budget = money
    for _, id in ipairs(order) do
      local miss = needFull[id]
      if miss and miss > 0 then
        local unit = VP.Prices and VP.Prices.ByID and VP.Prices.ByID(prof, id)
        if (not unit or unit <= 0) and VP.Auction and VP.Auction.Reference then
          unit = VP.Auction.Reference(prof, id)
        end
        if unit and unit > 0 then
          local afford = math.floor(budget / unit)
          local take = math.min(miss, afford)
          if take < miss then plan.goldCapped = true end
          if take > 0 then
            need[id] = take
            budget = budget - take * unit
          end
        else
          need[id] = miss
        end
      end
    end
  else
    for id, miss in pairs(needFull) do need[id] = miss end
  end

  plan.needFull = needFull
  plan.need = need
  preferOrange(plan)
  if EN.PlanScrollBatch then EN.PlanScrollBatch(plan) end
  if EN.ApplyShoppingSteps then EN.ApplyShoppingSteps(plan) end
  return plan
end


-- Закупка на выбранное число шагов не зависит от числа крафтов в партии
-- заработка. Текущий рецепт (включая оранжевую замену) остаётся неизменным.
function EN.ApplyShoppingSteps(plan)
  local target = VP.Planner.ShoppingTarget(plan.prof, plan.skill)
  if not target or plan.state ~= "level" or not plan.step then return end
  local prof, skill = plan.prof, plan.skill
  local gross, vellumGross, segment, order, seen = {}, {}, {}, {}, {}
  local stageGross = {}
  local function add(id, count, vellum)
    local t = vellum and vellumGross or gross
    t[id] = (t[id] or 0) + count
    stageGross[id] = (stageGross[id] or 0) + count
    if not seen[id] then seen[id] = true; order[#order + 1] = id end
  end
  local first = true
  for _, step in ipairs(prof.steps) do
    if step.to > skill and step.from < target then
      stageGross = {}
      local spell = first and plan.spell or step.spell
      if not first and step.alt and not EN.Knows(spell) and EN.Knows(step.alt) then spell = step.alt end
      -- preferOrange can construct a scroll recipe outside prof.recipes.
      local recipe = first and plan.recipe or prof.recipes[spell]
      local activeStep = first and plan.step or step
      local from, to = math.max(skill, step.from), math.min(step.to, target)
      local rod = isRodStep(prof, activeStep)
      local scrollBatch = first and recipe.altScroll
      local count = rod and 1 or (scrollBatch and plan.crafts) or craftsToReach(recipe, from, to)
      if rod and n(plan.owned, activeStep.item) > 0 then count = 0 end
      -- При временном оранжевом рецепте закупаем его текущую партию;
      -- остаток шага считаем по основному рецепту, если замена сереет раньше.
      -- Extra scroll colours are synthetic tooltip data, not a batch limit.
      local reached = scrollBatch and to or (recipe.colors and recipe.colors[4] or to)
      if first and reached < to then
        local base = prof.recipes[step.spell]
        local rest = craftsToReach(base, math.max(from, reached), to)
        for _, rg in ipairs(base.reagents) do add(rg[1], rg[2] * rest) end
        if usesScrolls(step, step.spell) then local v = vellumFor(step); if v then add(v, rest, true) end end
      end
      for _, rg in ipairs(recipe.reagents) do add(rg[1], rg[2] * count) end
      if usesScrolls(activeStep, spell) then local v = vellumFor(activeStep); if v then add(v, count, true) end end
      segment[#segment + 1] = { step = activeStep, spell = spell, recipe = recipe, crafts = count,
        from = from, to = to, gross = stageGross }
      first = false
    end
  end
  local need, stock = {}, {}
  for _, id in ipairs(order) do
    stock[id] = countOwned(plan, id)
    local missing = (gross[id] or 0) + (vellumGross[id] or 0) - stock[id]
    if missing > 0 then need[id] = missing end
  end
  plan.gross, plan.vellumGross = gross, vellumGross
  plan.segment, plan.segmentTo = segment, target
  plan.need, plan.needFull, plan.needOrder = need, need, order
  plan.shoppingStages = segment
  plan.shopNeed = VP.Shopping.StepNeeds(segment, "gross", need, stock)
  plan.goldCapped = nil
  plan.shoppingTarget = target
end

-- 0.13.12: leveling prefers an available orange recipe over a yellow route step.
-- Colours of recipes outside the route come from the open enchanting window or the
-- export snapshot, stored together with the skill at that moment (db.enchColours).
local TRADE_COLOUR = { optimal = "orange", medium = "medium", easy = "easy", trivial = "trivial" }

local function recordColours(prof, skill)
  local d = db()
  local store = d.enchColours
  if type(store) ~= "table" then store = {}; d.enchColours = store end
  if TradeSkillFrame and TradeSkillFrame.IsShown and TradeSkillFrame:IsShown() and not VP.Safe(IsTradeSkillLinked) then
    local line = VP.Safe(GetTradeSkillLine)
    if line and prof.skillNames and prof.skillNames[line] then
      for i = 1, (tonumber((VP.Safe(GetNumTradeSkills))) or 0) do
        local _, kind = VP.Safe(GetTradeSkillInfo, i)
        if kind and kind ~= "header" and kind ~= "subheader" then
          local link = VP.Safe(GetTradeSkillRecipeLink, i)
          local spell = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
          if spell and TRADE_COLOUR[kind] then store[spell] = { c = TRADE_COLOUR[kind], s = skill } end
        end
      end
    end
  end
  local ext = VibeAIToolsExportDB
  if type(ext) == "table" and type(ext.recipes) == "table" then
    for name in pairs(prof.skillNames or {}) do
      local e = ext.recipes[name]
      if type(e) == "table" and type(e.recipes) == "table" and tonumber(e.rank) == skill then
        for _, r in ipairs(e.recipes) do
          local sid = type(r) == "table" and tonumber(r.spellID) or nil
          if sid and TRADE_COLOUR[r.difficulty] and not (store[sid] and store[sid].s == skill) then
            store[sid] = { c = TRADE_COLOUR[r.difficulty], s = skill }
          end
        end
      end
    end
  end
end

local function colourOf(prof, spell, skill)
  local live = VP.Planner.LiveColour and VP.Planner.LiveColour(prof, spell)
  if live then return live end
  local r = prof.recipes[spell]
  if r and r.colors then
    local c = r.colors
    if skill < c[2] then return "orange" end
    if skill < c[3] then return "medium" end
    if skill < c[4] then return "easy" end
    return "trivial"
  end
  local st = db().enchColours and db().enchColours[spell]
  if type(st) ~= "table" or type(st.s) ~= "number" then return nil end
  if st.s == skill then return st.c end
  -- Keep an orange alternative for the active scroll batch while the enchanting window is closed.
  local active = db().enchScrollBatch
  if st.c == "orange" and st.s < skill and type(active) == "table" and active.spell == spell and not active.done then
    return "orange"
  end
  -- Skill only grows: a recipe that was not orange cannot become orange later.
  if st.s < skill and st.c ~= "orange" then return st.c end
  return nil
end

local function knowsAny(prof, spell)
  if EN.Knows(spell) then return true end
  if VP.ScrollEarn and VP.ScrollEarn.Knows and VP.ScrollEarn.Knows(spell) then return true end
  local d = db()
  return (d.scrollKnown and d.scrollKnown[spell]) and true or false
end

local function altRecipe(prof, spell)
  if prof.recipes[spell] then return prof.recipes[spell] end
  local s = prof.scrolls and prof.scrolls[spell]
  if not s then return nil end
  local name = VP.Safe(GetSpellInfo, spell)
  local colors
  local st = db().enchColours and db().enchColours[spell]
  -- Synthetic thresholds are only used for tooltip colour text; refreshed every build.
  colors = { 0, 0, 0, 0 }
  return { name = type(name) == "string" and name or s.name, reagents = s.reagents, source = "scroll", colors = colors, altScroll = s }
end

-- Mats for one craft: owned (bags/bank/mail/transit) or buyable (not unavailable, affordable).
local function matsObtainable(plan, recipe)
  local money = GetMoney and tonumber((GetMoney())) or nil
  for _, rg in ipairs(recipe.reagents or {}) do
    local miss = rg[2] - countOwned(plan, rg[1])
    if miss > 0 then
      if VP.Auction and VP.Auction.IsUnavailable and VP.Auction.IsUnavailable(rg[1]) then return false end
      local unit = VP.Prices and VP.Prices.ByID and VP.Prices.ByID(plan.prof, rg[1])
      if (not unit or unit <= 0) and VP.Auction and VP.Auction.Reference then unit = VP.Auction.Reference(plan.prof, rg[1]) end
      if unit and unit > 0 and money and money < unit * miss then return false end
    end
  end
  return true
end

local function inBags(plan, recipe)
  for _, rg in ipairs(recipe.reagents or {}) do
    if n(plan.bags, rg[1]) < rg[2] then return false end
  end
  return true
end

local function routeStepFor(prof, spell)
  for _, s in ipairs(prof.steps) do if s.spell == spell or s.alt == spell then return s end end
  return nil
end

-- 0.13.19: an unavailable formula does not block the leveling route.
EN.Formulas = {}
do
  local F = EN.Formulas
  F.genitive = {
    ["Дальрия"] = "Дальрии",
    ["Митрин'дир"] = "Митрин'дира",
    ["Лорелея Песнь Зимы"] = "Лорелеи Песнь Зимы",
    ["Кийя"] = "Кийи",
    ["Мадам Рубина"] = "мадам Рубины",
    ["Водесиин"] = "Водесиина",
  }
  function F.now() return time and time() or 0 end
  function F.route(f)
    local prof = EN.Prof()
    for _, s in ipairs(prof and prof.steps or {}) do
      if s.formula == f then return s end
    end
  end
  function F.npc(f)
    local name = VP.Safe(UnitName, "npc")
    if type(name) == "string" and name ~= "" and name ~= "Unknown" then
      return name
    end
    local s = F.route(f)
    return s and s.where and (s.where:match("^(.-),") or s.where) or "торговец"
  end
  function F.saved(f)
    local t = db().enchFormulaSoldOut
    local x = type(t) == "table" and t[f] or nil
    if type(x) == "table" and tonumber(x.at) then return x end
  end
  function F.sold(f)
    local x = F.saved(f)
    if x and F.now() - x.at < 3600 then return x end
  end
  function F.mark(f)
    if not F.route(f) then return end
    local d = db()
    if type(d.enchFormulaSoldOut) ~= "table" then d.enchFormulaSoldOut = {} end
    d.enchFormulaSoldOut[f] = { id = f, npc = F.npc(f), at = F.now() }
  end
  function F.clear(f)
    if type(db().enchFormulaSoldOut) == "table" then db().enchFormulaSoldOut[f] = nil end
  end
  F.emptySeen, F.errors = {}, {}
  function F.inspect()
    local available = {}
    if not (VP.Sell and VP.Sell.IsOpen and VP.Sell.IsOpen()) then return available end
    for i = 1, tonumber((VP.Safe(GetMerchantNumItems))) or 0 do
      local id = VP.Inventory.ItemID(VP.Safe(GetMerchantItemLink, i))
      if id and F.route(id) then
        local _, _, price, _, stock, purchasable, _, extended = VP.Safe(GetMerchantItemInfo, i)
        if tonumber(stock) == 0 then
          if not F.emptySeen[id] then
            F.mark(id)
            F.emptySeen[id] = true
          end
        elseif tonumber(price) and tonumber(price) >= 0 and purchasable ~= false and purchasable ~= 0
          and (not extended or extended == 0) and not (F.errors[id] and F.sold(id)) then
          available[id] = price
          F.clear(id)
          F.emptySeen[id] = nil
        end
      end
    end
    return available
  end
  function F.recordAH(id, available)
    if not id or not F.route(id) then return end
    local d = db()
    if type(d.enchFormulaAH) ~= "table" then d.enchFormulaAH = {} end
    d.enchFormulaAH[id] = { available = available and true or false, at = F.now() }
  end
  function F.needed(plan)
    local f = plan.step and plan.step.formula
    if not f or EN.Knows(plan.spell) or countOwned(plan, f) > 0 then return false end
    if F.inspect()[f] then return false end
    local A = VP.Auction
    if A and A.IsUnavailable and A.IsUnavailable(f) then return true end
    local t = db().enchFormulaAH
    local x = type(t) == "table" and t[f] or nil
    if type(x) == "table" and x.available == true then return false end
    return true
  end
  function F.note(step)
    local f = step.formula
    local npc = step.where and (step.where:match("^(.-),") or step.where) or "торговец"
    local who = F.genitive[npc] or npc
    if F.sold(f) then
      return "формула " .. f .. " распродана — докупи позже у " .. who .. ", если появится"
    elseif F.saved(f) then
      return "формула " .. f .. " — можно по желанию проверить у " .. who .. ", не появилась ли она"
    end
    return "формула " .. f .. " — докупи позже у " .. who .. ", если появится"
  end
end

function preferOrange(plan)
  if plan.state ~= "level" or not plan.recipe or not plan.step then return end
  local prof, skill, step = plan.prof, plan.skill, plan.step
  recordColours(prof, skill)
  local fallback = EN.Formulas.needed(plan)
  if not fallback and gain(plan.recipe, skill) >= 1 then return end
  local rodHave = rodTierOwned(plan)
  local best, bestScore
  local seen = {}
  local function consider(spell)
    if seen[spell] or spell == plan.spell then return end
    seen[spell] = true
    local known = knowsAny(prof, spell)
    local trainable = false
    if fallback then
      known = EN.Knows(spell)
      local r = prof.recipes[spell]
      if not known and r and r.source == "trainer" and r.colors and r.colors[1] <= skill then
        trainable = true
        if VP.Craft.TrainerOpen() then
          for i = 1, tonumber((VP.Safe(GetNumTrainerServices))) or 0 do
            local name, _, category = VP.Safe(GetTrainerServiceInfo, i)
            if name == r.name then trainable = category == "available"; break end
          end
        end
      end
      -- Runed rods are tools; do not repeatedly consume them for leveling.
      for _, rd in ipairs(prof.rods) do
        if rd.spell == spell then return end
      end
    end
    if not known and not trainable then return end
    local colr = colourOf(prof, spell, skill)
    if colr ~= "orange" and not (fallback and colr == "medium") then return end
    local recipe = altRecipe(prof, spell)
    if not recipe or not recipe.reagents then return end
    local rs = routeStepFor(prof, spell)
    if fallback and rs and rs.spell ~= spell then
      rs = nil
      for _, s in ipairs(prof.steps) do
        if s.spell == spell then rs = s; break end
        if not rs and s.alt == spell then
          local copy = {}
          for k, v in pairs(s) do copy[k] = v end
          copy.spell, copy.alt = spell, nil
          rs = copy
        end
      end
    end
    local isEnch = (prof.enchantSpells or {})[spell] ~= nil
    local kind = rs and rs.kind or (isEnch and "enchant" or nil)
    if not kind or kind == "shatter" then return end
    local rod = rs and rs.rod or (step.rod or 0)
    if rod > 0 and rodHave < rod then return end
    if kind == "enchant" and not isEnch then return end
    if not matsObtainable(plan, recipe) then return end
    local score = (inBags(plan, recipe) and 2 or 0) + (rs and 1 or 0)
    if fallback then
      local reagents = {}
      for _, rg in ipairs(recipe.reagents) do reagents[#reagents + 1] = rg end
      local sc = (prof.scrolls or {})[spell]
      local target = rs or { kind = kind, slot = (sc and sc.kind) or "armor", req = (sc and sc.req) or 0 }
      if usesScrolls(target, spell) then
        local v = vellumFor(target)
        if v then reagents[#reagents + 1] = { v, 1 } end
      end
      if not matsObtainable(plan, { reagents = reagents }) then return end
      local cost = 0
      for _, rg in ipairs(reagents) do
        local miss = rg[2] - countOwned(plan, rg[1])
        if miss > 0 then
          local unit = VP.Prices and VP.Prices.ByID and VP.Prices.ByID(prof, rg[1])
          if (not unit or unit <= 0) and VP.Auction and VP.Auction.Reference then unit = VP.Auction.Reference(prof, rg[1]) end
          cost = cost + (tonumber(unit) or 0) * miss
        end
      end
      local money = GetMoney and tonumber((GetMoney())) or nil
      if money and cost > money then return end
      score = (colr == "orange" and 100 or 0) + (known and 10 or 0) + score
    end
    if not best or score > bestScore or (score == bestScore and spell < best.spell) then
      best, bestScore = { spell = spell, recipe = recipe, rs = rs, kind = kind, rod = rod }, score
    end
  end
  for spell in pairs(prof.recipes) do consider(spell) end
  for spell in pairs(prof.scrolls or {}) do consider(spell) end
  if not best then return end

  local newStep
  if fallback and best.rs then
    newStep = {}
    for k, v in pairs(best.rs) do newStep[k] = v end
    newStep.from, newStep.to = step.from, step.to
    newStep.formula, newStep.where, newStep.alt = nil, nil, nil
  elseif best.rs then
    newStep = best.rs
  else
    newStep = {}
    for k, v in pairs(step) do newStep[k] = v end
    newStep.spell, newStep.kind, newStep.rod = best.spell, best.kind, best.rod
    newStep.formula, newStep.alt = nil, nil
    if best.kind == "enchant" then
      local sc = (prof.scrolls or {})[best.spell]
      newStep.slot = (sc and sc.kind) or "armor"
      newStep.req = (sc and sc.req) or 0
    end
  end
  plan.routeStep, plan.routeSpell = step, plan.spell
  plan.step, plan.spell, plan.recipe = newStep, best.spell, best.recipe
  plan.gain = 1
  plan.orangeAlt = true
  if best.recipe.colors and best.recipe.colors[2] == 0 then
    best.recipe.colors = { 0, skill + 1, skill + 2, skill + 3 }
  end
  -- Full batch for the orange recipe: crafts until it turns yellow (or the rank cap), minus owned.
  local altCrafts = 1
  local c = best.recipe.colors
  if fallback then
    plan.formulaFallback = step
    local yellow = colourOf(prof, best.spell, skill) == "medium"
    plan.gain = yellow and 0.5 or 1
    local limit = math.min(step.to, (plan.maxRank and plan.maxRank > skill) and plan.maxRank or step.to)
    if best.recipe.altScroll then
      altCrafts = math.max(1, math.ceil((limit - skill) / (yellow and 0.5 or 1)))
    else
      local threshold = c and (yellow and c[3] or c[2])
      if threshold and threshold > skill then limit = math.min(limit, threshold) end
      altCrafts = math.max(1, craftsToReach(best.recipe, skill, math.max(skill + 1, limit)))
    end
  elseif best.recipe.altScroll then
    local route = plan.routeStep or step
    local limit = math.min(route.to or step.to, (plan.maxRank and plan.maxRank > skill) and plan.maxRank or (route.to or step.to))
    altCrafts = math.max(1, math.floor(limit - skill))
  elseif c and c[2] and c[2] > skill + 1 then
    local limit = math.min(c[2], (plan.maxRank and plan.maxRank > skill) and plan.maxRank or c[2], prof.target or c[2])
    altCrafts = math.max(1, math.floor(limit - skill))
  end
  plan.crafts = altCrafts
  local need, order = {}, {}
  for _, rg in ipairs(best.recipe.reagents) do
    local miss = rg[2] * altCrafts - countOwned(plan, rg[1])
    if miss > 0 then need[rg[1]] = miss; order[#order + 1] = rg[1] end
  end
  if best.kind == "enchant" and not (EN.OwnGearOn() and EN.OwnTarget(best.spell)) then
    local v = vellumFor(newStep)
    if v and countOwned(plan, v) < altCrafts then need[v] = altCrafts - countOwned(plan, v); order[#order + 1] = v end
  end
  plan.need, plan.needOrder = need, order
  if fallback then
    plan.gross, plan.vellumGross, plan.needFull = {}, {}, {}
    for _, rg in ipairs(best.recipe.reagents) do
      plan.gross[rg[1]] = (plan.gross[rg[1]] or 0) + rg[2] * altCrafts
    end
    if usesScrolls(newStep, best.spell) then
      local v = vellumFor(newStep)
      if v then plan.vellumGross[v] = altCrafts end
    end
    for id, miss in pairs(need) do plan.needFull[id] = miss end
    plan.segment = { { step = newStep, spell = best.spell, recipe = best.recipe, crafts = altCrafts,
      from = skill, to = step.to } }
  end
end
EN.PreferOrange = preferOrange

-- Never disenchant jewelcrafting items the jewelcrafting plan may still need,
-- enchanting rods, or items this character posted / queued for the auction house.
function EN.KeepFromDisenchant(id)
  local jc = VP.professions.jc
  if jc then
    if jc.items and jc.items[id] then return true end
    if jc.crafted and jc.crafted[id] then return true end
    if jc.reserve and jc.reserve[id] then return true end
    if VP.Sell and VP.Sell.Products and VP.Sell.Products(jc)[id] then return true end
    if VP.Sell and VP.Sell.Protected and VP.Sell.Protected(jc)[id] then return true end
  end
  local ench = VP.professions.ench
  if ench and ench.protectedItems and ench.protectedItems[id] then return true end
  local posted = VP.InitDB().ahPosted
  if type(posted) == "table" then
    for _, p in ipairs(posted) do if p.id == id then return true end end
  end
  if jc and VP.Planner and VP.Planner.Build and VP.Sell and VP.Sell.Surplus then
    local ok, ah, vendor = pcall(function()
      local jp = VP.Planner.Build("jc")
      return VP.Sell.Surplus(jp)
    end)
    if ok then
      for _, list in ipairs({ ah or {}, vendor or {} }) do
        for _, st in ipairs(list) do if st.id == id and (st.sell or 0) > 0 then return true end end
      end
    end
  end
  return false
end

-- Scrolls produced by enchanting vellums: recognised by name prefix.
local SCROLL_PREFIX = "Свиток чар"
function EN.ScrollStacks()
  local out = {}
  VP.Inventory.EachSlot(function(bag, slot, id, count, locked)
    local name = VP.Safe(GetItemInfo, id)
    if type(name) == "string" and name:sub(1, #SCROLL_PREFIX) == SCROLL_PREFIX then
      out[#out + 1] = { id = id, bag = bag, slot = slot, count = count, name = name, locked = locked and locked ~= 0 }
    end
  end)
  return out
end

-- Items safe to disenchant: unnecessary green/blue/epic weapons and armor in bags.
-- Equipped items, Outfitter sets, marked items, quest items and items with enchants or gems stay.
local function equippedIDs()
  local set = {}
  for slot = 1, 19 do
    local link = VP.Safe(GetInventoryItemLink, "player", slot)
    local id = VP.Inventory.ItemID(link)
    if id then set[id] = true end
  end
  return set
end

local function inOutfitter(link)
  local O = _G.Outfitter
  if type(O) ~= "table" or type(link) ~= "string" then return false end
  local ok, res = pcall(function()
    if O.ItemIsInOutfit then return O:ItemIsInOutfit(link) end
    return false
  end)
  return ok and res and true or false
end

function EN.YieldFor(ilvl)
  for _, y in ipairs(EN.Prof().yields) do
    if ilvl >= y.min and ilvl <= y.max then return y end
  end
  return nil
end

local DE_SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
  INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 },
  INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local function deSkill(ilvl, quality)
  if ilvl < 5 then return nil end
  if ilvl <= 20 then return 1 end
  if ilvl <= 60 then return 1 + 25 * math.floor((ilvl - 16) / 5) end
  if quality == 4 then
    if ilvl < 95 then return 225 end
    if ilvl < 200 then return 300 end
    return 375
  end
  if ilvl <= 99 then return 225 end
  if ilvl <= 120 then return 275 end
  if ilvl <= 129 then return 300 end
  if quality == 3 then return 325 end
  if ilvl <= 151 then return 325 end
  return 350
end

local RARE_DE = {
  { 25, 10978 }, { 30, 11084 }, { 35, 11138 }, { 40, 11139 }, { 45, 11177 },
  { 50, 11178 }, { 55, 14343 }, { 65, 14344 }, { 70, 22448 }, { 99, 22448 },
  { 129, 22449 }, { 165, 34053 }, { math.huge, 34052 },
}

local function deYield(ilvl, quality)
  if ilvl < 5 then return nil end
  if quality == 4 then
    if ilvl >= 200 then return { dust = 34057 } end
    if ilvl >= 105 then return { dust = 22450 } end
    if ilvl >= 95 and ilvl <= 104 then return { dust = 22449 } end
    if ilvl >= 56 then return { dust = 20725 } end
  end
  if quality == 3 or quality == 4 then
    for _, y in ipairs(RARE_DE) do if ilvl <= y[1] then return { dust = y[2] } end end
  end
  return EN.YieldFor(ilvl)
end

local function deQuestObjectives()
  local out = {}
  if not GetNumQuestLogEntries or not GetQuestLogLeaderBoard then return out end
  for i = 1, tonumber((VP.Safe(GetNumQuestLogEntries))) or 0 do
    local _, _, _, _, isHeader = VP.Safe(GetQuestLogTitle, i)
    if not isHeader then
      for j = 1, tonumber((VP.Safe(GetNumQuestLeaderBoards, i))) or 0 do
        local text, kind = VP.Safe(GetQuestLogLeaderBoard, j, i)
        if type(text) == "string" and kind == "item" then out[#out + 1] = text end
      end
    end
  end
  return out
end

local function deQuestItem(bag, slot, name, objectives)
  local lines = VP.SellRules and VP.SellRules.TooltipLines and VP.SellRules.TooltipLines(bag, slot) or {}
  for i, l in ipairs(lines) do
    if i > 1 then
      if (ITEM_BIND_QUEST and l == ITEM_BIND_QUEST) or (ITEM_STARTS_QUEST and l == ITEM_STARTS_QUEST)
        or l == "Предмет для задания" or l == "Quest Item" or l == "Quest"
        or l == "Задание" or l == "Задания" or l == "Квестовый предмет"
        or l:find("начинает выполнение задания", 1, true) or l:find("Начинает выполнение задания", 1, true)
        or l:find("начинает задание", 1, true) or l:find("This Item Begins a Quest", 1, true) then
        return true
      end
    end
  end
  if type(name) == "string" then
    for _, o in ipairs(objectives) do
      if o == name or o:sub(1, #name + 1) == name .. ":" then return true end
    end
  end
  return false
end

-- 0.13.15: enchanting rods (runed and unruned), profession tools and enchanter-crafted wands
-- (green, but flagged non-disenchantable) are never disenchanted.
local DE_NEVER = {
  [6217] = true, [6218] = true, [6338] = true, [6339] = true, [11128] = true, [11130] = true,
  [11144] = true, [11145] = true, [16206] = true, [16207] = true, [25843] = true, [22461] = true,
  [25844] = true, [22462] = true, [25845] = true, [22463] = true, [41741] = true, [44451] = true,
  [41745] = true, [44452] = true, [20815] = true,
  [11287] = true, [11288] = true, [11289] = true, [11290] = true, -- Lesser/Greater Magic/Mystic Wand
}
EN.DENever = DE_NEVER

-- Item ids that belong to a saved equipment set (Equipment Manager, 3.3.5).
local function equipmentSetIDs()
  local set = {}
  if not GetNumEquipmentSets or not GetEquipmentSetInfo or not GetEquipmentSetLocations then return set end
  for i = 1, tonumber((VP.Safe(GetNumEquipmentSets))) or 0 do
    local name = VP.Safe(GetEquipmentSetInfo, i)
    local locs = name and VP.Safe(GetEquipmentSetLocations, name)
    if type(locs) == "table" then
      for _, loc in pairs(locs) do
        loc = tonumber(loc)
        if loc and loc >= 0 then
          local equipped = loc % 2 == 1
          local rest = math.floor(loc / 2)
          local bank = rest % 2 == 1
          rest = math.floor(rest / 2)
          local bags = rest % 2 == 1
          rest = math.floor(rest / 2)
          local link
          if equipped then
            link = VP.Safe(GetInventoryItemLink, "player", rest)
          elseif bags and not bank then
            link = VP.Safe(GetContainerItemLink, rest % 32, math.floor(rest / 32))
          end
          local id = VP.Inventory.ItemID(link)
          if id then set[id] = true end
        end
      end
    end
  end
  return set
end

function EN.DisenchantCandidates(plan, wantID)
  if db().enchDEOff then return {} end
  local d = db()
  local bought = d.enchBought or {}
  local equipped = equippedIDs()
  local inSets = equipmentSetIDs()
  local blocked = type(d.deBlocked) == "table" and d.deBlocked or {}
  local learned, skill = VP.Planner.GetSkill(EN.Prof())
  if not learned then return {} end
  local level = tonumber((VP.Safe(UnitLevel, "player"))) or (plan and tonumber(plan.level)) or 80
  local out, keepCache = {}, {}
  local objectives
  VP.Inventory.EachSlot(function(bag, slot, id, count, locked, link)
    if locked and locked ~= 0 then return end
    local name, _, quality, ilvl, reqLevel, itype, _, _, equipLoc = VP.Safe(GetItemInfo, link or id)
    quality = tonumber(quality) or 0
    ilvl, reqLevel = tonumber(ilvl), tonumber(reqLevel)
    if quality < 2 or quality > 4 then return end -- white/grey never
    if DE_NEVER[id] or blocked[id] or blocked[tostring(id)] or inSets[id] then return end
    if VP.Bags and VP.Bags.IsEnchRod and VP.Bags.IsEnchRod(id) then return end
    if quality == 3 and d.enchDEBlueOff then return end
    if quality == 4 and (d.enchDEEpicOff or not reqLevel or reqLevel >= 80) then return end
    if itype ~= "Доспехи" and itype ~= "Оружие" and itype ~= "Armor" and itype ~= "Weapon" then return end
    if equipLoc == "INVTYPE_TABARD" or equipLoc == "INVTYPE_BAG" then return end
    if equipped[id] or not ilvl then return end
    local _, ench, g1, g2, g3, g4 = VP.Inventory.LinkParts(link)
    if (ench or 0) ~= 0 or (g1 or 0) ~= 0 or (g2 or 0) ~= 0 or (g3 or 0) ~= 0 or (g4 or 0) ~= 0 then return end
    if d.sellKeep and d.sellKeep[id] then return end
    if inOutfitter(link) then return end

    local reason
    if reqLevel and reqLevel < level then
      reason = reqLevel > 0 and ("уровень " .. reqLevel .. ", тебе не нужна") or ("уровень предмета " .. ilvl .. ", тебе не нужна")
    else
      local slots = DE_SLOTS[equipLoc] or {}
      local lowest
      for _, invSlot in ipairs(slots) do
        local eq = VP.Safe(GetInventoryItemLink, "player", invSlot)
        local eqLevel = eq and select(4, VP.Safe(GetItemInfo, eq))
        eqLevel = tonumber(eqLevel)
        if not eqLevel then lowest = nil; break end
        if not lowest or eqLevel < lowest then lowest = eqLevel end
      end
      if lowest and ilvl <= lowest then
        reason = "уровень предмета " .. ilvl .. ", надето " .. lowest .. ", тебе не нужна"
      elseif bought[id] and quality < 4 then
        reason = "куплено для распыления"
      end
    end
    if not reason then return end
    local requiredSkill = deSkill(ilvl, quality)
    if not requiredSkill or skill < requiredSkill then return end
    local y = deYield(ilvl, quality)
    if not y then return end
    if wantID and y.dust ~= wantID and y.extra ~= wantID then return end
    objectives = objectives or deQuestObjectives()
    if deQuestItem(bag, slot, name, objectives) then return end
    if keepCache[id] == nil then keepCache[id] = EN.KeepFromDisenchant(id) and true or false end
    if keepCache[id] then return end
    for _ = 1, count do
      out[#out + 1] = { id = id, bag = bag, slot = slot, link = link, yield = y, reason = reason, name = name,
        ilvl = ilvl, quality = quality }
    end
  end)
  return out
end

-- Mark every safe green/blue in bags as junk for disenchanting (button in the options window).
function EN.MarkJunk()
  local d = db()
  d.enchJunk = d.enchJunk or {}
  local equipped = equippedIDs()
  local marked = 0
  VP.Inventory.EachSlot(function(_, _, id, _, _, link)
    local _, _, quality, _, _, itype = VP.Safe(GetItemInfo, link or id)
    quality = tonumber(quality) or 0
    if (quality == 2 or quality == 3) and (itype == "Доспехи" or itype == "Оружие") and not equipped[id] and not d.enchJunk[id] then
      d.enchJunk[id] = true
      marked = marked + 1
    end
  end)
  return marked
end

local function firstMissing(plan)
  local need = plan.shopNeed or plan.need or {}
  local list = {}
  if type(plan.needOrder) == "table" and #plan.needOrder > 0 then
    local seen = {}
    for _, id in ipairs(plan.needOrder) do
      if (need[id] or 0) > 0 then list[#list + 1] = id; seen[id] = true end
    end
    local extra = {}
    for id, miss in pairs(need) do
      if miss > 0 and not seen[id] then extra[#extra + 1] = id end
    end
    table.sort(extra)
    for _, id in ipairs(extra) do list[#list + 1] = id end
  else
    for id, miss in pairs(need) do
      if miss > 0 then list[#list + 1] = id end
    end
    table.sort(list)
  end
  if #list == 0 then return nil, nil end
  local A = VP.Auction
  if A and A.IsOpen and A.IsOpen() and A.IsUnavailable then
    for _, id in ipairs(list) do
      if not A.IsUnavailable(id) then return id, need[id] end
    end
  end
  return list[1], need[list[1]]
end

-- Совместимый вход для старых вызовов; общая логика находится в Shopping.lua.
local function ahBuy(...) return VP.Shopping.AhBuy(...) end
EN.AhBuy = ahBuy

local function deDecision(c)
  local what = tostring(c.name or VP.Safe(GetItemInfo, c.link) or EN.Name(c.id))
  EN.lastDE = { id = c.id, name = what, ilvl = c.ilvl, quality = c.quality, bag = c.bag, slot = c.slot, at = GetTime and GetTime() or 0 }
  local sig = tostring(c.id) .. ":" .. tostring(c.bag) .. ":" .. tostring(c.slot)
  if VP.Debug and VP.Debug.Add and EN.loggedDE ~= sig then
    EN.loggedDE = sig
    VP.Debug.Add("DE кандидат: " .. what .. " (" .. tostring(c.id) .. ", ilvl " .. tostring(c.ilvl) .. ", q " .. tostring(c.quality) .. ")")
  end
  local text = "Главное: я распылю " .. what .. " x1: " .. (c.reason or "тебе не нужна")
  if not db().enchDEConfirmed then
    return { click = "enchdeconfirm", cand = c, label = text .. " (подтверди распыление)" }
  end
  return { click = "enchde", cand = c, secureTarget = c, label = text .. "" }
end

local function tradeOpen()
  return VP.Craft.TradeSkillOpen(EN.Prof())
end

local function trainerService(prof, wantName)
  if not VP.Craft.TrainerOpen() then return nil end
  local num = VP.Safe(GetNumTrainerServices) or 0
  for i = 1, num do
    local name, _, category = VP.Safe(GetTrainerServiceInfo, i)
    if category == "available" and name then
      if wantName == nil then
        for _, r in ipairs(prof.ranks) do if r.name == name then return i, name end end
        if prof.recipes then
          for _, r in pairs(prof.recipes) do if r.name == name then return i, name end end
        end
      elseif name == wantName then
        return i, name
      end
    end
  end
  return nil
end

local function main(text) return "Главное: " .. text end


-- 0.11.0: «Чарить свои вещи» ------------------------------------------------
-- Leveling enchants go onto the character's own equipped items instead of vellum.

function EN.OwnGearOn()
  return db().enchOwnGear ~= false
end

local SLOT_BY_INVTYPE = {
  [512] = { 9 },        -- wrists
  [65536] = { 15 },     -- cloak
  [1048608] = { 5 },    -- chest / robe
  [1024] = { 10 },      -- hands
  [256] = { 8 },        -- feet
  [2048] = { 11, 12 },  -- rings (enchanter-only)
}
local SLOT_NAMES = {
  [5] = "Нагрудник", [8] = "Обувь", [9] = "Наручи", [10] = "Перчатки",
  [11] = "Кольцо 1", [12] = "Кольцо 2", [15] = "Плащ", [16] = "Оружие", [17] = "Левая рука",
}
-- Weapon subclasses that weapon enchants with mask 189939 cannot take.
local NOT_WEAPON_SUB = {
  ["Лук"] = true, ["Огнестрельное"] = true, ["Жезл"] = true, ["Метательное"] = true,
  ["Арбалет"] = true, ["Удочка"] = true,
}

local function equipped(slot)
  local link = VP.Safe(GetInventoryItemLink, "player", slot)
  if type(link) ~= "string" then return nil end
  local id, ench = VP.Inventory.LinkParts(link)
  local name, _, _, _, _, _, sub, _, equipLoc = VP.Safe(GetItemInfo, link)
  return { slot = slot, link = link, id = id, ench = ench or 0, name = name or link, sub = sub, equipLoc = equipLoc }
end

-- Enchant ids produced by enchanting recipes this character knows.
function EN.KnownEnchantIDs()
  local set = {}
  for spell, info in pairs(EN.Prof().enchantSpells or {}) do
    if EN.Knows(spell) then set[info[1]] = true end
  end
  return set
end

EN.ownBlocked = EN.ownBlocked or {}

local function isTwoHandSpell(spell, subMask)
  if subMask == 1378 then return true end
  local prof = EN.Prof()
  local r = prof and prof.recipes and prof.recipes[spell]
  local sc = prof and prof.scrolls and prof.scrolls[spell]
  local name = (r and r.name) or (sc and sc.name) or VP.Safe(GetSpellInfo, spell)
  if type(name) == "string" and name:lower():find("двуручного оружия", 1, true) then return true end
  return false
end

local function fits(info, it, spell)
  if not it then return false end
  if spell and EN.ownBlocked[tostring(it.slot) .. ":" .. tostring(spell)] then return false end
  local class, subMask = info[2], info[3]
  if class == 2 then
    if it.slot ~= 16 and it.slot ~= 17 then return false end
    if it.equipLoc == "INVTYPE_SHIELD" or it.equipLoc == "INVTYPE_HOLDABLE" then return false end
    if it.slot == 17 and not (it.equipLoc == "INVTYPE_WEAPON" or it.equipLoc == "INVTYPE_WEAPONOFFHAND") then return false end
    if isTwoHandSpell(spell, subMask) then
      return it.slot == 16 and it.equipLoc == "INVTYPE_2HWEAPON"
    end
    if subMask == 1024 and it.sub ~= "Посох" then return false end
    if subMask == 189939 and it.sub and NOT_WEAPON_SUB[it.sub] then return false end
    if it.slot == 16 and it.equipLoc and it.equipLoc ~= "INVTYPE_WEAPON"
        and it.equipLoc ~= "INVTYPE_WEAPONMAINHAND" and it.equipLoc ~= "INVTYPE_2HWEAPON" then
      return false
    end
    return true
  end
  if class == 4 and subMask == 64 then
    return it.slot == 17 and it.equipLoc == "INVTYPE_SHIELD"
  end
  return true
end

-- Choose an equipped slot for the recipe.
-- Returns target or nil, reason.
-- target = { slot, slotName, item, ench, foreign, approved }
function EN.OwnTarget(spell)
  local info = (EN.Prof().enchantSpells or {})[spell]
  if not info then return nil, "для этого рецепта нет данных о слоте" end
  local slots
  if info[2] == 2 then slots = { 16, 17 }
  elseif info[2] == 4 and info[3] == 64 then slots = { 17 }
  else slots = SLOT_BY_INVTYPE[info[4]] end
  if not slots then return nil, "для этого рецепта нет подходящего слота" end
  local known = EN.KnownEnchantIDs()
  local candidates, foreign = {}, nil
  local anyEquipped = false
  for _, slot in ipairs(slots) do
    local it = equipped(slot)
    if it then
      anyEquipped = true
      if fits(info, it, spell) then
        local c = { slot = slot, slotName = SLOT_NAMES[slot] or ("слот " .. slot), item = it.name, link = it.link,
          ench = it.ench, newEnch = info[1] }
        if it.ench == 0 or known[it.ench] then
          candidates[#candidates + 1] = c
        else
          c.foreign = true
          foreign = foreign or c
        end
      end
    end
  end
  -- Prefer an empty slot, then one with an enchant this character can craft.
  table.sort(candidates, function(a, b)
    local ae, be = a.ench == 0, b.ench == 0
    if ae ~= be then return ae end
    return a.slot < b.slot
  end)
  if candidates[1] then return candidates[1] end
  if foreign then
    local key = foreign.link .. ">" .. tostring(spell)
    local d = db()
    if d.enchOwnDeclined and d.enchOwnDeclined[key] then
      return nil, "на " .. foreign.slotName .. " (" .. foreign.item .. ") стоят чары, которые ты сам сделать не можешь, и замена отклонена"
    end
    foreign.approved = d.enchOwnApproved and d.enchOwnApproved[key] or false
    foreign.key = key
    return foreign
  end
  if anyEquipped then return nil, "надетая вещь в этом слоте не подходит для рецепта" end
  return nil, "в подходящем слоте ничего не надето"
end

function EN.EnchantText(slot, ench)
  if not ench or ench == 0 then return "без чар" end
  if EN.tooltipText then
    local t = EN.tooltipText(slot)
    if t then return t end
  end
  if CreateFrame and UIParent then
    local tip = EN.scanTip
    if not tip then
      tip = CreateFrame("GameTooltip", "VibeAIToolsEnchantScanTip", nil, "GameTooltipTemplate")
      EN.scanTip = tip
    end
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    local ok = pcall(tip.SetInventoryItem, tip, "player", slot)
    if ok then
      for i = 2, (tip:NumLines() or 0) do
        local fs = _G["VibeAIToolsEnchantScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        local _, _, r, g, b = fs and fs.GetTextColor and fs:GetTextColor()
        if text and r and g and b and g > 0.9 and r < 0.2 and b < 0.2 then
          return text
        end
      end
    end
  end
  return "чары #" .. tostring(ench)
end

local function newEnchantText(spell)
  local info = (EN.Prof().enchantSpells or {})[spell]
  local r = EN.Prof().recipes[spell]
  return (r and r.name) or (VP.Safe(GetSpellInfo, spell)) or ("рецепт " .. tostring(spell))
end
EN.NewEnchantText = newEnchantText

-- Decision for the own-gear path. Returns decision or nil, fallbackReason.
function EN.OwnDecision(plan, main)
  local spell = plan.spell
  local t, why = EN.OwnTarget(spell)
  if not t then return nil, why end
  local what = t.slotName .. " (" .. t.item .. ") — " .. newEnchantText(spell)
  if t.foreign and not t.approved then
    return { click = "enchownask", spell = spell, target = t,
      label = main("Чарю: " .. what .. ". Там стоят чужие чары: " .. EN.EnchantText(t.slot, t.ench) .. ". ЛКМ: спросить, заменять ли") }
  end
  return { click = "enchown", spell = spell, target = t, invSlot = t.slot, secureSpell = VP.Safe(GetSpellInfo, spell) or plan.recipe.name,
    replace = t.ench ~= 0,
    label = main("я наложу чары: " .. what) }
end

function EN.AskReplace(t, spell)
  if not StaticPopupDialogs or not StaticPopup_Show then return false end
  if not StaticPopupDialogs["VIBEPROF_ENCH_REPLACE"] then
    StaticPopupDialogs["VIBEPROF_ENCH_REPLACE"] = {
      text = "%s",
      button1 = "Заменить",
      button2 = "Не заменять",
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      OnAccept = function(self)
        local req = EN.replaceRequest
        EN.replaceRequest = nil
        if not req then return end
        local d = db()
        d.enchOwnApproved = d.enchOwnApproved or {}
        d.enchOwnApproved[req.key] = true
        if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint("Замена разрешена: " .. req.slotName .. ". Нажми ЛКМ по VibeAITools, чтобы зачарить.") end
        VP.RequestUpdate()
      end,
      OnCancel = function(self, data, reason)
        local req = EN.replaceRequest
        EN.replaceRequest = nil
        if not req or reason ~= "clicked" then return end
        local d = db()
        d.enchOwnDeclined = d.enchOwnDeclined or {}
        d.enchOwnDeclined[req.key] = true
        if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint("Не заменяю чужие чары на " .. req.slotName .. ". Буду делать свиток.") end
        VP.RequestUpdate()
      end,
    }
  end
  EN.replaceRequest = t
  local text = "На " .. t.slotName .. " (" .. t.item .. ") стоят чары, которые ты сам сделать не можешь:\n"
    .. EN.EnchantText(t.slot, t.ench) .. "\n\nЗаменить их на:\n" .. newEnchantText(spell) .. "?"
  StaticPopup_Show("VIBEPROF_ENCH_REPLACE", text)
  return true
end

-- Auto-accept the game's replace confirmation only for our own safe replacement.
-- The secure click runs the macro BEFORE PostClick, so this flag must be set
-- when the button is armed (UI.UpdateSecure), not in EN.Perform afterwards.
EN.autoReplace = nil

function EN.ArmReplace(d)
  if d and d.click == "enchown" and d.target and d.spell then
    EN.lastOwn = { slot = d.target.slot, spell = d.spell, item = d.target.item, at = GetTime and GetTime() or 0 }
  end
  if d and d.click == "enchown" and d.replace then
    EN.autoReplace = { at = GetTime and GetTime() or 0 }
  else
    EN.autoReplace = nil
  end
end
if hooksecurefunc then
  hooksecurefunc("StaticPopup_Show", function(which)
    local ar = EN.autoReplace
    if which ~= "REPLACE_ENCHANT" or not ar then return end
    if GetTime and GetTime() - ar.at > 10 then EN.autoReplace = nil; return end
    EN.autoReplace = nil
    if ReplaceEnchant then ReplaceEnchant() end
    if StaticPopup_Hide then StaticPopup_Hide("REPLACE_ENCHANT") end
    if VP.Debug then VP.Debug.Add("ench own: replace confirmed automatically") end
  end)
end


-- 0.11.5: a cast needs every reagent in the bags right now. Bank, mail, transit and
-- other characters do not count.
local function bagsNow(id)
  local c = VP.Safe(GetItemCount, id, false)
  if type(c) == "number" then return c end
  return nil
end

function EN.BagShortage(plan, spell)
  local prof = EN.Prof()
  local recipe = prof and prof.recipes and prof.recipes[spell or plan.spell]
  if not recipe and plan.orangeAlt and (spell or plan.spell) == plan.spell then recipe = plan.recipe end
  if not recipe or not recipe.reagents then return nil end
  for _, rg in ipairs(recipe.reagents) do
    local have = bagsNow(rg[1])
    if have == nil then have = n(plan.bags, rg[1]) end
    if have < rg[2] then
      return rg[1], rg[2] - have, have
    end
  end
  return nil
end

local function maxBagCrafts(plan, spell)
  local prof = EN.Prof()
  local recipe = prof and prof.recipes and prof.recipes[spell or plan.spell]
  if not recipe and plan.orangeAlt and (spell or plan.spell) == plan.spell then recipe = plan.recipe end
  if not recipe or not recipe.reagents or #recipe.reagents == 0 then return 1 end
  local best
  for _, rg in ipairs(recipe.reagents) do
    local have = bagsNow(rg[1])
    if have == nil then have = n(plan.bags, rg[1]) end
    local can = math.floor(have / math.max(1, rg[2]))
    if not best or can < best then best = can end
  end
  return best or 0
end
EN.MaxBagCrafts = maxBagCrafts

local function shortageDecision(plan, id, miss, main)
  local name = EN.Name(id)
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() and (n(plan.mail, id) > 0 or n(plan.transit, id) > 0) then
    return { click = "mail", label = main("я заберу почту: " .. name) }
  end
  if n(plan.mail, id) > 0 or n(plan.transit, id) > 0 then
    local text = "открой почтовый ящик — я заберу " .. name .. " x" .. (n(plan.mail, id) + n(plan.transit, id))
    return { click = "window", label = main(text) }
  end
  if n(plan.bank, id) > 0 then
    return { click = "window", label = main("забери " .. name .. " x" .. n(plan.bank, id) .. " из банка") }
  end
  -- 0.13.8: ask for the full segment need, not just the 1-craft bag shortage.
  local want = math.max(miss, n(plan.need, id))
  local b = ahBuy(plan, id, want, "для " .. tostring(plan.recipe and plan.recipe.name or "чар"))
  if b.click ~= "unavailable" then
    if b.click == "window" and type(b.label) == "string" and b.label:find("^Иди") then
      b.label = main(b.label:gsub("^Иди", "иди"))
    end
    return b
  end
  local cands = EN.DisenchantCandidates and EN.DisenchantCandidates(plan, id) or {}
  if #cands > 0 then return deDecision(cands[1]) end
  return b
end

-- 0.13.17: buy every missing route formula sold by the open merchant, one per click.
local formulaPending = {}
local formulaBought = {}
local formulaSoldOut = {}
local lastFormulaBuy

local function formulaNow() return GetTime and GetTime() or 0 end

local function formulaMerchantInfo(i)
  local _, _, price, _, available, purchasable, _, extended = VP.Safe(GetMerchantItemInfo, i)
  price = tonumber(price)
  if not price or price < 0 then return nil end
  if tonumber(available) == 0 or purchasable == false or purchasable == 0 then return nil end
  if extended and extended ~= 0 then return nil end
  return price
end

local function formulaVendorDecision(plan)
  EN.Formulas.inspect()
  local prof = plan.prof or EN.Prof()
  local d = db()
  local owned
  local function has(f)
    if countOwned(plan, f) > 0 then return true end
    owned = owned or VP.Inventory.BagCounts()
    return (owned[f] or 0) > 0
  end

  if VP.Sell and VP.Sell.IsOpen and VP.Sell.IsOpen() and not VP.InCombat() then
    local sold = {}
    for i = 1, tonumber((VP.Safe(GetMerchantNumItems))) or 0 do
      local id = VP.Inventory.ItemID(VP.Safe(GetMerchantItemLink, i))
      if id then
        local price = formulaMerchantInfo(i)
        local _, _, _, _, available = VP.Safe(GetMerchantItemInfo, i)
        if tonumber(available) == 0 then
          formulaSoldOut[id] = "stock"
          price = nil
        elseif formulaSoldOut[id] == "stock" then
          formulaSoldOut[id] = nil
        end
        if formulaSoldOut[id] == "error" and not EN.Formulas.sold(id) then formulaSoldOut[id] = nil end
        if EN.Formulas.sold(id) then price = nil end
        if formulaSoldOut[id] and not EN.Formulas.route(id) then price = nil end
        if price then
          sold[id] = { index = i, price = price }
          d.enchFormulaPrices = type(d.enchFormulaPrices) == "table" and d.enchFormulaPrices or {}
          d.enchFormulaPrices[id] = price
        end
      end
    end
    local persisted = EN.Formulas
    for _, rs in ipairs(prof.steps or {}) do
      local f = rs.formula
      if f and persisted.sold(f) then sold[f] = nil end
    end
    local money = tonumber((VP.Safe(GetMoney))) or 0
    local steps = {}
    if plan.step then steps[#steps + 1] = plan.step end
    for _, s in ipairs(prof.steps or {}) do if s ~= plan.step then steps[#steps + 1] = s end end
    for _, s in ipairs(steps) do
      local f = s.formula
      local m = f and sold[f]
      if m and not EN.Knows(s.spell) and not has(f) then
        local pending = formulaPending[f]
        if pending and formulaNow() - pending < 5 then
          return { click = "wait", label = main("покупка формулы подтверждается: " .. EN.Name(f)) }
        end
        if money >= m.price then
          return { click = "enchformulabuy", formula = f, spell = s.spell, index = m.index, price = m.price,
            label = main("я куплю " .. EN.Name(f) .. " x1 за " .. VP.Money(m.price) .. "") }
        end
      end
    end
  end

  -- Learn formulas bought earlier as soon as the skill is sufficient.
  for _, s in ipairs(prof.steps or {}) do
    local f = s.formula
    if f and formulaBought[f] then
      if EN.Knows(s.spell) then
        formulaBought[f] = nil
      elseif n(plan.bags, f) > 0 and (tonumber(plan.skill) or 0) >= (s.from or 0) then
        return { click = "enchformula", formula = f, spell = s.spell,
          label = main("я выучу " .. tostring(prof.recipes[s.spell] and prof.recipes[s.spell].name or s.spell) .. " по формуле (сумки): " .. EN.Name(f)) }
      elseif formulaPending[f] and formulaNow() - formulaPending[f] < 5 then
        return { click = "wait", label = main("покупка формулы подтверждается: " .. EN.Name(f)) }
      end
    end
  end
  return nil
end

local function formulaAHCheaper(plan, f)
  local d = db()
  local vendor = type(d.enchFormulaPrices) == "table" and tonumber(d.enchFormulaPrices[f]) or nil
  if VP.Auction and VP.Auction.IsOpen and VP.Auction.IsOpen() then
    local kind = VP.Auction.NextClickKind(f)
    local lot = kind == "buy" and VP.Auction.results and VP.Auction.results[1]
    local unit = lot and tonumber(lot.buyout) and tonumber(lot.buyout) / math.max(1, tonumber(lot.count) or 1)
    if unit and unit > 0 then return not vendor or unit < vendor end
    return false
  end
  if not vendor then return false end
  local ah = VP.Prices and VP.Prices.ByName and tonumber((VP.Prices.ByName(EN.Name(f))))
  return ah ~= nil and ah > 0 and ah < vendor
end

local VENDOR_GENITIVE = {
  ["Дальрия"] = "Дальрии",
  ["Митрин'дир"] = "Митрин'дира",
  ["Лорелея Песнь Зимы"] = "Лорелеи Песнь Зимы",
  ["Кийя"] = "Кийи",
  ["Мадам Рубина"] = "мадам Рубины",
  ["Водесиин"] = "Водесиина",
}

VP.On("UI_ERROR_MESSAGE", function(_, a, b)
  local last = lastFormulaBuy
  if not last or formulaNow() - last.at > 5 then return end
  local msg = type(a) == "string" and a or b
  if type(msg) ~= "string" then return end
  local low = msg:lower()
  if low:find("нет в наличии", 1, true) or low:find("out of stock", 1, true)
    or low:find("sold out", 1, true)
    or (_G.ERR_VENDOR_SOLD_OUT and msg == _G.ERR_VENDOR_SOLD_OUT) then
    formulaSoldOut[last.id] = "error"
    EN.Formulas.mark(last.id)
    EN.Formulas.errors[last.id] = true
    formulaPending[last.id] = nil
    formulaBought[last.id] = nil
    lastFormulaBuy = nil
    if VP.Debug and VP.Debug.Add then VP.Debug.Add("формула распродана: " .. EN.Name(last.id)) end
    if VP.RequestUpdate then VP.RequestUpdate() end
  end
end)
VP.On("MERCHANT_SHOW", function()
  formulaSoldOut = {}
  EN.Formulas.emptySeen = {}
  EN.Formulas.errors = {}
  lastFormulaBuy = nil
end)

function EN.Decide(plan)
  local prof = plan.prof
  local d
  local function done(dec)
    dec.ench = true
    dec.todo = dec.todo or dec.label
    return dec
  end

  if EN.InForm() then
    return done({ click = "window", label = main("выйди из облика: в облике наложение чар и распыление не работают") })
  end

  if plan.state == "learn" then
    local i = trainerService(prof)
    if i then return done({ click = "enchlearn", trainerIndex = i, label = main("я выучу Наложение чар") }) end
    return done({ click = "window", label = main("иди к тренеру наложения чар (Лукан Корделл, Штормград или Таладан, Дарнас): открой окно учителя — я выучу Наложение чар") })
  end
  if plan.state == "done" then
    return done({ click = "window", done = true, label = "Хватит: наложение чар 450" })
  end

  if not VP.InCombat() then
    local fd = formulaVendorDecision(plan)
    if fd then return done(fd) end
  end

  if plan.scrollBatchDone then
    local completed = EN.ScrollDecision()
    if completed then return done(completed) end
  end
  local holdBatch = EN.ScrollBatchHold(plan)
  local sd = (not holdBatch) and EN.ScrollDecision() or nil
  -- Clear unnecessary gear into enchanting materials, even if the current recipe
  -- needs a different material. At the auction house keep selling scrolls first.
  if not holdBatch and not VP.InCombat() and not (VP.Auction.IsOpen() and sd) then
    local cands = EN.DisenchantCandidates(plan)
    if #cands > 0 then
      local chosen = cands[1]
      local missing = plan.need or {}
      for _, c in ipairs(cands) do
        if missing[c.yield.dust] or (c.yield.extra and missing[c.yield.extra]) then chosen = c; break end
      end
      return done(deDecision(chosen))
    end
  end
  if sd then return done(sd) end

  -- Rank cap.
  if plan.skill >= (plan.maxRank or 0) then
    local rank
    for _, r in ipairs(prof.ranks) do
      if r.max > (plan.maxRank or 0) and plan.skill >= r.req then rank = r; break end
    end
    local rname = rank and rank.name or "следующий ранг"
    local where = (rank and rank.trainer) or "Лукан Корделл, Штормград или Таладан, Дарнас"
    if VP.Craft.TrainerOpen() then
      local i = trainerService(prof, rname)
      if i then return done({ click = "enchlearn", trainerIndex = i, label = main("я выучу " .. rname .. "") }) end
    end
    return done({ click = "window", label = main("иди к тренеру наложения чар (" .. where .. "): открой окно учителя — я выучу " .. rname) })
  end

  local step, recipe, spell = plan.step, plan.recipe, plan.spell

  -- Recipe unknown.
  if not EN.Knows(spell) then
    if step.formula or (recipe.source == "formula") then
      local f = step.formula
      if f and (n(plan.bags, f) > 0) then
        return done({ click = "enchformula", formula = f, spell = spell, label = main("я выучу " .. recipe.name .. " по формуле (сумки): " .. EN.Name(f)) })
      end
      if f then
        local buy = ahBuy(plan, f, 1, "(или " .. tostring(step.where) .. ")")
        local elsewhere = n(plan.bank, f) + n(plan.mail, f) + n(plan.transit, f) > 0
        if formulaSoldOut[f] and not elsewhere then
          local npc = tostring(step.where or "торговец"):match("^(.-),") or tostring(step.where or "торговец")
          local text = main(EN.Name(f) .. " распродана у " .. (VENDOR_GENITIVE[npc] or npc) .. ", появится позже — или купи на аукционе")
          if not (VP.Auction and VP.Auction.IsOpen and VP.Auction.IsOpen()) then
            buy = { click = "window", label = text }
          else
            buy.label = text
            buy.todo = text
          end
        elseif step.where and not elsewhere and not formulaAHCheaper(plan, f) then
          local npc = tostring(step.where):match("^(.-),") or tostring(step.where)
          local loc = VP.NPCMap and VP.NPCMap.Find(step.where)
          local coords = loc and (" (" .. VP.NPCMap.Format(loc) .. ")") or ""
          local text = main("иди к торговцу " .. npc .. coords .. ". Открой его окно — я куплю " .. EN.Name(f) .. " x1")
          buy = { click = "window", label = text }
        elseif not formulaAHCheaper(plan, f) then
          buy.label = main("открой окно торговца: " .. tostring(step.where) .. ", либо аукцион. Я куплю " .. EN.Name(f) .. " x1")
          if buy.click == "window" and not VP.Auction.IsOpen() then buy.label = main("иди " .. tostring(step.where) .. " или к аукционеру. Открой окно — я куплю " .. EN.Name(f) .. " x1") end
        end
        buy.ench = true
        return buy
      end
    end
    if VP.Craft.TrainerOpen() then
      local i = trainerService(prof, recipe.name)
      if i then return done({ click = "enchlearn", trainerIndex = i, label = main("я выучу " .. recipe.name .. "") }) end
    end
    if plan.formulaFallback then
      local loc = VP.NPCMap and VP.NPCMap.Find("Налтанис")
      local coords = loc and (" (" .. VP.NPCMap.Format(loc) .. ")") or ""
      return done({ click = "window", label = main("иди к Налтанису (Даларан) и открой его окно — я выучу " .. recipe.name .. coords) })
    end
    return done({ click = "window", label = main("иди к тренеру наложения чар и открой его окно — я выучу " .. recipe.name) })
  end

  if plan.scrollBatch then
    local bd = EN.ScrollBatch.decisionOverride(plan)
    if bd then return done(bd) end
  end

  -- 0.13.8: while the auction house is open, buy the full remaining pack for the
  -- upcoming route segment before offering single crafts or mailbox steps.
  if VP.Auction.IsOpen() then
    local missID, missN = firstMissing(plan)
    if missID then
      local cands = EN.DisenchantCandidates(plan, missID)
      if #cands > 0 then return done(deDecision(cands[1])) end
      if isYieldMat(prof, missID) and not db().enchDEOff and not db().enchBuyGreensOff then
        local lot = EN.CheaperGreen(prof, missID)
        if lot then
          local text = "Главное: я куплю для распыления " .. tostring(lot.name) .. " x1 за " .. VP.Money(lot.buyout)
            .. " (дешевле за " .. EN.Name(missID) .. ", чем покупать сам материал)"
          return done({ click = "enchgreenbuy", lot = lot, label = text })
        end
        local g = EN.green
        if not g or g.mat ~= missID or (not g.scanned and not g.waiting) then
          return done({ click = "enchgreenscan", mat = missID, label = "Главное: проверить на аукционе зеленые и синие вещи для распыления на " .. EN.Name(missID) .. "" })
        end
        if g.waiting then
          return done({ click = "wait", label = "Ищу зеленые и синие вещи для распыления" })
        end
      end
      local b = ahBuy(plan, missID, missN, "для " .. recipe.name)
      b.ench = true
      if b.click == "window" and b.label:find("^Иди") then b.label = main(b.label:gsub("^Иди", "иди")) end
      return b
    end
  end

  -- 0.11.5: never offer a cast or craft unless every reagent is in the bags now.
  do
    local sid, miss = EN.BagShortage(plan, spell)
    if sid then
      local d = shortageDecision(plan, sid, miss, main)
      d.ench = true
      d.todo = d.todo or d.label
      return d
    end
  end

  -- Needed runed rod.
  if step.rod and step.rod > 0 and rodTierOwned(plan) < step.rod then
    local rod = prof.rods[step.rod]
    local rr = prof.recipes[rod.spell]
    -- If the rod recipe is a route step already passed but rod missing, craft it if known.
    if EN.Knows(rod.spell) or rr.source == "auto" then
      local missing, missN
      for _, rg in ipairs(rr.reagents) do
        local needN = rg[2] - countOwned(plan, rg[1])
        if needN > 0 then missing, missN = rg[1], needN; break end
      end
      if missing then return ahBuy(plan, missing, missN, "для " .. rr.name) end
      if tradeOpen() then return done({ click = "enchcraft", spell = rod.spell, count = 1, label = main("я изготовлю " .. rr.name .. " x1") }) end
      return done({ click = "window", openJC = true, label = main("открой наложение чар — я изготовлю " .. rr.name .. " x1") })
    end
    return done({ click = "window", label = main("нет жезла " .. EN.Name(rod.item) .. ": выучи и сделай " .. rr.name) })
  end

  -- Vellum for enchants.
  local vellum
  local ownTarget, ownFallback
  if step.kind == "enchant" and EN.OwnGearOn() then
    local od, why = EN.OwnDecision(plan, main)
    if od then
      if VP.InCombat() then
        return done({ click = "window", label = main("выйди из боя: чары на свои вещи накладываются вне боя") })
      end
      return done(od)
    end
    ownFallback = why
  end
  if step.kind == "enchant" then
    vellum = vellumFor(step)
    if n(plan.bags, vellum) < 1 then
      if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() and (n(plan.mail, vellum) > 0 or n(plan.transit, vellum) > 0) then
        return done({ click = "mail", label = main("я заберу почту: " .. EN.Name(vellum)) })
      end
      if n(plan.mail, vellum) > 0 or n(plan.transit, vellum) > 0 then
        return done({ click = "window", label = main("открой почтовый ящик — я заберу " .. EN.Name(vellum) .. " x" .. (n(plan.mail, vellum) + n(plan.transit, vellum))) })
      end
      if n(plan.bank, vellum) > 0 then
        return done({ click = "window", label = main("забери " .. EN.Name(vellum) .. " x" .. n(plan.bank, vellum) .. " из банка") })
      end
      if VP.Sell.IsOpen() then
        return done({ click = "enchvellum", vellum = vellum, label = main("я куплю " .. EN.Name(vellum) .. " x" .. math.min(20, plan.crafts) .. "") })
      end
      local wantV = math.max(1, n(plan.need, vellum))
      local b = ahBuy(plan, vellum, wantV, "для " .. recipe.name)
      b.ench = true
      if b.click == "window" then
        local why = ownFallback and ("свои вещи не подходят: " .. ownFallback .. ". ") or ""
        b.label = main(why .. "иди к аукционеру и открой аукцион. Я найду и куплю " .. EN.Name(vellum) .. " x" .. wantV .. " (в 3.3.5 торговцы его не продают)")
      end
      return b
    end
  end

  -- Do the step (reagents in bags allow as many crafts in a row as bags hold).
  local bagCap = math.max(1, maxBagCrafts(plan, spell))
  if step.kind == "enchant" and ownFallback then
    local count = math.min(plan.crafts, bagCap, n(plan.bags, vellum))
    return done({ click = "enchenchant", spell = spell, vellum = vellum, secureSpell = recipe.name,
      label = main("свои вещи не подходят: " .. ownFallback .. ". сделай " .. recipe.name .. " x" .. count .. " на " .. EN.Name(vellum) .. "") })
  end
  if step.kind == "enchant" then
    local count = math.min(plan.crafts, bagCap, n(plan.bags, vellum))
    return done({ click = "enchenchant", spell = spell, vellum = vellum, secureSpell = recipe.name,
      label = main("я изготовлю " .. recipe.name .. " x" .. count .. " на " .. EN.Name(vellum) .. "") })
  end
  local craftCount = isRodStep(prof, step) and 1 or math.min(plan.crafts, bagCap)
  if tradeOpen() then
    return done({ click = "enchcraft", spell = spell, count = craftCount,
      label = main("я изготовлю " .. recipe.name .. " x" .. craftCount .. "") })
  end
  return done({ click = "window", openJC = true, label = main("открой наложение чар — я изготовлю " .. recipe.name .. " x" .. craftCount) })
end

-- 0.13.25: vellum enchants are bought, crafted and posted as one persistent batch.
do
  local B = {}
  EN.ScrollBatch = B

  function B.countScrolls()
    local total = 0
    for _, s in ipairs(EN.ScrollStacks()) do total = total + (tonumber(s.count) or 1) end
    return total
  end

  function B.full()
    local free = VP.Sell and VP.Sell.FreeSlots and VP.Sell.FreeSlots()
    return free ~= nil and free <= 0
  end

  function B.postable()
    local list = EN.ScrollStacks()
    if VP.SellRules and VP.SellRules.Postable then list = VP.SellRules.Postable(list) end
    return #list > 0
  end

  function EN.PlanScrollBatch(plan)
    local prof = plan.prof
    local step, recipe = plan.step, plan.recipe
    local d = db()
    if not plan or plan.state ~= "level" or not step or not recipe then
      d.enchScrollBatch = nil
      return
    end
    if step.kind ~= "enchant" or not usesScrolls(step, plan.spell) then
      d.enchScrollBatch = nil
      return
    end
    if plan.skill >= (plan.maxRank or 0) then return end
    local vellum = vellumFor(step)
    if not vellum then return end

    local skill = plan.skill
    local limit = math.min((plan.routeStep or step).to or step.to, prof.target or step.to,
      (plan.maxRank and plan.maxRank > skill) and plan.maxRank or (step.to or skill))
    if plan.orangeAlt and not plan.formulaFallback and not recipe.altScroll and step.to then
      limit = math.min(limit, step.to)
    end
    local wanted
    if recipe.altScroll then
      wanted = math.ceil(math.max(1, limit - skill) / ((plan.gain and plan.gain > 0) and plan.gain or 1))
    else
      local c = recipe.colors
      local threshold = c and c[2]
      if c and c[2] <= skill and plan.formulaFallback then threshold = c[3] end
      if d.shoppingSteps == nil and threshold and threshold > skill then limit = math.min(limit, threshold) end
      wanted = craftsToReach(recipe, skill, math.max(skill, limit))
      if not wanted or wanted <= 0 then wanted = plan.crafts or 1 end
    end
    local cap = d.shoppingSteps ~= nil and math.max(1, wanted) or (VP.Earn and VP.Earn.Batch and VP.Earn.Batch() or 20)
    wanted = math.max(1, math.min(wanted, cap))

    local items, order = {}, {}
    local function add(id, per)
      if id then
        if not items[id] then items[id] = 0; order[#order + 1] = id end
        items[id] = items[id] + per
      end
    end
    for _, rg in ipairs(recipe.reagents or {}) do add(rg[1], rg[2]) end
    add(vellum, 1)

    local scrolls = B.countScrolls()
    local b = d.enchScrollBatch
    if type(b) ~= "table" or b.spell ~= plan.spell or b.vellum ~= vellum or skill < (b.start or skill) then
      b = nil
      d.enchScrollBatch = nil
    end
    if b then
      if scrolls > (b.lastScrolls or 0) then b.made = (b.made or 0) + scrolls - (b.lastScrolls or 0) end
      b.lastScrolls = scrolls
      local bySkill = math.floor(math.max(0, skill - b.start) / (b.gain or 1))
      b.made = math.max(b.made or 0, math.min(b.total, bySkill))
      if b.made >= b.total then b.done = true end
      if b.done then
        if B.postable() then
          plan.scrollBatchDone = true
          plan.scrollVellum = vellum
          plan.need, plan.needOrder, plan.needFull = {}, {}, {}
          return
        end
        b = nil
        d.enchScrollBatch = nil
      end
    end

    local money = d.shoppingSteps == nil and GetMoney and tonumber((GetMoney())) or nil
    local prices = {}
    for _, id in ipairs(order) do
      local unit = VP.Prices and VP.Prices.ByID and VP.Prices.ByID(prof, id)
      if (not unit or unit <= 0) and VP.Auction and VP.Auction.Reference then unit = VP.Auction.Reference(prof, id) end
      prices[id] = tonumber(unit) or 0
      if prices[id] <= 0 then
        for _, vv in pairs(prof.vellum or {}) do
          for req, vid in pairs(vv) do
            if vid == id and prof.vellumPrice and prof.vellumPrice[vid] then prices[id] = tonumber(prof.vellumPrice[vid]) or 0 end
          end
        end
      end
    end
    local function affordable(count)
      if not money then return true end
      local cost = 0
      for _, id in ipairs(order) do
        cost = cost + math.max(0, items[id] * count - countOwned(plan, id)) * prices[id]
      end
      return cost <= money
    end

    local remaining = wanted
    if b and ((b.made or 0) > 0 or b.bought) then
      remaining = math.max(1, math.min(cap, b.total - (b.made or 0)))
    end
    if not b or ((b.made or 0) == 0 and not b.bought) then
      local initial = remaining
      while remaining > 1 and not affordable(remaining) do remaining = remaining - 1 end
      if remaining < initial then plan.goldCapped = true end
    else
      -- Preserve a partially completed batch; only reduce purchases if current gold cannot cover them.
      if not affordable(remaining) then
        local fitted = remaining
        while fitted > 1 and not affordable(fitted) do fitted = fitted - 1 end
        -- If nothing has been crafted, it is still safe to shrink an unaffordable purchase.
        if (b.made or 0) == 0 then remaining = fitted end
      end
    end

    local bought = b and b.bought or false
    for _, id in ipairs(order) do
      if n(plan.mail, id) > 0 or n(plan.transit, id) > 0 then bought = true end
    end
    local made = b and b.made or 0
    b = b or { spell = plan.spell, vellum = vellum, start = skill, made = 0, lastScrolls = scrolls,
      gain = (plan.gain and plan.gain > 0) and plan.gain or 1 }
    b.total = made + remaining
    b.bought = bought
    d.enchScrollBatch = b

    local need, orderNeed, gross = {}, {}, {}
    for _, id in ipairs(order) do
      local total = items[id] * remaining
      gross[id] = total
      local miss = total - countOwned(plan, id)
      if miss > 0 then need[id] = miss; orderNeed[#orderNeed + 1] = id end
    end
    plan.crafts = remaining
    plan.need, plan.needOrder = need, orderNeed
    plan.needFull = {}
    for id, v in pairs(need) do plan.needFull[id] = v end
    plan.gross = {}
    for _, rg in ipairs(recipe.reagents or {}) do plan.gross[rg[1]] = (plan.gross[rg[1]] or 0) + rg[2] * remaining end
    plan.vellumGross = { [vellum] = remaining }
    plan.scrollVellum = vellum
    plan.scrollBatch = true
    plan.scrollBatchItems = items
  end

  -- Number of complete casts available now, or including mail/transit.
  function B.available(plan, where)
    local best
    for id, per in pairs(plan.scrollBatchItems or {}) do
      local have = n(plan.bags, id)
      if where == "all" then have = have + n(plan.mail, id) + n(plan.transit, id) + n(plan.bank, id) end
      local c = math.floor(have / math.max(1, per))
      if not best or c < best then best = c end
    end
    return best or 0
  end

  function EN.ScrollBatchHold(plan)
    plan = plan or VP.plan
    if not plan or not plan.enchMode or not plan.scrollBatch or B.full() then return false end
    if VP.Earn and VP.Earn.On and VP.Earn.On() then return false end
    if B.available(plan, "bags") > 0 then return true end
    -- Purchased materials may still be waiting in the mail.
    for id in pairs(plan.scrollBatchItems or {}) do
      if n(plan.mail, id) > 0 or n(plan.transit, id) > 0 then
        if B.available(plan, "all") > 0 then return true end
      end
    end
    -- While shopping for the batch, do not interrupt to post.
    if VP.Auction and VP.Auction.IsOpen() and next(plan.need or {}) then
      for id in pairs(plan.scrollBatchItems or {}) do
        if n(plan.mail, id) > 0 or n(plan.transit, id) > 0 then return true end
      end
      for _, s in ipairs(EN.ScrollStacks()) do
        local b = db().enchScrollBatch
        if b and (b.made or 0) > 0 then return true end
        break
      end
    end
    return false
  end

  function B.decisionOverride(plan)
    if not plan.scrollBatch or not EN.Knows(plan.spell) or B.full() then return nil end
    local A, M = VP.Auction, VP.Mail
    local ah = A and A.IsOpen()
    local mailOpen = M and M.IsOpen and M.IsOpen()
    if mailOpen then return nil end
    local missing
    local shopNeed = plan.shopNeed or plan.need or {}
    for _, id in ipairs(plan.needOrder or {}) do
      if n(shopNeed, id) > 0 and not (A and A.IsUnavailable and A.IsUnavailable(id)) then missing = missing or id end
    end
    local incoming = false
    for id in pairs(plan.scrollBatchItems or {}) do
      if n(plan.mail, id) > 0 or n(plan.transit, id) > 0 then incoming = true end
    end
    local inBagsNow = B.available(plan, "bags") > 0

    -- Collect all purchased ingredients together before starting to craft.
    if not ah and incoming and not inBagsNow then
      if missing then
        local d = EN.AhBuy(plan, missing, shopNeed[missing], "для " .. plan.recipe.name)
        -- Force the auction-house instruction even if this particular item is partly in mail.
        local text = "Главное: иди к аукционеру и открой аукцион. Я докуплю " .. EN.Name(missing) .. " x" .. shopNeed[missing] .. " для ближайшего шага"
        return { click = "window", ench = true, plannedBuy = { id = missing, count = shopNeed[missing] }, label = text, todo = text }
      end
      return nil
    end
    if not ah and inBagsNow then
      -- Continue crafting with what is in the bags; leave other purchases until the batch needs them.
      if plan.step.rod and plan.step.rod > 0 and rodTierOwned(plan) < plan.step.rod then return nil end
      local count = math.min(plan.crafts, B.available(plan, "bags"))
      local text = "Главное: я изготовлю " .. plan.recipe.name .. " x" .. count .. " на " .. EN.Name(plan.scrollVellum) .. ""
      return { click = "enchenchant", ench = true, spell = plan.spell, vellum = plan.scrollVellum,
        secureSpell = plan.recipe.name, count = count, label = text, todo = text }
    end
    return nil
  end
end

-- Scrolls made on vellums: post at the AH with the fast-sell price.
function EN.ScrollDecision()
  local scrolls = EN.ScrollStacks()
  if VP.SellRules and VP.SellRules.Postable then scrolls = VP.SellRules.Postable(scrolls) end
  if #scrolls == 0 then return nil end
  local s = scrolls[1]
  local A = VP.Auction
  if not A.IsOpen() then
    return { click = "window", optional = true, label = "Можно заодно: иди к аукционеру: выстави " .. s.name .. " x" .. s.count }
  end
  if s.locked then return nil end
  local scan = A.sell
  if scan and scan.id == s.id and scan.scanned then
    local unit, reason = A.ChooseSellUnit(EN.Prof(), s)
    return { click = "post", sell = s, label = "Главное: выставить " .. s.name .. " x" .. s.count .. " за " .. VP.Money(unit * s.count) .. " (" .. tostring(reason) .. ")" }
  end
  if scan and scan.id == s.id and (scan.waiting or scan.queued) then
    return { click = "wait", label = "Ищу цену продажи: " .. s.name }
  end
  return { click = "sellscan", sell = s, label = "Главное: узнать цену для продажи " .. s.name .. " x" .. s.count .. "" }
end

-- Clicks ---------------------------------------------------------------------

function EN.Perform(d)
  local prof = EN.Prof()
  if d.click == "enchlearn" then
    if d.trainerIndex then BuyTrainerService(d.trainerIndex) end
    return "Изучаю у тренера наложения чар."
  elseif d.click == "enchformula" then
    local bag, slot = VP.UI.FindDesign(d.formula)
    if not bag then return "Положи " .. EN.Name(d.formula) .. " в сумки" end
    UseContainerItem(bag, slot)
    local db_ = db()
    db_.recipes = db_.recipes or {}
    db_.recipes.ench = db_.recipes.ench or {}
    db_.recipes.ench[d.spell] = true
    return "Изучаю формулу: " .. EN.Name(d.formula)
  elseif d.click == "enchformulabuy" then
    if VP.InCombat() then return "Нельзя покупать формулы в бою." end
    if not (VP.Sell and VP.Sell.IsOpen and VP.Sell.IsOpen()) then return "Открой окно торговца, который продаёт " .. EN.Name(d.formula) end
    local f = d.formula
    local plan = EN.Build()
    if EN.Knows(d.spell) or countOwned(plan, f) > 0 or (VP.Inventory.BagCounts()[f] or 0) > 0 then
      return "Формула уже есть или изучена: " .. EN.Name(f)
    end
    if formulaPending[f] and formulaNow() - formulaPending[f] < 5 then
      return "Покупка формулы подтверждается: " .. EN.Name(f)
    end
    for i = 1, tonumber((VP.Safe(GetMerchantNumItems))) or 0 do
      if VP.Inventory.ItemID(VP.Safe(GetMerchantItemLink, i)) == f then
        local price = formulaMerchantInfo(i)
        if formulaSoldOut[f] or not price then return "Этот торговец сейчас не продаёт " .. EN.Name(f) end
        if price ~= d.price then return "Цена изменилась: нажми ЛКМ ещё раз." end
        if (tonumber((VP.Safe(GetMoney))) or 0) < price then return "Не хватает денег: " .. EN.Name(f) .. " стоит " .. VP.Money(price) end
        lastFormulaBuy = { id = f, at = formulaNow() }
        formulaPending[f] = formulaNow()
        formulaBought[f] = true
        BuyMerchantItem(i, 1)
        local text = "формула куплена: " .. EN.Name(f) .. " за " .. VP.Money(price)
        if VP.Debug and VP.Debug.Add then VP.Debug.Add(text) end
        return text
      end
    end
    return "У этого торговца нет " .. EN.Name(f)
  elseif d.click == "enchvellum" then
    local num = VP.Safe(GetMerchantNumItems) or 0
    for i = 1, num do
      local link = VP.Safe(GetMerchantItemLink, i)
      if VP.Inventory.ItemID(link) == d.vellum then
        BuyMerchantItem(i, math.min(20, 20))
        return "Куплено: " .. EN.Name(d.vellum)
      end
    end
    return "У этого торговца нет " .. EN.Name(d.vellum) .. ": иди к торговцу реагентами"
  elseif d.click == "enchdeconfirm" then
    db().enchDEConfirmed = true
    return "Распыление разрешено для ненужных вещей. Нажми ЛКМ ещё раз, чтобы распылить."
  elseif d.click == "enchcraft" then
    if not tradeOpen() then return "Открой окно наложения чар" end
    -- FindSpell returns index, colour, available: the 2nd value is the colour string.
    local i, _, avail = VP.Trade.FindSpell(d.spell)
    if not i then i, avail = VP.Trade.FindName(prof.recipes[d.spell].name) end
    if not i then return "Сбрось фильтры в окне наложения чар: рецепт скрыт" end
    local cnt = math.max(1, math.min(tonumber(d.count) or 1, tonumber(avail) or 1))
    DoTradeSkill(i, cnt)
    return "Делаю " .. prof.recipes[d.spell].name .. " x" .. cnt
  elseif d.click == "enchgreenscan" then
    EN.ScanGreens(d.mat)
    return "Ищу зеленые и синие вещи для распыления: " .. EN.Name(d.mat)
  elseif d.click == "enchgreenbuy" then
    return EN.BuyGreen(d.lot)
  elseif d.click == "enchownask" then
    if VP.InCombat() then return "В бою чары не накладываются." end
    local t = d.target
    if t and EN.AskReplace(t, d.spell) then
      return "На " .. t.slotName .. " стоят чары, которые ты сам сделать не можешь. Подтверди замену в окне."
    end
    return "Не могу показать вопрос о замене чар."
  elseif d.click == "enchown" then
    if VP.InCombat() then return "В бою чары не накладываются." end
    local t = d.target
    -- Re-check the slot right before the secure click applies the enchant.
    local fresh = EN.OwnTarget(d.spell)
    if not fresh or not t or fresh.slot ~= t.slot or fresh.link ~= t.link or fresh.ench ~= t.ench then
      EN.autoReplace = nil
      return "Вещь в слоте изменилась. Нажми ЛКМ ещё раз."
    end
    if fresh.foreign and not fresh.approved then
      EN.autoReplace = nil
      return "На этой вещи чужие чары. Нажми ЛКМ ещё раз, чтобы ответить на вопрос о замене."
    end
    EN.autoReplace = fresh.ench ~= 0 and { at = GetTime and GetTime() or 0 } or nil
    if fresh.key and fresh.approved then
      local dd = db()
      if dd.enchOwnApproved then dd.enchOwnApproved[fresh.key] = nil end
    end
    if EN.lastCastResult == "busy" then
      return "Дождись завершения текущего действия, затем нажми ЛКМ."
    elseif EN.lastCastResult == "opened" then
      return "Открыл окно наложения чар. Нажми ЛКМ ещё раз, чтобы зачарить " .. t.slotName .. "."
    elseif EN.lastCastResult == "notfound" then
      return "Рецепт не найден в окне наложения чар: сбрось фильтры и нажми ЛКМ ещё раз."
    end
    return "Чарю: " .. t.slotName .. " (" .. t.item .. "). Если ничего не произошло, нажми ЛКМ ещё раз."
  elseif d.click == "enchde" or d.click == "enchenchant" then
    return "Применяю. Если ничего не произошло, нажми ЛКМ ещё раз."
  end
  return nil
end

-- Snapshot for the detailed hover tooltip. Built during refresh, never scans bags on hover.
function EN.CacheTooltip(plan, decision)
  if plan.enchTip then return plan.enchTip end
  local prof, d = plan.prof, db()
  local c = { rows = {}, learn = {}, craft = {}, warnings = {} }
  plan.enchTip = c
  c.gold = tonumber((VP.Safe(GetMoney))) or 0
  if VP.Spend then
    local t = VP.Spend.Totals()
    c.spend = { purchases = t.purchases, training = t.training, sales = t.sales, net = t.net }
  end
  c.bankCachedAt = d.bank and d.bank.updatedAt or nil
  if c.bankCachedAt and time and time() - c.bankCachedAt > 7 * 86400 then
    c.warnings[#c.warnings + 1] = "Банк давно не открывали: открой банк, чтобы обновить данные"
  elseif not c.bankCachedAt and plan.state == "level" then
    c.warnings[#c.warnings + 1] = "Банк ещё не сохранён: открой банк, чтобы аддон учёл его содержимое"
  end

  local prices = {}
  local function price(id)
    if prices[id] == nil then
      local unit = VP.Prices and VP.Prices.ByID and VP.Prices.ByID(prof, id)
      if (not unit or unit <= 0) and VP.Auction and VP.Auction.Reference then
        unit = VP.Auction.Reference(prof, id)
      end
      prices[id] = (unit and unit > 0) and unit or false
    end
    return prices[id] or nil
  end

  local pending = {}
  for _, p in ipairs(d.mailPending or {}) do
    pending[p.id] = (pending[p.id] or 0) + (tonumber(p.count) or 0)
  end

  local trainerCosts = {}
  if VP.Craft and VP.Craft.TrainerOpen() then
    for i = 1, VP.Safe(GetNumTrainerServices) or 0 do
      local name = VP.Safe(GetTrainerServiceInfo, i)
      local cost = tonumber((VP.Safe(GetTrainerServiceCost, i)))
      if name and cost and cost >= 0 then trainerCosts[name] = cost end
    end
  end
  local function trainerName(rank)
    local where = (rank and rank.trainer) or "Лукан Корделл, Штормград или Таладан, Дарнас"
    return "тренер наложения чар (" .. where .. ")"
  end
  local function trainCost(name)
    local v = trainerCosts[name]
    return v and (" (" .. VP.Money(v) .. ")") or ""
  end

  if plan.state == "learn" then
    local rank = prof.ranks[1]
    c.learn[1] = "Сейчас: иди к тренеру наложения чар (Лукан Корделл, Штормград или Таладан, Дарнас), выучи Наложение чар" .. trainCost("Наложение чар")
    return c
  end
  if plan.state ~= "level" or not plan.step or not plan.recipe then return c end

  local step, recipe, skill = plan.step, plan.recipe, plan.skill
  local idx = 1
  for i, s in ipairs(prof.steps) do
    if s == step or (plan.routeStep and s == plan.routeStep) then idx = i; break end
  end
  c.index = idx
  local endSkill = plan.segmentTo or skill
  c.endSkill = endSkill

  local function colour(r, at)
    local k = r.colors
    if at < k[2] then return 1, "оранжевый", "|cffff7f00" end
    if at < k[3] then return 2, "жёлтый", "|cffffff00" end
    if at < k[4] then return 3, "зелёный", "|cff40ff40" end
    return 4, "серый", "|cffaaaaaa"
  end
  local ci, cname, ccode = colour(recipe, skill)
  c.color, c.colorCode = cname, ccode
  local curEnd = math.min(step.to, plan.maxRank or step.to)
  if curEnd < skill then curEnd = skill end
  c.curEnd = curEnd
  c.rodStep = isRodStep(prof, step)
  c.known = EN.Knows(plan.spell)

  for k = 2, 4 do
    local threshold = recipe.colors[k]
    if threshold and threshold > skill then
      if not c.rodStep then
        local _, nn, nc = colour(recipe, threshold)
        c.nextColor = nn
        c.nextColorCode = nc
        c.nextColorAt = threshold
        c.nextColorCrafts = craftsToReach(recipe, skill, threshold)
      end
      break
    end
  end

  local bestRod = rodTierOwned(plan)
  if bestRod > 0 then c.rod = EN.Name(prof.rods[bestRod].item) end

  local order, map = {}, {}
  local function row(id, kind)
    if not map[id] then
      local r = { id = id, name = EN.Name(id), need = 0, bags = n(plan.bags, id), bank = n(plan.bank, id),
        mail = n(plan.mail, id), transit = n(plan.transit, id), pending = pending[id] or 0, buy = 0, kind = kind }
      r.have = r.bags + r.bank
      if r.transit > 0 and VP.Mail and VP.Mail.TransitRemaining then
        local left = VP.Mail.TransitRemaining(id)
        if left then r.eta = VP.Mail.FormatRemaining(left) end
      end
      map[id] = r
      order[#order + 1] = r
    end
    return map[id]
  end
  for _, id in ipairs(plan.needOrder or {}) do
    local r = row(id, n(plan.vellumGross, id) > 0 and "свитки" or nil)
    r.need = n(plan.gross, id) + n(plan.vellumGross, id)
  end

  -- Formula or replacement tool rod required before the current step.
  if not c.known and step.formula then
    local r = row(step.formula, "формула")
    r.need = math.max(r.need, 1)
  end
  if (step.rod or 0) > bestRod then
    local rod = prof.rods[step.rod]
    local rr = prof.recipes[rod.spell]
    local incoming
    for i = step.rod, #prof.rods do
      local id = prof.rods[i].item
      if n(plan.mail, id) + n(plan.transit, id) + (pending[id] or 0) > 0 then incoming = id; break end
    end
    if incoming then
      local r = row(incoming, "жезл")
      r.need = math.max(r.need, 1)
    else
      c.missingRod = EN.Name(rod.item)
      c.missingRodKnown = EN.Knows(rod.spell)
      c.missingRodRecipe = rr.name
      for _, rg in ipairs(rr.reagents) do
        local r = row(rg[1], "жезл")
        r.need = r.need + rg[2]
      end
      local can = 1
      for _, rg in ipairs(rr.reagents) do
        can = math.min(can, math.floor(n(plan.bags, rg[1]) / math.max(1, rg[2])))
      end
      c.missingRodBags = can > 0
    end
  end
  local extra = {}
  for id, count in pairs(plan.buyNow or {}) do
    if count > 0 and not map[id] then extra[#extra + 1] = id end
  end
  table.sort(extra)
  for _, id in ipairs(extra) do
    local r = row(id, "жезл")
    r.need = plan.buyNow[id] + countOwned(plan, id)
  end

  local availableCost = 0
  for _, r in ipairs(order) do
    r.buy = math.max(0, r.need - r.have - r.mail - r.transit - r.pending)
    r.now = r.buy
    if plan.need and plan.needFull then
      local inSegment = false
      for _, id in ipairs(plan.needOrder or {}) do if id == r.id then inSegment = true; break end end
      if inSegment and plan.goldCapped and r.need <= n(plan.gross, r.id) + n(plan.vellumGross, r.id) then
        r.now = math.min(r.buy, math.max(0, n(plan.need, r.id) - r.pending))
      end
    end
    if r.buy > 0 then
      r.price = price(r.id)
      if r.price then availableCost = availableCost + r.price * r.now end
    end
  end
  c.rows = order
  c.availableCost = availableCost

  -- Next craft / enchant queue, using the same plan as the purchase decision.
  local sim = {}
  for _, id in ipairs(plan.needOrder or {}) do sim[id] = n(plan.bags, id) end
  for i, seg in ipairs(plan.segment or {}) do
    local s = seg.step
    local reqs = {}
    for _, rg in ipairs(seg.recipe.reagents) do reqs[#reqs + 1] = { rg[1], rg[2] } end
    local target
    if s.kind == "enchant" then
      if i == 1 and EN.OwnGearOn() then
        local t, why = EN.OwnTarget(seg.spell)
        if t then
          target = t.slotName .. " (" .. t.item .. ")"
          c.own = "«Чарить свои вещи»: включено - " .. target
          if t.foreign and not t.approved then c.own = c.own .. "; там чужие чары, перед заменой аддон спросит" end
        else
          c.own = "«Чарить свои вещи»: включено, но свои вещи не подходят (" .. tostring(why) .. ")"
        end
      end
      if not target then
        local v = vellumFor(s)
        if v then
          reqs[#reqs + 1] = { v, 1 }
          target = EN.Name(v)
        end
      end
    end
    local can = seg.crafts
    for _, rg in ipairs(reqs) do
      local have = sim[rg[1]]
      if have == nil then have = n(plan.bags, rg[1]) end
      can = math.min(can, math.floor(have / math.max(1, rg[2])))
    end
    for _, rg in ipairs(reqs) do
      local have = sim[rg[1]]
      if have == nil then have = n(plan.bags, rg[1]) end
      sim[rg[1]] = have - rg[2] * can
    end
    c.craft[#c.craft + 1] = { name = seg.recipe.name, count = seg.crafts, can = can,
      kind = s.kind, target = target, from = seg.from, to = seg.to, known = EN.Knows(seg.spell) }
  end
  if step.kind == "enchant" then
    if not EN.OwnGearOn() then
      c.own = "«Чарить свои вещи»: выключено - чары накладываются на " .. EN.Name(vellumFor(step))
    elseif not c.own then
      local t, why = EN.OwnTarget(plan.spell)
      c.own = t and ("«Чарить свои вещи»: включено - " .. t.slotName .. " (" .. t.item .. ")")
        or ("«Чарить свои вещи»: включено, но свои вещи не подходят (" .. tostring(why) .. ")")
    end
  end

  -- Upcoming rank, trainer recipes and formulas.
  local maxRank = plan.maxRank or skill
  if maxRank < prof.target then
    for _, rank in ipairs(prof.ranks) do
      if rank.max > maxRank then
        local when = skill >= rank.req and "уже можно" or ("с навыка " .. rank.req)
        c.learn[#c.learn + 1] = rank.name .. " (до " .. rank.max .. "): " .. when .. " - " .. trainerName(rank) .. trainCost(rank.name)
        break
      end
    end
  end

  local function learnLine(s, at)
    local sp = s.spell
    if s.alt and not EN.Knows(sp) and EN.Knows(s.alt) then sp = s.alt end
    local r = prof.recipes[sp]
    if not r or EN.Knows(sp) then return nil, sp end
    local prefix = at <= skill and "Сейчас" or ("С навыка " .. math.max(at, s.from))
    local text
    if s.formula then
      local f = s.formula
      local fname = EN.Name(f)
      if n(plan.bags, f) > 0 then
        text = prefix .. ": открой окно учителя. Я выучу " .. r.name .. " - " .. fname .. " лежит в сумках"
      elseif n(plan.bank, f) > 0 then
        text = prefix .. ": забери из банка " .. fname .. " x1 и выучи " .. r.name
      elseif n(plan.mail, f) + n(plan.transit, f) > 0 then
        text = prefix .. ": открой почтовый ящик: я заберу " .. fname .. " x1 и выучи " .. r.name
      else
        local fp = price(f)
        text = prefix .. ": купи " .. fname .. " x1 - " .. tostring(s.where or "торговец") .. " или аукцион"
          .. (fp and (" (~" .. VP.Money(fp) .. ")") or "")
      end
    else
      text = prefix .. ": открой окно учителя. Я выучу " .. r.name .. " - " .. trainerName((at >= 350) and { trainer = "Налтанис, Даларан" } or nil) .. trainCost(r.name)
    end
    return text, sp
  end

  local learnedSeen = {}
  local unknownCount = 0
  for i = idx, #prof.steps do
    local s = prof.steps[i]
    if not learnedSeen[s.spell] then
      learnedSeen[s.spell] = true
      local text = learnLine(s, i == idx and skill or s.from)
      if text then
        c.learn[#c.learn + 1] = text
        unknownCount = unknownCount + 1
        if unknownCount >= 2 then break end
      end
    end
  end
  if plan.formulaFallback then
    c.formulaNote = EN.Formulas.note(plan.formulaFallback)
  end

  -- What comes after the purchased segment.
  if endSkill >= prof.target then
    c.next = "это последний отрезок до " .. prof.target
  else
    local search = math.max(endSkill, skill)
    for i = idx, #prof.steps do
      local s = prof.steps[i]
      if s.to > search then
        local sp = s.spell
        if s.alt and not EN.Knows(sp) and EN.Knows(s.alt) then sp = s.alt end
        local r = prof.recipes[sp]
        if r then
          c.next = "с навыка " .. math.max(search, s.from) .. " (" .. s.from .. "-" .. s.to .. "): " .. r.name
          if endSkill >= maxRank and skill < maxRank and maxRank < prof.target then
            c.next = "выучи следующий ранг у тренера наложения чар; затем " .. c.next
          end
          if (s.rod or 0) > 0 then
            local craftedRod = bestRod
            for _, seg in ipairs(plan.segment or {}) do
              local rod, tier = isRodStep(prof, seg.step)
              if rod and tier > craftedRod then craftedRod = tier end
            end
            if s.rod > craftedRod then
              c.next = c.next .. " | нужен " .. EN.Name(prof.rods[s.rod].item)
            end
          end
        end
        break
      end
    end
  end
  return c
end

function EN.TooltipLines(plan)
  local lines = {}
  if plan.step and plan.recipe then
    if plan.formulaFallback then lines[#lines + 1] = EN.Formulas.note(plan.formulaFallback) end
    lines[#lines + 1] = "Навык " .. tostring(plan.skill) .. "/" .. tostring(plan.maxRank) .. ". Шаг " .. plan.step.from .. "-" .. plan.step.to
      .. ": " .. plan.recipe.name .. " x" .. tostring(plan.crafts)
    local mats = {}
    for _, rg in ipairs(plan.recipe.reagents) do
      mats[#mats + 1] = EN.Name(rg[1]) .. " " .. countOwned(plan, rg[1]) .. "/" .. (rg[2] * plan.crafts)
    end
    lines[#lines + 1] = "Материалы (есть/нужно): " .. table.concat(mats, ", ")
  end
  lines[#lines + 1] = "Распыление: ненужные зелёные, синие и эпические вещи. Надетые вещи, комплекты Outfitter и отмеченные «не продавать» остаются."
  return lines
end

-- Secure macro for a targeted spell on a bag item.
-- Cast an enchanting recipe via TradeSkill API (3.3.5a enchanting recipes are
-- TradeSkill entries, not spellbook spells, so /cast <recipe> silently does nothing).
function EN.DoCast(spell)
  EN.lastCastResult = nil
  if VP.InCombat() or VP.Safe(UnitCastingInfo, "player") or VP.Safe(UnitChannelInfo, "player") or VP.Safe(SpellIsTargeting) then
    EN.lastCastResult = "busy"
    return false
  end
  local prof = EN.Prof()
  local recipe = prof and prof.recipes and prof.recipes[spell]
  local n = tonumber((VP.Safe(GetNumTradeSkills))) or 0
  local line = VP.Safe(GetTradeSkillLine)
  local isEnch = line and prof and prof.skillNames and prof.skillNames[line] and true or false
  if n == 0 or not isEnch then
    EN.lastCastResult = "opened"
    if VP.Debug then
      VP.Debug.Add("ench DoCast: wait trade open spell=" .. tostring(spell) .. " line=" .. tostring(line) .. " num=" .. tostring(n))
    end
    return false
  end
  local function find()
    local i, _, avail = VP.Trade.FindSpell(spell)
    if i then return i, avail end
    local sname = VP.Safe(GetSpellInfo, spell)
    if sname then
      i, avail = VP.Trade.FindName(sname)
      if i then return i, avail end
    end
    if recipe and recipe.name then
      i, avail = VP.Trade.FindName(recipe.name)
      if i then return i, avail end
    end
    return nil, 0
  end
  local i, avail = find()
  if not i and ExpandTradeSkillSubClass then
    VP.Safe(ExpandTradeSkillSubClass, 0)
    i, avail = find()
  end
  if not i then
    EN.lastCastResult = "notfound"
    if VP.Debug then
      VP.Debug.Add("ench DoCast: recipe not found spell=" .. tostring(spell) .. " num=" .. tostring(n))
    end
    return false
  end
  local bags = {}
  if recipe and recipe.reagents then
    for _, rg in ipairs(recipe.reagents) do
      local have = tonumber((VP.Safe(GetItemCount, rg[1], false))) or 0
      bags[#bags + 1] = tostring(rg[1]) .. "=" .. tostring(have) .. "/" .. tostring(rg[2])
    end
  end
  VP.Safe(DoTradeSkill, i, 1)
  local targeting = VP.Safe(SpellCanTargetItem) and true or false
  EN.lastCastResult = targeting and "ok" or "notarget"
  if VP.Debug then
    VP.Debug.Add("ench DoCast: spell=" .. tostring(spell) .. " idx=" .. tostring(i)
      .. " avail=" .. tostring(avail) .. " target=" .. tostring(targeting)
      .. (#bags > 0 and (" mats=" .. table.concat(bags, ",")) or ""))
  end
  return targeting
end

-- Returns macroText, targetBag, targetSlot.
-- For enchanting recipes, SecureActionButton_OnClick runs the macro (which calls
-- DoTradeSkill -> SpellCanTargetItem() == true) and then applies it via target-bag1 / target-slot1.
function EN.Macro(d)
  if not d then return nil end
  if d.click == "enchde" and d.cand then
    local bag, slot = d.cand.bag, d.cand.slot
    local spell = VP.Safe(GetSpellInfo, 13262) or "Распыление"
    if not bag or not spell then return nil end
    -- Bags may have been sorted since the decision: never target a slot holding another item.
    local here = VP.Inventory.ItemID(VP.Safe(GetContainerItemLink, bag, slot))
    if here ~= d.cand.id then
      bag, slot = nil, nil
      VP.Inventory.EachSlot(function(b, sl, id)
        if not bag and id == d.cand.id then bag, slot = b, sl end
      end)
      if not bag then return nil end
    end
    return "/cast " .. spell .. "\n/use " .. tostring(bag) .. " " .. tostring(slot)
  end
  local prof = EN.Prof()
  local openName = VP.Safe(GetSpellInfo, prof and prof.openSpell or 7411) or "Наложение чар"
  local prefix = tradeOpen() and "" or ("/cast " .. openName .. "\n")
  -- 0.13.30: an open mailbox can stop the enchanting window from opening: close it first.
  if MailFrame and MailFrame.IsShown and MailFrame:IsShown() then prefix = "/run CloseMail()\n" .. prefix end
  if d.click == "enchenchant" and d.spell then
    local bag, slot = VP.UI.FindDesign(d.vellum)
    if not bag then return nil end
    return prefix .. "/run VibeProf.Enchant.DoCast(" .. tostring(d.spell) .. ")", bag, slot
  elseif d.click == "enchown" and d.invSlot and d.spell then
    return prefix .. "/run VibeProf.Enchant.DoCast(" .. tostring(d.spell) .. ")", nil, d.invSlot
  end
  return nil
end

VP.On("UNIT_SPELLCAST_FAILED", function(_, unit, spellName)
  if unit == "player" and VP.Debug then
    VP.Debug.Add("spell failed: " .. tostring(spellName))
  end
end)
VP.On("UNIT_SPELLCAST_FAILED_QUIET", function(_, unit, spellName)
  if unit == "player" and VP.Debug then
    VP.Debug.Add("spell failed quiet: " .. tostring(spellName))
  end
end)

-- Buying greens/blues to disenchant -----------------------------------------
-- EN.green = { mat, lots = {...}, scanned, waiting, classIndex }
EN.green = nil

local function classIndexByName(want)
  if not GetAuctionItemClasses then return nil end
  local names = { GetAuctionItemClasses() }
  for i, nm in ipairs(names) do
    if nm == want then return i end
  end
  return nil
end

-- Scan armor and weapon pages of green/blue quality; keep lots whose ilvl yields the needed mat.
function EN.ScanGreens(matID)
  if not VP.Auction.IsOpen() then return end
  local can = CanSendAuctionQuery and CanSendAuctionQuery()
  if not can then EN.green = EN.green or { mat = matID }; EN.green.queued = true; return end
  local g = EN.green
  if not g or g.mat ~= matID then g = { mat = matID, lots = {}, classes = {}, ci = 1 }; EN.green = g end
  if #g.classes == 0 then
    for _, nm in ipairs({ "Доспехи", "Оружие", "Armor", "Weapon" }) do
      local idx = classIndexByName(nm)
      if idx then g.classes[#g.classes + 1] = idx end
    end
  end
  local cls = g.classes[g.ci or 1]
  if not cls then g.scanned = true; return end
  QueryAuctionItems("", nil, nil, nil, cls, nil, g.page or 0, nil, nil)
  g.waiting = true
  g.sentAt = GetTime and GetTime() or 0
end

function EN.OnAuctionList()
  local g = EN.green
  if not g or not g.waiting then return end
  g.waiting = nil
  local n = tonumber((VP.Safe(GetNumAuctionItems, "list"))) or 0
  for i = 1, n do
    local name, _, count, quality, _, _, _, _, buyout = VP.Safe(GetAuctionItemInfo, "list", i)
    local link = VP.Safe(GetAuctionItemLink, "list", i)
    local id = VP.Inventory.ItemID(link)
    quality = tonumber(quality) or 0
    if id and (quality == 2 or quality == 3) and (tonumber(buyout) or 0) > 0 and (tonumber(count) or 1) == 1 then
      local _, _, _, ilvl = VP.Safe(GetItemInfo, link)
      local y = EN.YieldFor(tonumber(ilvl) or 0)
      if y and (y.dust == g.mat or y.extra == g.mat) then
        local _, ench, g1, g2, g3, g4 = VP.Inventory.LinkParts(link)
        if (ench or 0) == 0 and (g1 or 0) == 0 and (g2 or 0) == 0 and (g3 or 0) == 0 and (g4 or 0) == 0 then
          g.lots[#g.lots + 1] = { index = i, id = id, name = name, buyout = buyout, count = 1, unit = buyout, page = g.page or 0,
            yield = (y.dust == g.mat) and y.n or (y.en or 0.25) }
        end
      end
    end
  end
  g.ci = (g.ci or 1) + 1
  g.page = 0
  if g.classes[g.ci] then
    EN.ScanGreens(g.mat)
  else
    g.scanned = true
    table.sort(g.lots, function(a, b) return (a.buyout / a.yield) < (b.buyout / b.yield) end)
  end
  VP.RequestUpdate()
end
VP.On("AUCTION_ITEM_LIST_UPDATE", function() EN.OnAuctionList() end)

-- Best green lot if it is cheaper per needed mat than buying the mat, and within the cap.
function EN.CheaperGreen(prof, matID)
  local g = EN.green
  if not g or g.mat ~= matID or not g.scanned or #g.lots == 0 then return nil end
  local lot = g.lots[1]
  local matPrice = VP.Prices.ByID(prof, matID)
  if not matPrice then return nil end
  if lot.buyout / math.max(lot.yield, 0.1) >= matPrice then return nil end
  return lot
end

function EN.BuyGreen(lot)
  if db().enchDEOff or db().enchBuyGreensOff then return "Покупка зелёнок для распыления выключена." end
  if not VP.Auction.IsOpen() or not lot then return "Открой аукцион" end
  local d = db()
  d.enchGreenOK = d.enchGreenOK or {}
  if not d.enchGreenOK[lot.id] or lot.buyout > d.enchGreenOK[lot.id] then
    d.enchGreenOK[lot.id] = lot.buyout
    return "Подтверди покупку для распыления: " .. tostring(lot.name) .. " x1 за " .. VP.Money(lot.buyout) .. ". Нажми ЛКМ ещё раз."
  end
  -- Re-find the lot on the current page by name and price.
  local n = tonumber((VP.Safe(GetNumAuctionItems, "list"))) or 0
  for i = 1, n do
    local name, _, _, _, _, _, _, _, buyout = VP.Safe(GetAuctionItemInfo, "list", i)
    if name == lot.name and buyout == lot.buyout then
      PlaceAuctionBid("list", i, buyout)
      d.enchBought = d.enchBought or {}
      d.enchBought[lot.id] = true
      table.remove(EN.green.lots, 1)
      return "Куплено для распыления: " .. tostring(lot.name) .. ". Забери на почте."
    end
  end
  EN.green = nil
  return "Лот изменился: нажми ЛКМ, чтобы поискать снова."
end

-- 0.13.15: the game refused to disenchant the chosen item: blacklist it for this character.
local function deError(msg)
  local low = msg:lower()
  if low:find("нельзя распылить", 1, true) or low:find("cannot be disenchanted", 1, true)
    or low:find("can't be disenchanted", 1, true) then return true end
  if (low:find("распыл", 1, true) or low:find("disenchant", 1, true))
    and (low:find("навык", 1, true) or low:find("умение", 1, true) or low:find("skill", 1, true)) then return true end
  return false
end
EN.DEError = deError

VP.On("UI_ERROR_MESSAGE", function(_, msg)
  if type(msg) ~= "string" then return end
  local last = EN.lastDE
  if last and deError(msg) and (not GetTime or GetTime() - (last.at or 0) < 10) then
    local d = db()
    d.deBlocked = type(d.deBlocked) == "table" and d.deBlocked or {}
    d.deBlocked[last.id] = true
    local ench = VP.professions and VP.professions.ench
    if ench then ench._products = nil end
    if VP.Debug and VP.Debug.Add then
      VP.Debug.Add("DE нельзя: " .. tostring(last.name) .. " (" .. tostring(last.id) .. ", ilvl " .. tostring(last.ilvl) .. ", q " .. tostring(last.quality) .. ")")
    end
    EN.lastDE = nil
    EN.loggedDE = nil
    if VP.RequestUpdate then VP.RequestUpdate() end
  end
  local low = msg:lower()
  local own = EN.lastOwn
  if own and (not GetTime or GetTime() - (own.at or 0) < 10)
      and (low:find("нельзя наложить чары", 1, true) or low:find("cannot be enchanted", 1, true)
        or low:find("cannot enchant", 1, true) or low:find("неподходящая цель", 1, true)
        or low:find("invalid target", 1, true)) then
    EN.ownBlocked[tostring(own.slot) .. ":" .. tostring(own.spell)] = true
    if VP.Debug and VP.Debug.Add then
      VP.Debug.Add("ench own-gear blocked for session: slot=" .. tostring(own.slot) .. " spell=" .. tostring(own.spell) .. " (" .. tostring(own.item) .. ")")
    end
    EN.lastOwn = nil
    VP.RequestUpdate()
  end
  if low:find("не хватает компонент", 1, true) or low:find("не хватает реагент", 1, true) or low:find("недостаточно реагент", 1, true)
      or low:find("требуется реагент", 1, true) or low:find("reagents", 1, true) then
    if VP.Debug then VP.Debug.Add("ench: игра сообщила о нехватке реагентов, план пересчитан") end
    VP.RequestUpdate()
  end
end)
-- VibeAITools 0.12.0: earning by enchanting scrolls on vellum (characters with enchanting).
-- Profit = scroll price on the AH (after the 5% cut and the 24h deposit)
--          minus reagents and the vellum (vellum is AH-only in 3.3.5).
-- Scroll list: Data_Enchant.lua E.scrolls (ru.wowhead wotlk).

local VP = _G.VibeProf
local preferOrange -- 0.13.12, defined below EN.Build
local SE = {}
VP.ScrollEarn = SE

local function db() return VP.InitDB() end
local function ench() return VP.professions.ench end

function SE.HasEnchanting()
  local p = ench()
  return p and VP.Planner.GetSkill(p) and true or false
end

function SE.Enabled()
  if not SE.HasEnchanting() then return false end
  return db().earnScrolls ~= false
end

function SE.SetEnabled(v) db().earnScrolls = v and true or false end

local function bagCount(id)
  local c = VP.Safe(GetItemCount, id, false)
  if type(c) == "number" then return c end
  local n = 0
  VP.Inventory.EachSlot(function(_, _, iid, count) if iid == id then n = n + (count or 0) end end)
  return n
end
SE.BagCount = bagCount

-- Remember enchanting recipes seen in the enchanting window, including recipes
-- outside the leveling route (the normal scan only records route recipes).
function SE.ScanKnown()
  local p = ench()
  if not p or not TradeSkillFrame or not TradeSkillFrame:IsShown() then return end
  local line = VP.Safe(GetTradeSkillLine)
  if not line or not p.skillNames[line] then return end
  if VP.Safe(IsTradeSkillLinked) then return end
  local d = db()
  d.scrollKnown = d.scrollKnown or {}
  for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
    local _, kind = VP.Safe(GetTradeSkillInfo, i)
    if kind and kind ~= "header" and kind ~= "subheader" then
      local link = VP.Safe(GetTradeSkillRecipeLink, i)
      local spell = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
      if spell and p.scrolls and p.scrolls[spell] then d.scrollKnown[spell] = true end
    end
  end
end
VP.On("TRADE_SKILL_SHOW", function() pcall(SE.ScanKnown) end)
VP.On("TRADE_SKILL_UPDATE", function() pcall(SE.ScanKnown) end)

function SE.Knows(spell)
  local p = ench()
  if VP.Enchant and VP.Enchant.Knows and p.recipes[spell] and VP.Enchant.Knows(spell) then return true end
  local d = db()
  if d.scrollKnown and d.scrollKnown[spell] then return true end
  if VP.Earn and VP.Earn.VibeExportKnows and VP.Earn.VibeExportKnows(p, spell) then return true end
  return false
end

local function vellumFor(s)
  local p = ench()
  local req = s.req or 0
  if req ~= 35 and req ~= 60 then req = 0 end
  return p.vellum[s.kind or "armor"][req]
end
SE.VellumFor = vellumFor

local function price(id, name)
  name = name or VP.Safe(GetItemInfo, id) or (ench() and ench().items[id])
  if type(name) ~= "string" then return nil end
  return VP.Prices.ByName(name)
end

local function vendor(id)
  local _, _, _, _, _, _, _, _, _, _, v = VP.Safe(GetItemInfo, id)
  return tonumber(v) or 0
end

-- Available for crafting: bags minus what other characters reserved.
local function free(id)
  local have = bagCount(id)
  local reserved = (VP.Account and VP.Account.OthersNeed) and VP.Account.OthersNeed(id) or 0
  return math.max(0, have - (tonumber(reserved) or 0))
end

function SE.Evaluate(spell)
  local p = ench()
  local s = p.scrolls and p.scrolls[spell]
  if not s then return nil end
  local sell = VP.Earn.SellUnit(p, s.item)
  if not sell then
    local ref = price(s.item, s.name)
    if not ref then return nil end
    sell = math.floor(ref * (VP.Auction.SELL_UNDERCUT or 0.95))
  end
  local net = sell * VP.Sell.AH_CUT - VP.Sell.Deposit(s.item, 1, vendor(s.item))
  local vellum = vellumFor(s)
  local cost, missing, unknown = 0, {}, false
  local vprice = price(vellum)
  if not vprice then unknown = true else cost = cost + vprice end
  if bagCount(vellum) < 1 then missing[#missing + 1] = { id = vellum, count = 1 } end
  for _, rg in ipairs(s.reagents) do
    local rp = VP.Earn.BuyPrice(p, rg[1])
    if not rp then unknown = true else cost = cost + rp * rg[2] end
    local have = free(rg[1])
    if have < rg[2] then missing[#missing + 1] = { id = rg[1], count = rg[2] - have } end
  end
  if unknown then return nil end
  return { spell = spell, scroll = s, sell = sell, net = net, cost = cost, profit = net - cost, missing = missing, vellum = vellum }
end

function SE.Best()
  local p = ench()
  local candidates={}
  for spell in pairs(p.scrolls or {}) do
    if SE.Knows(spell) then
      local ev = SE.Evaluate(spell)
      if ev and VP.Earn.Profitable(ev.profit, ev.cost) then
        ev.item,ev.name=ev.scroll.item,ev.scroll.name
        ev.materials={{ev.vellum,1}}
        for _,rg in ipairs(ev.scroll.reagents) do ev.materials[#ev.materials+1]=rg end
        candidates[#candidates+1]=ev
      end
    end
  end
  table.sort(candidates,function(a,b) if a.profit~=b.profit then return a.profit>b.profit end return a.item<b.item end)
  SE.rotation=VP.EarnRotation.Plan(p,candidates)
  local rotation=SE.rotation
  local best=(VP.Auction.IsOpen() and rotation.buy) or rotation.ready or rotation.buy
  if best then
    local preparing=(VP.Auction.IsOpen() and rotation.buy) or (not rotation.ready and rotation.buy)
    best.missing=preparing and VP.EarnRotation.Missing(rotation) or {}
    best.count=best.ready
  end
  return best
end

local function name(id)
  return VP.Enchant.Name(id)
end

-- Decision or nil.
function SE.Decide(plan)
  if not VP.Earn.On() or not SE.Enabled() then return nil end
  SE.ScanKnown()
  local best = SE.Best()
  plan.scrollEarn = best
  if not best then
    if SE.rotation.complete and #SE.rotation.rows>0 then
      return {click="window",earn=true,scrollEarn=true,done=true,label="Чары: лимит запаса товаров ротации достигнут. Новые материалы не покупаю."}
    end
    return nil
  end
  local A = VP.Auction
  local sname = best.scroll.name
  if #best.missing == 0 then
    if VP.InCombat and VP.InCombat() then return nil end
    return { click = "enchenchant", spell = best.spell, vellum = best.vellum, earn = true, scrollEarn = true,
      label = "я изготовлю " .. sname .. " (прибыль ~" .. VP.Money(best.profit) .. ")",
      todo = "Сделай " .. sname .. "." }
  end
  local m = best.missing[1]
  local mname = name(m.id)
  if A.IsOpen() then
    if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
      return { click = "wait", earn = true, label = "Покупка подтверждается", todo = "Покупка подтверждается." }
    end
    local kind = A.NextClickKind(m.id)
    if kind == "unavailable" then return nil end
    local text
    if kind == "buy" and A.results and A.results[1] then
      local lot = A.results[1]
      text = "я куплю " .. mname .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout) .. " для " .. sname
    else
      text = "я найду на аукционе " .. mname .. " x" .. m.count .. " для " .. sname
    end
    return { click = kind == "buy" and "buy" or "search", buy = { id = m.id, count = m.count }, earn = true,
      label = text, todo = text }
  end
  local text = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. mname .. " x" .. m.count .. " для " .. sname .. " (прибыль ~" .. VP.Money(best.profit) .. ")"
  return { click = "window", earn = true, plannedBuy = { id = m.id, count = m.count }, label = text, todo = text }
end


-- 0.13.24: total remaining need of every material from the current skill to the route end.
-- Later steps count even if their formula is not learned yet or a rod/trainer boundary is ahead.
function EN.RouteReserve(plan)
  local prof = EN.Prof()
  local out = {}
  if not prof or not plan or plan.state ~= "level" then return out end
  local skill = tonumber(plan.skill) or 0
  local rodHave = rodTierOwned(plan)
  for _, st in ipairs(prof.steps or {}) do
    if st.to > skill and st.kind ~= "shatter" then
      local spell = st.spell
      if st.alt and not EN.Knows(spell) and EN.Knows(st.alt) then spell = st.alt end
      local r = prof.recipes[spell]
      if r then
        local rod = isRodStep(prof, st)
        local c
        if rod then
          c = ((st.rod or 0) > 0 and rodHave >= (st.rod or 0)) and 0 or 1
          for i, rd in ipairs(prof.rods or {}) do
            if rd.spell == spell and rodHave >= i then c = 0 end
          end
        else
          c = craftsToReach(r, math.max(skill, st.from), st.to)
        end
        if c > 0 then
          for _, rg in ipairs(r.reagents or {}) do out[rg[1]] = (out[rg[1]] or 0) + rg[2] * c end
          if usesScrolls(st, spell) then
            local req = st.req or 0
            if req ~= 35 and req ~= 60 then req = 0 end
            local vt = prof.vellum and prof.vellum[st.slot or "armor"]
            local v = vt and vt[req]
            if v then out[v] = (out[v] or 0) + c end
          end
        end
      end
    end
  end
  -- Currently chosen fallback or orange alternative.
  if (plan.orangeAlt or plan.formulaFallback) and plan.recipe then
    local c = math.max(1, tonumber(plan.crafts) or 1)
    for _, rg in ipairs(plan.recipe.reagents or {}) do out[rg[1]] = (out[rg[1]] or 0) + rg[2] * c end
  end
  return out
end

-- Sellable amount of a material in leveling mode: bags above the reserve not covered by bank/mail/transit.
-- Dust, essences and shards are never sold while any remaining step needs them.
function EN.SellableAmount(plan, id, bags)
  local reserve = EN.RouteReserve(plan)
  local need = tonumber(reserve[id]) or 0
  if need <= 0 then return bags end
  if VP.Earn and VP.Earn.Enchanting and VP.Earn.Enchanting[id] then return 0 end
  local elsewhere = n(plan.bank, id) + n(plan.mail, id) + n(plan.transit, id)
  return math.max(0, bags - math.max(0, need - elsewhere))
end


function EN.RemainingNeed(id)
  local p = VP.plan
  if not p or not p.enchMode then return 0 end
  if p.shoppingStages and (p.gross[id] or p.vellumGross[id]) then
    -- Purchases may be confirmed before the next UI refresh; use fresh stock.
    local stock = VP.Planner.InventoryPlan().owned
    local stage = VP.Shopping.StepNeeds(p.shoppingStages, "gross", p.need, stock)
    return n(stage, id)
  end
  local need = n(p.need, id)
  return need > 0 and need or n(p.buyNow, id)
end

VP.Modes.Attach("ench", {
  build = EN.Build, routeBuilder = EN.Build, remainingNeed = EN.RemainingNeed, decide = EN.Decide, flag = "ench", cacheTooltip = EN.CacheTooltip,
  holdSales = EN.ScrollBatchHold, sendMail = true, optionalNecklace = true,
  missingProfession = "У персонажа нет наложения чар",
  recordNeeds = function(plan) if VP.Account then VP.Account.RecordEnchNeeds(plan) end end,
})
VP.Actions.RegisterFamily("ench", "ench", {
  mode = "ench", perform = EN.Perform, arm = EN.ArmReplace,
  macro = function(d)
    if d.click == "enchde" or d.click == "enchenchant" or d.click == "enchown" then return EN.Macro(d) end
  end,
})
