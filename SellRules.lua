-- VibeAITools - Sell rules by mode (0.11.2)
-- Leveling (JC and enchanting tabs): sell only products this character can craft
-- with jewelcrafting or enchanting. Surplus route materials keep the old rules.
-- Earning: also sell gems and consumables that are not useful for either talent spec.
-- When unsure, keep the item.

local VP = _G.VibeProf
local SR = {}
VP.SellRules = SR

local function db() return VP.InitDB() end

function SR.IsEarn()
  return VP.Earn and VP.Earn.On and VP.Earn.On() and true or false
end

-- Keep marks ------------------------------------------------------------------
function SR.Kept(id)
  local d = db()
  return d.sellKeep and d.sellKeep[id] and true or false
end

function SR.SetKeep(id, on)
  local d = db()
  d.sellKeep = d.sellKeep or {}
  d.sellKeep[id] = on and true or nil
  if SR.InvalidateCache then SR.InvalidateCache() end
end

-- Crafted by this character ---------------------------------------------------
local producers
local function buildProducers()
  producers = {}
  local function add(id, prof, spell)
    if not id or not spell then return end
    producers[id] = producers[id] or {}
    table.insert(producers[id], { prof = prof, spell = spell })
  end
  local jc = VP.professions and VP.professions.jc
  for spell, r in pairs(jc and jc.recipes or {}) do
    if type(r) == "table" then add(r.item, "jc", spell) end
  end
  for _, c in ipairs(VP.EarnCuts or {}) do add(c.item, "jc", c.spell) end
  if VP.Earn and VP.Earn.AllCuts then
    for _, c in ipairs(VP.Earn.AllCuts()) do add(c.item, "jc", c.spell) end
  end
  local ench = VP.professions and VP.professions.ench
  for _, rod in ipairs(ench and ench.rods or {}) do add(rod.item, "ench", rod.spell) end
  for spell, r in pairs(ench and ench.recipes or {}) do
    if type(r) == "table" then add(r.item, "ench", spell) end
  end
  local bs = VP.professions and VP.professions.bs
  for spell, r in pairs(bs and bs.recipes or {}) do
    if type(r) == "table" then add(r.item, "bs", spell) end
  end
end

-- true, false, or nil when the recipe list has not been seen yet.
local function knows(profKey, spell)
  if VP.Safe(IsSpellKnown, spell) then return true end
  local prof = VP.professions[profKey]
  if prof and VP.Earn and VP.Earn.VibeExportKnows and VP.Earn.VibeExportKnows(prof, spell) then return true end
  if profKey == "ench" and VP.Enchant and VP.Enchant.Knows then return VP.Enchant.Knows(spell) and true or false end
  if VP.Planner and VP.Planner.KnowsRecipe and prof then
    local k = VP.Planner.KnowsRecipe(prof, spell)
    if k == true then return true end
    if k == false then return false end
  end
  return nil
end

local function isEarnOnlyCut(id)
  for _, c in ipairs(VP.EarnCuts or {}) do
    if c.item == id then
      local jc = VP.professions and VP.professions.jc
      for _, r in pairs(jc and jc.recipes or {}) do
        if type(r) == "table" and r.item == id then return false end
      end
      return true
    end
  end
  return false
end

-- true / false if the item is a jewelcrafting or enchanting product; nil if it is not one.
function SR.CraftableProduct(id)
  if not producers then buildProducers() end
  local list = producers[id]
  if not list then return nil end
  local unknown = false
  for _, p in ipairs(list) do
    local k = knows(p.prof, p.spell)
    if k == true then return true end
    if k == nil then unknown = true end
  end
  if unknown then return nil end
  return false
end

-- Enchanting scrolls: match the scroll to an enchanting recipe by name.
local scrollSpell
local function norm(s)
  s = tostring(s or ""):lower()
  s = s:gsub("свиток чар для ", ""):gsub("свиток: ", ""):gsub("чары для ", "")
  s = s:gsub("[%s:%-]+", " ")
  return s
end
function SR.ScrollCraftable(name)
  if type(name) ~= "string" or name:sub(1, #"Свиток") ~= "Свиток" then return nil end
  if not scrollSpell then
    scrollSpell = {}
    local ench = VP.professions and VP.professions.ench
    for spell, r in pairs(ench and ench.recipes or {}) do
      if type(r) == "table" and r.name then scrollSpell[norm(r.name)] = spell end
    end
  end
  local spell = scrollSpell[norm(name)]
  if not spell then return nil end
  return knows("ench", spell)
end

-- Specs -----------------------------------------------------------------------
SR.SPEC_NAMES = {
  WARRIOR = { "Оружие", "Неистовство", "Защита" },
  PALADIN = { "Свет", "Защита", "Возмездие" },
  HUNTER = { "Повелитель зверей", "Стрельба", "Выживание" },
  ROGUE = { "Ликвидация", "Бой", "Скрытность" },
  PRIEST = { "Послушание", "Свет", "Тьма" },
  DEATHKNIGHT = { "Кровь", "Лед", "Нечестивость" },
  SHAMAN = { "Стихии", "Совершенствование", "Исцеление" },
  MAGE = { "Тайная магия", "Огонь", "Лед" },
  WARLOCK = { "Колдовство", "Демонология", "Разрушение" },
  DRUID = { "Баланс", "Сила зверя", "Исцеление" },
}

-- Role per class and talent tab.
local ROLE = {
  WARRIOR = { "melee", "melee", "tank" },
  PALADIN = { "heal", "tank", "melee" },
  HUNTER = { "ranged", "ranged", "ranged" },
  ROGUE = { "melee", "melee", "melee" },
  PRIEST = { "heal", "heal", "caster" },
  DEATHKNIGHT = { "tank", "melee", "melee" },
  SHAMAN = { "caster", "melee", "heal" },
  MAGE = { "caster", "caster", "caster" },
  WARLOCK = { "caster", "caster", "caster" },
  DRUID = { "caster", "melee", "heal" },
}

local ROLE_STATS = {
  tank = { sta = true, def = true, dodge = true, parry = true, exp = true, hit = true, block = true, blockval = true, str = true, agi = true, armor = true },
  melee = { str = true, agi = true, ap = true, crit = true, hit = true, exp = true, arp = true, haste = true },
  ranged = { agi = true, ap = true, crit = true, hit = true, arp = true, haste = true, int = true, mp5 = true },
  caster = { int = true, sp = true, spi = true, crit = true, hit = true, haste = true, spp = true, mp5 = true },
  heal = { int = true, sp = true, spi = true, crit = true, haste = true, mp5 = true },
}

-- Returns list of { name = spec name, role = role }, and a text like "Защиту и Неистовство" is built by caller.
function SR.Specs()
  local _, class = VP.Safe(UnitClass, "player")
  if not class or not ROLE[class] then return nil, class end
  local groups = tonumber((VP.Safe(GetNumTalentGroups, false, false))) or 1
  local out, seen = {}, {}
  for g = 1, math.max(1, math.min(groups, 2)) do
    local best, bestPts = nil, 0
    for tab = 1, 3 do
      local _, _, pts = VP.Safe(GetTalentTabInfo, tab, false, false, g)
      pts = tonumber(pts) or 0
      if pts > bestPts then best, bestPts = tab, pts end
    end
    if best and not seen[best] then
      seen[best] = true
      out[#out + 1] = { tab = best, name = SR.SPEC_NAMES[class][best], role = ROLE[class][best], group = g }
    end
  end
  return out, class
end

-- Tooltip ---------------------------------------------------------------------
local tip
function SR.TooltipLines(bag, slot)
  if not CreateFrame or not UIParent then return nil end
  if not tip then
    tip = CreateFrame("GameTooltip", "VibeAIToolsSellScanTip", nil, "GameTooltipTemplate")
  end
  local ok = pcall(function()
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetBagItem(bag, slot)
  end)
  if not ok then return nil end
  local lines = {}
  local n = tip.NumLines and tip:NumLines() or 0
  for i = 1, n do
    local fs = _G["VibeAIToolsSellScanTipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" then lines[#lines + 1] = t end
  end
  return lines
end

-- Stat keywords, longest / most specific first.
local STATS = {
  { "проникающей способностью заклинаний", "spp" },
  { "проникающая способность заклинаний", "spp" },
  { "силе заклинаний", "sp" },
  { "сила заклинаний", "sp" },
  { "силе атаки", "ap" },
  { "сила атаки", "ap" },
  { "бронепробива", "arp" },
  { "критического удара", "crit" },
  { "меткости", "hit" },
  { "скорости", "haste" },
  { "мастерству", "exp" },
  { "мастерства", "exp" },
  { "защиты", "def" },
  { "уклонения", "dodge" },
  { "парирования", "parry" },
  { "блокирования щитом", "blockval" },
  { "блок щитом", "blockval" },
  { "блокирования", "block" },
  { "устойчивости", "resil" },
  { "маны раз в 5", "mp5" },
  { "маны каждые 5", "mp5" },
  { "восполнение маны", "mp5" },
  { "выносливости", "sta" },
  { "ловкости", "agi" },
  { "интеллекту", "int" },
  { "духу", "spi" },
  { "силе", "str" },
  { "броне", "armor" },
  { "броня", "armor" },
}

-- Stats found in tooltip lines. Returns set, and whether any stat-like line was seen.
function SR.StatsFromLines(lines)
  local set, any = {}, false
  for _, line in ipairs(lines or {}) do
    local l = line:lower()
    if l:find("%+%d") or l:find("рейтинг") or l:find("показател") or l:find("увеличение") or l:find("увеличивает") or l:find("восполнение") then
      for _, s in ipairs(STATS) do
        if l:find(s[1], 1, true) then
          set[s[2]] = true
          any = true
          -- "+10 к силе заклинаний" must not also count as strength; remove the matched text.
          l = l:gsub(s[1], " ")
        end
      end
    end
  end
  return set, any
end

local defaultTooltipLines = SR.TooltipLines
local origUnitClass = _G.UnitClass
local sellableCache = {}
local equippedCache = nil
local specsCache = nil

function SR.InvalidateCache()
  sellableCache = {}
  equippedCache = nil
  specsCache = nil
end

for _, ev in ipairs({ "BAG_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED" }) do
  VP.On(ev, SR.InvalidateCache)
end

local function canUseCrossCache()
  return SR.TooltipLines == defaultTooltipLines and _G.UnitClass == origUnitClass
end

local function socketedGems()
  local set = {}
  for slot = 1, 19 do
    local link = VP.Safe(GetInventoryItemLink, "player", slot)
    if type(link) == "string" then
      local _, _, g1, g2, g3, g4 = VP.Inventory.LinkParts(link)
      for _, g in ipairs({ g1 or 0, g2 or 0, g3 or 0, g4 or 0 }) do
        if g and g > 0 then set[g] = true end
      end
      if GetItemGem then
        for gi = 1, 3 do
          local _, glink = VP.Safe(GetItemGem, link, gi)
          if type(glink) == "string" then
            local gid = VP.Inventory.ItemID(glink)
            if gid then set[gid] = true end
          end
        end
      end
    end
  end
  return set
end
SR.SocketedGems = socketedGems

local function getEquippedGems(passCtx)
  if passCtx and passCtx.equipped then return passCtx.equipped end
  if canUseCrossCache() and equippedCache then return equippedCache end
  local set = socketedGems()
  if canUseCrossCache() then equippedCache = set end
  if passCtx then passCtx.equipped = set end
  return set
end

local function getSpecs(passCtx)
  if passCtx and passCtx.specs ~= nil then return passCtx.specs end
  if canUseCrossCache() and specsCache ~= nil then return specsCache end
  local sp = SR.Specs()
  if canUseCrossCache() then specsCache = sp or false end
  if passCtx then passCtx.specs = sp or false end
  return sp
end

local function isDragonEyeCut(id)
  if not id then return false end
  for _, c in ipairs(VP.Earn and VP.Earn.AllCuts and VP.Earn.AllCuts() or {}) do
    if c.item == id and c.gem == 42225 then return true end
  end
  return false
end

local function isSoulboundStack(st)
  if isDragonEyeCut(st.id) then return true end
  local lines = SR.TooltipLines(st.bag, st.slot)
  for _, l in ipairs(lines or {}) do
    if l == "Персональный предмет" or l == "Soulbound" then return true end
  end
  return false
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

local KEEP_CLASSES = { ["Доспехи"] = true, ["Оружие"] = true, ["Задание"] = true, ["Armor"] = true, ["Weapon"] = true, ["Quest"] = true }
local SELL_CLASSES = { ["Самоцветы"] = true, ["Gem"] = true, ["Расходуемые"] = true, ["Consumable"] = true }

-- Earn decision for a gem or consumable.
-- Returns sell (boolean), reason (text).
function SR.EarnSellable(st, passCtx)
  local id = st.id
  if SR.Kept(id) then return false, "отмечен «не продавать»" end
  local link = VP.Safe(GetContainerItemLink, st.bag, st.slot)
  local useCache = canUseCrossCache()
  local ckey = useCache and (tostring(st.bag) .. ":" .. tostring(st.slot) .. ":" .. tostring(link or id)) or nil
  if ckey and sellableCache[ckey] then
    local c = sellableCache[ckey]
    return c[1], c[2]
  end
  local function ret(ok, why)
    if ckey then sellableCache[ckey] = { ok, why } end
    return ok, why
  end
  local name, _, _, _, _, class = VP.Safe(GetItemInfo, link or id)
  if not class then return ret(false, "нет данных о предмете") end
  if KEEP_CLASSES[class] then return ret(false, "экипировка или задание") end
  if not SELL_CLASSES[class] then return ret(false, "не камень и не расходуемый предмет") end
  if inOutfitter(link) then return ret(false, "в комплекте Outfitter") end
  local lines = SR.TooltipLines(st.bag, st.slot)
  if not lines or #lines == 0 then return ret(false, "подсказка предмета недоступна") end
  for _, l in ipairs(lines) do
    if l == "Персональный предмет" or l == "Soulbound" then return ret(false, "персональный предмет") end
    if l:find("Задание", 1, true) and l:len() < 30 then return ret(false, "предмет для задания") end
  end
  if (class == "Самоцветы" or class == "Gem") then
    local sock = getEquippedGems(passCtx)
    if sock[id] then return ret(false, "такой же камень уже стоит в экипировке") end
  end
  local stats, any = SR.StatsFromLines(lines)
  if not any then
    -- Health/mana potions, food and other consumables without stats stay.
    return ret(false, "характеристики не распознаны")
  end
  local specs = getSpecs(passCtx)
  if not specs or specs == false or #specs == 0 then return ret(false, "специализация не определена") end
  for _, sp in ipairs(specs) do
    local useful = ROLE_STATS[sp.role] or {}
    for stat in pairs(stats) do
      if useful[stat] then return ret(false, "подходит под " .. tostring(sp.name)) end
    end
  end
  local names = {}
  for _, sp in ipairs(specs) do names[#names + 1] = sp.name end
  local text = table.concat(names, " и ")
  return ret(true, "не подходит под " .. text)
end

-- Leveling decision for one stack. Returns true if it may be offered for sale.
function SR.LevelingAllowed(st)
  if SR.Kept(st.id) then return false, "отмечен «не продавать»" end
  if st.scroll then
    local c = SR.ScrollCraftable(st.name)
    if c == false then return false, "этот свиток персонаж сделать не может" end
    return true
  end
  local c = SR.CraftableProduct(st.id)
  if c == false then return false, "персонаж не может сделать этот предмет" end
  -- Cuts outside the leveling route (epic gems) are sold only when the recipe is known.
  if st.earnCut and c ~= true then return false, "персонаж не может сделать этот предмет" end
  if c == nil and isEarnOnlyCut(st.id) then return false, "неизвестно, может ли персонаж сделать этот предмет" end
  return true
end

SR.logged = {}
local function logKeep(st, why)
  local key = tostring(st.id) .. ":" .. tostring(why)
  if SR.logged[key] then return end
  SR.logged[key] = true
  if VP.Debug and VP.Debug.Add then
    VP.Debug.Add("продажа: не предлагаю " .. tostring(st.name or st.id) .. " (" .. tostring(why) .. ")")
  end
end

-- Filter a list of sale stacks according to the current mode.
function SR.Filter(list, noExtra)
  if type(list) ~= "table" then return list end
  local earn = SR.IsEarn()
  local passCtx = {}
  local out, seen = {}, {}
  for _, st in ipairs(list) do
    local ok, why = SR.LevelingAllowed(st)
    if st.rawEarn and earn then
      ok = not SR.Kept(st.id)
      why = not ok and "отмечен «не продавать»" or nil
    elseif earn and not SR.Kept(st.id) then
      -- 0.13.6: crafted earn cuts whose recipe this character knows are always sellable (unless soulbound),
      -- even if their stats match the character's specs. Unknown/bought gems are judged by spec usefulness.
      local class = select(6, VP.Safe(GetItemInfo, st.id))
      if st.earnCut and ok == true then
        if isSoulboundStack(st) then
          ok, why = false, "персональный предмет"
        end
      elseif st.earnCut or class == "Самоцветы" or class == "Gem" then
        ok, why = SR.EarnSellable(st, passCtx)
        if ok then st.sellWhy = why end
      elseif ok == false and why == "отмечен «не продавать»" then
        ok = false
      else
        ok = true
      end
    end
    if ok then
      out[#out + 1] = st
      seen[tostring(st.bag) .. ":" .. tostring(st.slot)] = true
    else
      logKeep(st, why)
    end
  end
  if earn and not noExtra then
    -- Gems and consumables in bags that are not useful for either spec.
    for bag = 0, (NUM_BAG_SLOTS or 4) do
      local slots = tonumber((VP.Safe(GetContainerNumSlots, bag))) or 0
      for slot = 1, slots do
        local key = tostring(bag) .. ":" .. tostring(slot)
        if not seen[key] then
          local link = VP.Safe(GetContainerItemLink, bag, slot)
          local id = VP.Inventory.ItemID(link)
          if id then
            local _, count, locked = VP.Safe(GetContainerItemInfo, bag, slot)
            local st = { id = id, bag = bag, slot = slot, count = tonumber(count) or 1, sell = tonumber(count) or 1,
              partial = false, locked = (locked and locked ~= 0) and true or false, earnExtra = true,
              name = (VP.Safe(GetItemInfo, link)) or tostring(id) }
            if not st.locked then
              local ok, why = SR.EarnSellable(st, passCtx)
              if ok then
                st.sellWhy = why
                out[#out + 1] = st
                seen[key] = true
              end
            end
          end
        end
      end
    end
  end
  -- Kept marks apply in every mode.
  local final = {}
  local cookReserved = VP.CookDaily and VP.CookDaily.Reserved() or {}
  local necklace = VP.Necklace and VP.plan and VP.Necklace.Status(VP.plan) or nil
  local gemBudget
  for _, st in ipairs(out) do
    if SR.Kept(st.id) then logKeep(st, "отмечен «не продавать»")
    elseif cookReserved[st.id] then logKeep(st, "нужно для ежедневки кулинарии")
    elseif necklace and (st.id == VP.Necklace.damaged or st.id == VP.Necklace.product) then
      logKeep(st, "нужно для задания «Починка ожерелья»")
    elseif necklace and necklace.repairs > 0 and st.id == VP.Necklace.gem then
      if gemBudget == nil then
        gemBudget = math.max(0, necklace.bags - necklace.repairs - necklace.other)
      end
      local amount = tonumber(st.sell or st.count) or 0
      if st.slots or amount > gemBudget then
        logKeep(st, "нужно для задания «Починка ожерелья»")
      else
        gemBudget = gemBudget - amount
        final[#final + 1] = st
      end
    else final[#final + 1] = st end
  end
  return final
end

-- VibeAITools 0.12.14: illiquid items. Shared across the account per realm,
-- stored beside the liquidity statistics.
function SR.IlliquidBlock(id)
  local E = VP.Earn
  if not id or not E or not E.IlliquidStates then return nil end
  local a = VibeAIToolsAccountDB
  if type(a) ~= "table" or type(a.liquidity) ~= "table" then return nil end
  local st = E.IlliquidStates()[id]
  if type(st) ~= "table" then return nil end
  if st.decision == "vendor" or st.decision == "hold" then return st.decision end
  if (tonumber(st.failed) or 0) >= 3 then return "ask" end
  return nil
end

function SR.ItemLabel(id)
  local E = VP.Earn
  local st = E and E.IlliquidStates and E.IlliquidStates()[id]
  local n = VP.Safe(GetItemInfo, id)
  if type(n) == "string" and n ~= "" then return n end
  if st and st.name then return st.name end
  return VP.Planner.ItemName(nil, id)
end

function SR.IlliquidText(id)
  local block = SR.IlliquidBlock(id)
  local name = tostring(SR.ItemLabel(id))
  local st = VP.Earn.IlliquidStates()[id] or {}
  if block == "vendor" then return name .. ": неликвид, продай любому торговцу." end
  if block == "hold" then return name .. ": не выставляю на аукцион. Вернуть можно в окне VibeAITools (ПКМ) -> Общие -> Продажа и сумки." end
  local n = tonumber(st.failed) or 3
  local times = (n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14)) and "раза" or "раз"
  return name .. " неликвиден: " .. n .. " " .. times .. " вернулся с аукциона, не продался"
end

function SR.Postable(list)
  if type(list) ~= "table" then return list end
  local E = VP.Earn
  if not E or not E.HasIlliquid or not E.HasIlliquid() then return list end
  local out = {}
  for _, st in ipairs(list) do
    if not SR.IlliquidBlock(st.id) then out[#out + 1] = st end
  end
  return out
end

function SR.HasVendorPrice(id)
  return (tonumber(VP.Sell.VendorPrice(id)) or 0) > 0
end

-- choice: "retry", "vendor", "hold", "undo".
function SR.DecideIlliquid(id, choice)
  if not id then return false end
  local states = VP.Earn.IlliquidStates()
  local st = states[id]
  if type(st) ~= "table" then st = { failed = 0 } end
  if choice == "vendor" and not SR.HasVendorPrice(id) then choice = "hold" end
  if choice == "vendor" or choice == "hold" then
    st.decision = choice
    st.failed = 0
    st.name = SR.ItemLabel(id)
    states[id] = st
  elseif choice == "retry" or choice == "undo" then
    states[id] = nil
  else
    return false
  end
  local A = VP.Auction
  if A and A.pendingPost == id and choice ~= "retry" and choice ~= "undo" then A.pendingPost = nil end
  if VP.Debug then VP.Debug.Add("неликвид: " .. tostring(SR.ItemLabel(id)) .. " -> " .. tostring(choice)) end
  if VP.IsActive() then VP.Refresh() end
  local UI = VP.UI
  if UI and UI.window and UI.RefreshOptions and UI.window:IsShown() then UI.RefreshOptions() end
  return true
end

function SR.IlliquidDecisions()
  local out = {}
  if not VP.Earn or not VP.Earn.IlliquidStates then return out end
  for id, st in pairs(VP.Earn.IlliquidStates()) do
    if type(st) == "table" and (st.decision == "vendor" or st.decision == "hold") then
      out[#out + 1] = { id = id, decision = st.decision, name = tostring(SR.ItemLabel(id)) }
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- Every stack the addon could post in the current mode, before illiquid filtering.
function SR.AllPostCandidates(plan)
  local S = VP.Sell
  local out, seen = {}, {}
  if not S or not plan then return out end
  local function add(list)
    for _, st in ipairs(list or {}) do
      local key = tostring(st.bag) .. ":" .. tostring(st.slot)
      if st.id and st.bag and st.slot and not seen[key] and not st.locked then
        seen[key] = true
        out[#out + 1] = st
      end
    end
  end
  add((S.Surplus(plan)))
  add(S.AllAHStacks(plan))
  if VP.Earn and VP.Earn.On() then add(VP.Earn.SaleStacks(plan, {})) end
  if VP.Enchant and VP.Enchant.ScrollStacks then add(SR.Filter(VP.Enchant.ScrollStacks(), true)) end
  return out
end

-- Saleable surplus to vendor after the user's explicit choice.
function SR.IlliquidVendorStacks(plan)
  local out = {}
  local any = false
  for _, d in ipairs(SR.IlliquidDecisions()) do
    if d.decision == "vendor" then any = true; break end
  end
  if not any or not plan then return out end
  local S = VP.Sell
  local candidates = {}
  local seen = {}
  local function add(list)
    for _, st in ipairs(list or {}) do
      if st.id and SR.IlliquidBlock(st.id) == "vendor" and st.bag and st.slot and not st.locked then
        local key = tostring(st.bag) .. ":" .. tostring(st.slot)
        if not seen[key] then
          seen[key] = true
          candidates[#candidates + 1] = st
        end
      end
    end
  end
  local ah, vend = S.Surplus(plan)
  add(ah); add(vend)
  if VP.professions.jc and plan.prof ~= VP.professions.jc and VP.Planner.GetSkill(VP.professions.jc) then
    local ja, jv = S.Surplus(VP.Planner.Build("jc"))
    add(ja); add(jv)
  end
  add(S.AllAHStacks(plan))
  if VP.Earn then
    if VP.professions.jc then
      local extra = {}
      for _, st in ipairs(VP.Earn.CutStacks(VP.professions.jc)) do
        if SR.IlliquidBlock(st.id) == "vendor" and not S.JCRouteNeeds(st.id, plan.prof == VP.professions.jc and plan or nil) then
          extra[#extra + 1] = st
        end
      end
      for _, st in ipairs(VP.Earn.EnchantingStacks()) do
        if SR.IlliquidBlock(st.id) == "vendor" then
          local need = plan.enchMode and plan.need and tonumber(plan.need[st.id]) or 0
          if need <= 0 then extra[#extra + 1] = st end
        end
      end
      add(SR.Filter(extra, true))
    end
    if VP.Earn.RawPlan and VP.Earn.On() then
      local rp = VP.Earn.RawPlan(plan)
      add(SR.Filter(rp.vendor, true)); add(SR.Filter(rp.sales, true))
    end
  end
  if VP.Enchant and VP.Enchant.ScrollStacks then add(SR.Filter(VP.Enchant.ScrollStacks(), true)) end
  local prot = S.Protected(plan.prof)
  for _, st in ipairs(candidates) do
    if not prot[st.id] and not SR.Kept(st.id) and SR.HasVendorPrice(st.id) then out[#out + 1] = st end
  end
  return out
end
