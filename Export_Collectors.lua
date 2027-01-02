-- VibeExport - Collectors
-- Gathers character data from the WoW 3.3.5a API into plain Lua tables.
-- Every API call is guarded so a missing/odd return value never breaks the export.

local VE = _G.VibeExport
local C = {}
VE.Collectors = C

local Safe = VE.Safe

-- Hidden scanning tooltip -----------------------------------------------------

local scanTip
local function getScanTip()
  if scanTip then return scanTip end
  local ok, tip = pcall(CreateFrame, "GameTooltip", "VibeExportScanTooltip", nil, "GameTooltipTemplate")
  if ok and tip then
    scanTip = tip
    pcall(scanTip.SetOwner, scanTip, WorldFrame or UIParent, "ANCHOR_NONE")
  end
  return scanTip
end

-- Read all lines of the scanning tooltip after it has been filled.
-- Returns array of { left=, right=, r=, g=, b=, hasTexture= }
local function readTipLines()
  local lines = {}
  if not scanTip then return lines end
  local n = Safe(scanTip.NumLines, scanTip) or 0
  for i = 1, n do
    local left = _G["VibeExportScanTooltipTextLeft" .. i]
    local right = _G["VibeExportScanTooltipTextRight" .. i]
    local lt = left and Safe(left.GetText, left) or nil
    local rt = right and Safe(right.GetText, right) or nil
    local r, g, b
    if left then r, g, b = Safe(left.GetTextColor, left) end
    if lt then
      table.insert(lines, {
        index = i,
        left = lt,
        right = rt,
        r = r, g = g, b = b,
        hasTexture = lt:find("|T") ~= nil,
        text = VE.StripEscapes(lt),
      })
    end
  end
  return lines
end

-- Fill the scanning tooltip. mode: "inventory" (slot), "bag" (bag, slot), "link" (hyperlink)
local function scanTooltip(mode, a, b)
  local tip = getScanTip()
  if not tip then return {} end
  pcall(tip.SetOwner, tip, WorldFrame or UIParent, "ANCHOR_NONE")
  pcall(tip.ClearLines, tip)
  -- 3.3.5 stores gem and socket icons in separate tooltip textures.
  for i = 1, 10 do
    local tex = _G["VibeExportScanTooltipTexture" .. i]
    if tex and tex.SetTexture then pcall(tex.SetTexture, tex, "") end
  end
  local ok
  if mode == "inventory" then
    ok = pcall(tip.SetInventoryItem, tip, "player", a)
  elseif mode == "bag" then
    ok = pcall(tip.SetBagItem, tip, a, b)
  elseif mode == "link" then
    ok = pcall(tip.SetHyperlink, tip, a)
  end
  if not ok then return {} end
  local lines = readTipLines()
  lines.socketTextures = {}
  for i = 1, 10 do
    local tex = _G["VibeExportScanTooltipTexture" .. i]
    if tex and tex.GetTexture then
      local texture = Safe(tex.GetTexture, tex)
      if type(texture) == "string" and texture ~= "" then
        table.insert(lines.socketTextures, texture)
      end
    end
  end
  return lines
end
C.ScanTooltip = scanTooltip

-- Socket / enchant helpers ------------------------------------------------------

local SOCKET_ORDER = { "meta", "red", "yellow", "blue", "prismatic", "unknown" }

local SOCKET_TYPES = {
  meta = { names = { "Meta Socket", "Особое гнездо", "Мета-гнездо" }, globals = { "EMPTY_SOCKET_META" } },
  red = { names = { "Red Socket", "Красное гнездо" }, globals = { "EMPTY_SOCKET_RED" } },
  yellow = { names = { "Yellow Socket", "Желтое гнездо", "Жёлтое гнездо" }, globals = { "EMPTY_SOCKET_YELLOW" } },
  blue = { names = { "Blue Socket", "Синее гнездо" }, globals = { "EMPTY_SOCKET_BLUE" } },
  prismatic = { names = { "Prismatic Socket", "Бесцветное гнездо", "Радужное гнездо", "Призматическое гнездо", "Универсальное гнездо" },
    globals = { "EMPTY_SOCKET_PRISMATIC", "EMPTY_SOCKET_NO_COLOR" } },
  unknown = { names = {}, globals = {} },
}

local function trim(t)
  return (tostring(t or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function textureSocket(texture)
  if type(texture) ~= "string" then return nil end
  local color = texture:lower():match("ui%-emptysocket%-(%a+)")
  if not color then return nil end
  if color == "white" or color == "nocolor" then return "prismatic" end
  if SOCKET_TYPES[color] then return color end
  return "unknown"
end

local function emptySocketTypeFromLine(line)
  if (line.index or 2) == 1 then return nil end
  local t = trim(VE.StripEscapes(line.text or ""))
  local tex = textureSocket(line.left)
  if tex and tex ~= "unknown" then return tex end
  for _, key in ipairs(SOCKET_ORDER) do
    local def = SOCKET_TYPES[key]
    local function matches(name)
      if type(name) ~= "string" or name == "" then return false end
      if t:lower() == name:lower() then return true end
      return t:sub(1, #name) == name and t:sub(#name + 1):match("^%s*%(") ~= nil
    end
    for _, name in ipairs(def.names) do
      if matches(name) then return key end
    end
    for _, global in ipairs(def.globals) do
      local localized = _G[global]
      if type(localized) == "string" and matches(trim(VE.StripEscapes(localized))) then return key end
    end
  end
  return tex
end

local function isGreen(line)
  return line.r and line.g and line.b and line.g > 0.8 and line.r < 0.3 and line.b < 0.3
end

local USE_PREFIXES = { "^Use:", "^Использование:", "^Chance on hit:", "^Шанс при попадании:",
  "^Equip:", "^Если на персонаже:", "^Комплект", "^Set:", "^%(%d+%) Set:", "^Требуется", "^Requires" }

local function startsWithAny(t, list)
  for _, p in ipairs(list) do
    if t:find(p) then return true end
  end
  return false
end

local function isSocketBonus(t)
  return t:find("^Socket Bonus:") or t:find("^При соответствии цвета:") or t:find("^Бонус гнезда:")
    or t:find("^Бонус за соответствие цвета:") or t:find("^Бонус соответствия цвета:")
end

-- Analyze tooltip lines of an item: enchant lines, empty sockets, socket bonus, set name.
local function analyzeItemLines(lines, parsed)
  local res = { enchantLines = {}, emptySockets = {}, gems = {} }
  for _, line in ipairs(lines) do
    local t = trim(VE.RemoveSocketHint(line.text or ""))
    local sock = emptySocketTypeFromLine(line)
    if sock then
      table.insert(res.emptySockets, sock)
    elseif t == "" then
      -- Socketing instructions carry no item data.
    elseif isSocketBonus(t) then
      res.socketBonus = t
    elseif line.hasTexture then
      table.insert(res.gems, t)
    elseif isGreen(line) and (line.index or 1) > 1 and not startsWithAny(t, USE_PREFIXES) then
      table.insert(res.enchantLines, t)
    end
    if not res.itemLevel then
      local il = t:match("^Item Level (%d+)") or t:match("^Уровень предмета: (%d+)")
      if il then res.itemLevel = tonumber(il) end
    end
  end

  -- Separate socket textures supplement text detection without duplicating it.
  local textureCounts, textCounts = {}, {}
  for _, texture in ipairs(lines.socketTextures or {}) do
    local color = textureSocket(texture)
    if color then textureCounts[color] = (textureCounts[color] or 0) + 1 end
  end
  for _, color in ipairs(res.emptySockets) do textCounts[color] = (textCounts[color] or 0) + 1 end
  for _, color in ipairs(SOCKET_ORDER) do
    for _ = (textCounts[color] or 0) + 1, textureCounts[color] or 0 do
      table.insert(res.emptySockets, color)
    end
  end
  return res
end

local EMPTY_SOCKET_STATS = {
  { "EMPTY_SOCKET_META", "meta" },
  { "EMPTY_SOCKET_RED", "red" },
  { "EMPTY_SOCKET_YELLOW", "yellow" },
  { "EMPTY_SOCKET_BLUE", "blue" },
  { "EMPTY_SOCKET_PRISMATIC", "prismatic" },
  { "EMPTY_SOCKET_NO_COLOR", "prismatic" },
}

local function statsSockets(link)
  local out = {}
  if not link or not GetItemStats then return out end
  local stats = Safe(GetItemStats, link)
  if type(stats) ~= "table" then return out end
  for _, def in ipairs(EMPTY_SOCKET_STATS) do
    local count = tonumber(stats[def[1]]) or 0
    for _ = 1, math.min(math.floor(count), 10) do table.insert(out, def[2]) end
  end
  return out
end

-- Remove enchantments and gems while preserving the random suffix and link wrapper.
local function baseItemLink(link, parsed)
  if not parsed.itemID then return nil end
  local first, last = link:find("item:[^|]+")
  if not first then return nil end
  local data = link:sub(first + 5, last)
  local fields = {}
  for field in (data .. ":"):gmatch("([^:]*):") do table.insert(fields, field) end
  for i = 2, 6 do fields[i] = "0" end
  return link:sub(1, first - 1) .. "item:" .. table.concat(fields, ":") .. link:sub(last + 1)
end

local function copyList(list)
  local out = {}
  for i, v in ipairs(list or {}) do out[i] = v end
  return out
end

-- Build a detailed record for an item link.
-- tipMode/tipA/tipB select how to fill the scanning tooltip.
function C.ItemDetails(link, tipMode, tipA, tipB)
  if not link then return nil end
  local parsed = VE.ParseItemLink(link) or {}
  local info = VE.GetItemInfoSafe(link) or {}
  local d = {
    link = link,
    itemID = parsed.itemID,
    name = info.name or parsed.name or "?",
    ilvl = info.ilvl,
    quality = info.quality,
    qualityName = VE.QualityName(info.quality),
    reqLevel = info.reqLevel,
    itemType = info.itemType,
    subType = info.subType,
    equipLoc = info.equipLoc,
    enchantID = parsed.enchantID or 0,
    suffixID = parsed.suffixID or 0,
  }

  local lines = {}
  if tipMode then
    lines = scanTooltip(tipMode, tipA, tipB)
  end
  if #lines == 0 then
    lines = scanTooltip("link", link)
    tipMode = "link"
  end
  local an = analyzeItemLines(lines, parsed)

  local base = baseItemLink(link, parsed)
  local unmodified = d.enchantID == 0
  for i = 1, 4 do
    if parsed.gemEnchants and (parsed.gemEnchants[i] or 0) ~= 0 then unmodified = false end
  end
  local baseAn = { enchantLines = {}, emptySockets = {}, gems = {} }
  if unmodified and tipMode == "link" then
    baseAn = an
  elseif base then
    baseAn = analyzeItemLines(scanTooltip("link", base), parsed)
  end

  -- Cross-check an inventory/bag tooltip against the same item's hyperlink.
  local linkAn
  if tipMode ~= "link" then
    linkAn = analyzeItemLines(scanTooltip("link", link), parsed)
    if #an.enchantLines == 0 then an.enchantLines = linkAn.enchantLines end
    if #an.gems == 0 then an.gems = linkAn.gems end
    if not an.socketBonus then an.socketBonus = linkAn.socketBonus end
  end

  if not d.ilvl then d.ilvl = an.itemLevel or baseAn.itemLevel end
  d.socketBonus = an.socketBonus or baseAn.socketBonus

  -- Gems via GetItemGem (returns gem name and gem link with gem itemID).
  -- Retain encoded gems even if the client has not cached the gem name.
  d.gems = {}
  local occupied = {}
  for i = 1, 4 do
    local gemName, gemLink = Safe(GetItemGem, link, i)
    local gemEnchant = parsed.gemEnchants and parsed.gemEnchants[i] or 0
    if gemName or gemLink or gemEnchant ~= 0 then
      local gid = gemLink and VE.ItemIDFromLink(gemLink) or nil
      if not gemName and gid then
        local gi = VE.GetItemInfoSafe(gemLink)
        gemName = gi and gi.name or nil
      end
      table.insert(d.gems, {
        index = i,
        name = gemName or an.gems[#d.gems + 1] or "(name unavailable)",
        gemID = gid,
        gemEnchantID = (not gid and gemEnchant ~= 0) and gemEnchant or nil,
        link = gemLink,
      })
      occupied[i] = true
    end
  end
  -- Fallback: tooltip gem names if neither the link nor GetItemGem returned anything.
  if #d.gems == 0 and #an.gems > 0 then
    for i, gn in ipairs(an.gems) do
      table.insert(d.gems, { index = i, name = gn })
      occupied[i] = true
    end
  end

  if d.enchantID ~= 0 or #an.enchantLines > 0 then
    d.enchantLines = an.enchantLines
  end

  -- Current tooltip lists only unfilled sockets, including profession-added sockets.
  local empty = copyList(an.emptySockets)
  if linkAn and #linkAn.emptySockets > #empty then
    empty = copyList(linkAn.emptySockets)
  end

  -- Base item gives the total number of built-in sockets.
  local baseStats = statsSockets(base)
  local total = copyList(baseAn.emptySockets)
  local ordered = #total > 0
  if #baseStats > #total then
    total = copyList(baseStats)
    ordered = false
  end
  if #total == 0 then
    -- If the base data is unavailable, subtract filled gems from available stats.
    total = statsSockets(link)
  end

  local expected = math.max(0, #total - #d.gems)
  if expected > #empty then
    local candidates = {}
    if ordered then
      for i, color in ipairs(total) do
        if not occupied[i] then table.insert(candidates, color) end
      end
      -- Extra sockets or differing client ordering: keep remaining colors as fallback.
      for i, color in ipairs(total) do
        if occupied[i] then table.insert(candidates, color) end
      end
    else
      candidates = copyList(total)
    end
    -- Preserve colors already observed in the current tooltip.
    for _, color in ipairs(empty) do
      for i, candidate in ipairs(candidates) do
        if candidate == color then
          table.remove(candidates, i)
          break
        end
      end
    end
    while #empty < expected do
      table.insert(empty, table.remove(candidates, 1) or "unknown")
    end
  end

  d.emptySockets = empty
  return d
end

-- 1. Character overview -----------------------------------------------------------

C.SLOTS = {
  { id = 1, name = "Head" }, { id = 2, name = "Neck" }, { id = 3, name = "Shoulder" },
  { id = 4, name = "Shirt" }, { id = 5, name = "Chest" }, { id = 6, name = "Waist" },
  { id = 7, name = "Legs" }, { id = 8, name = "Feet" }, { id = 9, name = "Wrist" },
  { id = 10, name = "Hands" }, { id = 11, name = "Finger 1" }, { id = 12, name = "Finger 2" },
  { id = 13, name = "Trinket 1" }, { id = 14, name = "Trinket 2" }, { id = 15, name = "Back" },
  { id = 16, name = "Main Hand" }, { id = 17, name = "Off Hand" }, { id = 18, name = "Ranged / Relic" },
  { id = 19, name = "Tabard" },
}

-- Role by class token and talent tab index (tab order is fixed by the client).
local ROLE_BY_TAB = {
  WARRIOR = { "Melee DPS", "Melee DPS", "Tank" },
  PALADIN = { "Healer", "Tank", "Melee DPS" },
  HUNTER = { "Ranged DPS", "Ranged DPS", "Ranged DPS" },
  ROGUE = { "Melee DPS", "Melee DPS", "Melee DPS" },
  PRIEST = { "Healer", "Healer", "Ranged DPS" },
  DEATHKNIGHT = { "Tank / Melee DPS", "Melee DPS", "Melee DPS" },
  SHAMAN = { "Ranged DPS", "Melee DPS", "Healer" },
  MAGE = { "Ranged DPS", "Ranged DPS", "Ranged DPS" },
  WARLOCK = { "Ranged DPS", "Ranged DPS", "Ranged DPS" },
  DRUID = { "Ranged DPS", "Melee DPS / Tank (Feral)", "Healer" },
}

local function talentGroups()
  local n = Safe(GetNumTalentGroups) or 1
  local active = Safe(GetActiveTalentGroup) or 1
  if n < 1 then n = 1 end
  return n, active
end
C.TalentGroups = talentGroups

-- Summary of one talent group: tab names, points, primary tab.
function C.SpecSummary(group)
  local tabs = {}
  local numTabs = Safe(GetNumTalentTabs) or 0
  local best, bestPts = nil, -1
  local split = {}
  for t = 1, numTabs do
    local name, _, points, _, _, _, _, _, previewPoints = Safe(GetTalentTabInfo, t, false, false, group)
    points = tonumber(points) or 0
    table.insert(tabs, { index = t, name = name or ("Tree " .. t), points = points })
    table.insert(split, tostring(points))
    if points > bestPts then best, bestPts = t, points end
  end
  local total = 0
  for _, tb in ipairs(tabs) do total = total + tb.points end
  return {
    group = group,
    tabs = tabs,
    split = table.concat(split, "/"),
    primaryTab = best,
    primaryName = best and tabs[best] and tabs[best].name or nil,
    totalPoints = total,
  }
end

function C.InferRole(classToken, spec)
  if not spec or not spec.primaryTab or (spec.totalPoints or 0) == 0 then
    return "Unknown (no talents spent)"
  end
  local roles = ROLE_BY_TAB[classToken or ""]
  local role = roles and roles[spec.primaryTab] or "Unknown"
  -- Feral druid: distinguish bear tank by bear-only talents is hard; check if a shield is irrelevant.
  if classToken == "DRUID" and spec.primaryTab == 2 then
    -- Look for "thick hide"-like tank investment is locale dependent; use armor/defense heuristic.
    local _, armor = Safe(UnitArmor, "player")
    local base, armorFromItems = Safe(UnitArmor, "player")
    -- Bear form multiplies armor; without form info, keep combined label.
    role = "Melee DPS / Tank (Feral)"
  end
  if classToken == "DEATHKNIGHT" and spec.primaryTab == 1 then
    role = "Tank / Melee DPS (Blood)"
  end
  -- A shield in the off-hand strongly suggests a tank for classes that can tank.
  local offLink = Safe(GetInventoryItemLink, "player", 17)
  if offLink then
    local info = VE.GetItemInfoSafe(offLink)
    if info and info.equipLoc == "INVTYPE_SHIELD" then
      if classToken == "WARRIOR" or classToken == "PALADIN" or classToken == "SHAMAN" then
        if role ~= "Tank" then
          role = "Tank (shield equipped; talent tree suggests " .. role .. ")"
        else
          role = "Tank (shield equipped)"
        end
      end
    end
  end
  return role
end

function C.AverageItemLevel()
  local sum, count, sumAll, countAll = 0, 0, 0, 0
  for _, s in ipairs(C.SLOTS) do
    local link = Safe(GetInventoryItemLink, "player", s.id)
    if link then
      local info = VE.GetItemInfoSafe(link)
      local ilvl = info and info.ilvl
      if not ilvl then
        local lines = scanTooltip("inventory", s.id)
        for _, l in ipairs(lines) do
          local v = (l.text or ""):match("^Item Level (%d+)") or (l.text or ""):match("^Уровень предмета: (%d+)")
          if v then ilvl = tonumber(v); break end
        end
      end
      if ilvl then
        sumAll = sumAll + ilvl
        countAll = countAll + 1
        if s.id ~= 4 and s.id ~= 19 then
          sum = sum + ilvl
          count = count + 1
        end
      end
    end
  end
  if count == 0 then return nil, 0 end
  return sum / count, count
end

function C.Overview()
  local o = {}
  o.name = Safe(UnitName, "player")
  o.realm = Safe(GetRealmName)
  o.level = Safe(UnitLevel, "player")
  o.race, o.raceToken = Safe(UnitRace, "player")
  o.class, o.classToken = Safe(UnitClass, "player")
  o.faction, o.factionLocalized = Safe(UnitFactionGroup, "player")
  o.sex = Safe(UnitSex, "player")
  o.locale = Safe(GetLocale)
  o.guild, o.guildRank, o.guildRankIndex = Safe(GetGuildInfo, "player")
  o.zone = Safe(GetRealZoneText)
  o.subzone = Safe(GetSubZoneText)
  o.money = Safe(GetMoney)
  o.xp = Safe(UnitXP, "player")
  o.xpMax = Safe(UnitXPMax, "player")
  o.exportedAt = time()
  o.version = VE.version
  local _, build, _, tocversion = Safe(GetBuildInfo)
  o.clientBuild = build
  o.tocversion = tocversion

  local groups, active = talentGroups()
  o.talentGroups = groups
  o.activeGroup = active
  o.specs = {}
  for g = 1, groups do
    o.specs[g] = C.SpecSummary(g)
  end
  o.activeSpec = o.specs[active]
  o.role = C.InferRole(o.classToken, o.activeSpec)
  o.avgIlvl, o.avgIlvlCount = C.AverageItemLevel()
  return o
end

-- 2. Stats --------------------------------------------------------------------------

local function rating(id)
  if not id then return nil end
  return Safe(GetCombatRating, id)
end
local function ratingBonus(id)
  if not id then return nil end
  return Safe(GetCombatRatingBonus, id)
end

function C.Stats()
  local s = {}
  s.attributes = {}
  local attrNames = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }
  for i = 1, 5 do
    local base, effective, pos, neg = Safe(UnitStat, "player", i)
    s.attributes[i] = { name = attrNames[i], base = base, effective = effective or base, pos = pos, neg = neg }
  end
  s.health = Safe(UnitHealthMax, "player")
  s.power = Safe(UnitManaMax, "player")
  local ptype, ptoken = Safe(UnitPowerType, "player")
  s.powerType = ptoken or ptype
  local baseArmor, effArmor = Safe(UnitArmor, "player")
  s.armor = effArmor or baseArmor
  s.baseArmor = baseArmor

  -- Melee
  local ap, apPos, apNeg = Safe(UnitAttackPower, "player")
  s.meleeAP = (ap or 0) + (apPos or 0) + (apNeg or 0)
  s.meleeCrit = Safe(GetCritChance)
  s.meleeHit = rating(_G.CR_HIT_MELEE or 6)
  s.meleeHitPct = ratingBonus(_G.CR_HIT_MELEE or 6)
  local exp, offExp = Safe(GetExpertise)
  s.expertise = exp
  s.offhandExpertise = offExp
  s.expertisePct = Safe(GetExpertisePercent)
  s.offhandExpertisePct = Safe(GetExpertisePercent, "offhand")
  s.armorPen = rating(_G.CR_ARMOR_PENETRATION or 25)
  s.armorPenPct = Safe(GetArmorPenetration)
  s.meleeHaste = rating(_G.CR_HASTE_MELEE or 18)
  s.meleeHastePct = ratingBonus(_G.CR_HASTE_MELEE or 18)
  s.meleeCritRating = rating(_G.CR_CRIT_MELEE or 9)
  local minDmg, maxDmg, _, _, _, _, pct = Safe(UnitDamage, "player")
  s.meleeMinDmg, s.meleeMaxDmg = minDmg, maxDmg
  s.mainSpeed, s.offSpeed = Safe(UnitAttackSpeed, "player")

  -- Ranged
  local rap, rapPos, rapNeg = Safe(UnitRangedAttackPower, "player")
  s.rangedAP = (rap or 0) + (rapPos or 0) + (rapNeg or 0)
  s.rangedCrit = Safe(GetRangedCritChance)
  s.rangedHit = rating(_G.CR_HIT_RANGED or 7)
  s.rangedHitPct = ratingBonus(_G.CR_HIT_RANGED or 7)
  s.rangedHaste = rating(_G.CR_HASTE_RANGED or 19)
  s.rangedHastePct = ratingBonus(_G.CR_HASTE_RANGED or 19)
  s.rangedCritRating = rating(_G.CR_CRIT_RANGED or 10)
  local rSpeed, rMin, rMax = Safe(UnitRangedDamage, "player")
  s.rangedSpeed, s.rangedMinDmg, s.rangedMaxDmg = rSpeed, rMin, rMax

  -- Spell
  s.spellPowerBySchool = {}
  local maxSP = 0
  local schoolNames = { [2] = "Holy", [3] = "Fire", [4] = "Nature", [5] = "Frost", [6] = "Shadow", [7] = "Arcane" }
  for i = 2, 7 do
    local v = Safe(GetSpellBonusDamage, i) or 0
    s.spellPowerBySchool[i] = { name = schoolNames[i], value = v }
    if v > maxSP then maxSP = v end
  end
  s.spellPower = maxSP
  s.healing = Safe(GetSpellBonusHealing)
  s.spellCritBySchool = {}
  local maxSpellCrit = 0
  for i = 2, 7 do
    local v = Safe(GetSpellCritChance, i) or 0
    s.spellCritBySchool[i] = { name = schoolNames[i], value = v }
    if v > maxSpellCrit then maxSpellCrit = v end
  end
  s.spellCrit = maxSpellCrit
  s.spellCritRating = rating(_G.CR_CRIT_SPELL or 11)
  s.spellHit = rating(_G.CR_HIT_SPELL or 8)
  s.spellHitPct = ratingBonus(_G.CR_HIT_SPELL or 8)
  s.spellHaste = rating(_G.CR_HASTE_SPELL or 20)
  s.spellHastePct = ratingBonus(_G.CR_HASTE_SPELL or 20)
  s.spellPen = Safe(GetSpellPenetration)
  local regenBase, regenCasting = Safe(GetManaRegen)
  s.mp5Base = regenBase and regenBase * 5 or nil
  s.mp5Casting = regenCasting and regenCasting * 5 or nil

  -- Defense
  local defBase, defMod = Safe(UnitDefense, "player")
  s.defenseSkill = defBase and (defBase + (defMod or 0)) or nil
  s.defenseRating = rating(_G.CR_DEFENSE_SKILL or 1)
  s.dodge = Safe(GetDodgeChance)
  s.parry = Safe(GetParryChance)
  s.block = Safe(GetBlockChance)
  s.blockValue = Safe(GetShieldBlock)
  s.dodgeRating = rating(_G.CR_DODGE or 3)
  s.parryRating = rating(_G.CR_PARRY or 4)
  s.blockRating = rating(_G.CR_BLOCK or 5)
  s.resilience = rating(_G.CR_CRIT_TAKEN_MELEE or 15)
  s.resiliencePct = Safe(GetCombatRatingBonus, _G.CR_CRIT_TAKEN_MELEE or 15)
  s.resilienceReductionPct = nil

  -- Resistances (1 holy, 2 fire, 3 nature, 4 frost, 5 shadow, 6 arcane)
  s.resistances = {}
  local resNames = { [1] = "Holy", [2] = "Fire", [3] = "Nature", [4] = "Frost", [5] = "Shadow", [6] = "Arcane" }
  for i = 1, 6 do
    local base, total = Safe(UnitResistance, "player", i)
    total = total or base or 0
    if total > 0 then
      table.insert(s.resistances, { name = resNames[i], value = total })
    end
  end
  return s
end

-- 3. Equipped gear ------------------------------------------------------------------

function C.Equipment()
  local list = {}
  for _, s in ipairs(C.SLOTS) do
    local link = Safe(GetInventoryItemLink, "player", s.id)
    local entry = { slotID = s.id, slot = s.name }
    if link then
      local d = C.ItemDetails(link, "inventory", s.id)
      for k, v in pairs(d or {}) do entry[k] = v end
      local dur, durMax = Safe(GetInventoryItemDurability, s.id)
      if dur and durMax and durMax > 0 then
        entry.durability = dur
        entry.durabilityMax = durMax
      end
    else
      entry.empty = true
    end
    table.insert(list, entry)
  end
  -- Temporary weapon enchants (oils, stones, sharpening stones, shaman imbues)
  local hasMH, mhExp, mhCharges, hasOH, ohExp, ohCharges = Safe(GetWeaponEnchantInfo)
  list.tempEnchant = {
    mainHand = hasMH and { expiresIn = mhExp and mhExp / 1000 or nil, charges = mhCharges } or nil,
    offHand = hasOH and { expiresIn = ohExp and ohExp / 1000 or nil, charges = ohCharges } or nil,
  }
  return list
end

-- 4. Talents ------------------------------------------------------------------------

function C.TalentsForGroup(group)
  local summary = C.SpecSummary(group)
  local numTabs = Safe(GetNumTalentTabs) or 0
  for t = 1, numTabs do
    local tree = summary.tabs[t]
    tree.talents = {}
    local n = Safe(GetNumTalents, t, false, false) or 0
    for i = 1, n do
      local name, icon, tier, column, rank, maxRank = Safe(GetTalentInfo, t, i, false, false, group)
      rank = tonumber(rank) or 0
      if name and rank > 0 then
        local talentID, spellID
        local tlink = Safe(GetTalentLink, t, i, false, false, group)
        if type(tlink) == "string" then
          talentID = tonumber(tlink:match("talent:(%d+)"))
          -- some clients may use spell links
          if not talentID then spellID = tonumber(tlink:match("spell:(%d+)")) end
        end
        table.insert(tree.talents, {
          name = name, rank = rank, maxRank = tonumber(maxRank) or 0,
          tier = tier, column = column, talentID = talentID, spellID = spellID,
        })
      end
    end
  end
  summary.unspent = Safe(GetUnspentTalentPoints, false, false, group)
  return summary
end

function C.Talents()
  local groups, active = talentGroups()
  local out = { groups = groups, active = active, specs = {} }
  for g = 1, groups do
    out.specs[g] = C.TalentsForGroup(g)
  end
  return out
end

-- 5. Glyphs -------------------------------------------------------------------------

function C.GlyphsForGroup(group)
  local res = { major = {}, minor = {}, locked = {} }
  local n = Safe(GetNumGlyphSockets) or 6
  for i = 1, n do
    local enabled, glyphType, glyphSpellID, icon = Safe(GetGlyphSocketInfo, i, group)
    local kind = (glyphType == 2 or (_G.GLYPH_MINOR and glyphType == _G.GLYPH_MINOR)) and "minor" or "major"
    if not enabled then
      table.insert(res.locked, { socket = i, kind = kind })
    elseif glyphSpellID and glyphSpellID > 0 then
      local name
      local glink = Safe(GetGlyphLink, i, group)
      if type(glink) == "string" then
        name = glink:match("%[(.-)%]")
      end
      if not name then name = Safe(GetSpellInfo, glyphSpellID) end
      table.insert(res[kind], { socket = i, name = name or "?", spellID = glyphSpellID })
    else
      table.insert(res[kind], { socket = i, empty = true })
    end
  end
  return res
end

function C.Glyphs()
  local groups, active = talentGroups()
  local out = { groups = groups, active = active, specs = {} }
  for g = 1, groups do
    out.specs[g] = C.GlyphsForGroup(g)
  end
  return out
end

-- 6. Professions & skills -----------------------------------------------------------

local PRIMARY_PROF = {
  ["Alchemy"] = true, ["Blacksmithing"] = true, ["Enchanting"] = true, ["Engineering"] = true,
  ["Herbalism"] = true, ["Inscription"] = true, ["Jewelcrafting"] = true, ["Leatherworking"] = true,
  ["Mining"] = true, ["Skinning"] = true, ["Tailoring"] = true,
  ["Алхимия"] = true, ["Кузнечное дело"] = true, ["Наложение чар"] = true, ["Инженерное дело"] = true,
  ["Травничество"] = true, ["Начертание"] = true, ["Ювелирное дело"] = true, ["Кожевничество"] = true,
  ["Горное дело"] = true, ["Снятие шкур"] = true, ["Портняжное дело"] = true,
}
local SECONDARY_PROF = {
  ["Cooking"] = true, ["First Aid"] = true, ["Fishing"] = true, ["Riding"] = true,
  ["Кулинария"] = true, ["Первая помощь"] = true, ["Рыбная ловля"] = true, ["Верховая езда"] = true,
}
local HEADER_KINDS = {
  ["Professions"] = "primary", ["Профессии"] = "primary",
  ["Secondary Skills"] = "secondary", ["Вторичные навыки"] = "secondary",
  ["Weapon Skills"] = "weapon", ["Оружейные навыки"] = "weapon",
  ["Armor Proficiencies"] = "armor", ["Класс брони"] = "armor", ["Доспехи"] = "armor",
  ["Class Skills"] = "class", ["Классовые навыки"] = "class",
  ["Languages"] = "language", ["Языки"] = "language",
}

-- Expand collapsed skill headers so every skill is enumerable.
-- Returns the set of header names that were collapsed (to restore later).
local function expandSkillHeaders()
  local collapsed = {}
  if not ExpandSkillHeader then return collapsed end
  local n = Safe(GetNumSkillLines) or 0
  for i = 1, n do
    local name, isHeader, isExpanded = Safe(GetSkillLineInfo, i)
    if isHeader and not isExpanded then collapsed[name] = true end
  end
  if next(collapsed) then
    pcall(ExpandSkillHeader, 0)
  end
  return collapsed
end

local function restoreSkillHeaders(collapsed)
  if not CollapseSkillHeader or not next(collapsed) then return end
  for _ = 1, 50 do
    local found = false
    local n = Safe(GetNumSkillLines) or 0
    for i = n, 1, -1 do
      local name, isHeader, isExpanded = Safe(GetSkillLineInfo, i)
      if isHeader and collapsed[name] and isExpanded then
        pcall(CollapseSkillHeader, i)
        collapsed[name] = nil
        found = true
        break
      end
    end
    if not found then break end
  end
end

function C.Skills()
  local out = { primary = {}, secondary = {}, weapon = {}, armor = {}, class = {}, other = {} }
  local collapsed = {}
  pcall(function() collapsed = expandSkillHeaders() end)
  local okScan, scanErr = pcall(function()
  local n = Safe(GetNumSkillLines) or 0
  local headerKind = nil
  local headerName = nil
  for i = 1, n do
    local name, isHeader, _, rank, _, modifier, maxRank = Safe(GetSkillLineInfo, i)
    if name then
      if isHeader then
        headerName = name
        headerKind = HEADER_KINDS[name] or "other"
      else
        local entry = {
          name = name, rank = tonumber(rank) or 0, modifier = tonumber(modifier) or 0,
          maxRank = tonumber(maxRank) or 0, header = headerName,
        }
        local kind = headerKind
        if PRIMARY_PROF[name] then kind = "primary"
        elseif SECONDARY_PROF[name] then kind = "secondary" end
        if kind == "language" then
          -- skip languages
        elseif kind and out[kind] then
          table.insert(out[kind], entry)
        else
          table.insert(out.other, entry)
        end
      end
    end
  end
  end)
  pcall(restoreSkillHeaders, collapsed)
  if not okScan then error(scanErr) end
  return out
end

-- 7. Currencies ---------------------------------------------------------------------

local CURRENCY_IDS = {
  ["Emblem of Heroism"] = 40752, ["Эмблема героизма"] = 40752,
  ["Emblem of Valor"] = 40753, ["Эмблема доблести"] = 40753,
  ["Emblem of Conquest"] = 45624, ["Эмблема завоевания"] = 45624,
  ["Emblem of Triumph"] = 47241, ["Эмблема триумфа"] = 47241,
  ["Emblem of Frost"] = 49426, ["Эмблема льда"] = 49426,
  ["Badge of Justice"] = 29434, ["Знак справедливости"] = 29434,
  ["Stone Keeper's Shard"] = 43228, ["Осколок хранителя камня"] = 43228,
  ["Champion's Seal"] = 44990, ["Печать чемпиона"] = 44990,
  ["Venture Coin"] = 37836, ["Монета Торговой компании"] = 37836, ["Монета Торговой Компании"] = 37836,
  ["Dalaran Jewelcrafter's Token"] = 41596, ["Даларанский жетон ювелира"] = 41596,
  ["Dalaran Cooking Award"] = 43016, ["Даларанская кулинарная награда"] = 43016,
  ["Wintergrasp Mark of Honor"] = 43589, ["Почетный знак Озера Ледяных Оков"] = 43589, ["Почётный знак Озера Ледяных Оков"] = 43589,
  ["Warsong Gulch Mark of Honor"] = 20558,
  ["Arathi Basin Mark of Honor"] = 20559,
  ["Alterac Valley Mark of Honor"] = 20560,
  ["Eye of the Storm Mark of Honor"] = 29024,
  ["Strand of the Ancients Mark of Honor"] = 42425,
  ["Isle of Conquest Mark of Honor"] = 47395,
}

function C.Currencies()
  local out = {
    honor = Safe(GetHonorCurrency),
    arena = Safe(GetArenaCurrency),
    money = Safe(GetMoney),
    list = {},
  }
  local n = Safe(GetCurrencyListSize) or 0
  local header = nil
  for i = 1, n do
    local name, isHeader, _, isUnused, _, count, icon, maximum, _, _, _, itemID = Safe(GetCurrencyListInfo, i)
    if name then
      if isHeader then
        header = name
      elseif (tonumber(count) or 0) > 0 then
        local id = tonumber(itemID)
        if not id or id == 0 then id = CURRENCY_IDS[name] end
        table.insert(out.list, {
          name = name, count = tonumber(count) or 0, itemID = id, header = header,
          max = tonumber(maximum), unused = isUnused and true or false, icon = icon,
        })
      end
    end
  end
  return out
end

-- 8/9. Bags & bank aggregation --------------------------------------------------------

local function isGear(info, parsed)
  local loc = info and info.equipLoc
  if loc == "INVTYPE_AMMO" or loc == "INVTYPE_NON_EQUIP_IGNORE" then return false end
  if loc and loc ~= "" then return true end
  -- Preserve details if item metadata is temporarily unavailable but the link is modified.
  if not loc and parsed.itemID then
    if (parsed.enchantID or 0) ~= 0 then return true end
    for i = 1, 4 do
      if parsed.gemEnchants and (parsed.gemEnchants[i] or 0) ~= 0 then return true end
    end
  end
  return false
end

local function gearKey(id, parsed, details)
  local parts = { "gear", tostring(id), tostring(parsed.enchantID or 0) }
  for i = 1, 4 do
    table.insert(parts, tostring(parsed.gemEnchants and parsed.gemEnchants[i] or 0))
  end
  table.insert(parts, tostring(parsed.suffixID or 0))
  if details then
    for _, gem in ipairs(details.gems or {}) do
      table.insert(parts, "gem=" .. tostring(gem.gemID or gem.name))
    end
    table.insert(parts, "empty=" .. table.concat(details.emptySockets or {}, ","))
    table.insert(parts, "bonus=" .. tostring(details.socketBonus or ""))
    table.insert(parts, "enchant=" .. table.concat(details.enchantLines or {}, ";"))
  end
  return table.concat(parts, "|")
end

-- Aggregate items sorted by equipment level and name.
-- Gear is grouped only when enchantments, gems and sockets are identical.
-- Bags use live container tooltips; the bank always uses its cached links.
function C.AggregateItems(entries, useBagTooltips)
  local byKey = {}
  local order = {}
  for _, e in ipairs(entries) do
    local id = e.itemID
    local parsed = VE.ParseItemLink(e.link) or {}
    id = id or parsed.itemID
    local info = VE.GetItemInfoSafe(e.link) or {}
    local gear = e.link and isGear(info, parsed)
    local details
    local key = id or e.link
    if gear then
      if useBagTooltips and e.bag ~= nil and e.slot ~= nil then
        details = VE.Try("Bag item details", C.ItemDetails, nil, e.link, "bag", e.bag, e.slot)
      else
        details = VE.Try("Stored item details", C.ItemDetails, nil, e.link, "link", e.link)
      end
      key = gearKey(id or e.link, parsed, details)
    end
    local g = byKey[key]
    if not g then
      g = {
        itemID = id,
        name = info.name or parsed.name or "?",
        count = 0,
        ilvl = info.ilvl,
        quality = info.quality,
        qualityName = VE.QualityName(info.quality),
        equipLoc = info.equipLoc,
        itemType = info.itemType,
        subType = info.subType,
        link = e.link,
        details = details,
        orderIndex = #order + 1,
        stacks = 0,
      }
      byKey[key] = g
      table.insert(order, g)
    end
    g.count = g.count + (tonumber(e.count) or 1)
    g.stacks = g.stacks + 1
  end
  table.sort(order, function(a, b)
    local ae = (a.equipLoc and a.equipLoc ~= "") and 1 or 0
    local be = (b.equipLoc and b.equipLoc ~= "") and 1 or 0
    if ae ~= be then return ae > be end
    if ae == 1 and (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
    if tostring(a.name) ~= tostring(b.name) then return tostring(a.name) < tostring(b.name) end
    return a.orderIndex < b.orderIndex
  end)
  return order
end

local function scanBagsRange(first, last)
  local entries = {}
  local free, total = 0, 0
  local bags = {}
  for bag = first, last do
    local slots = Safe(GetContainerNumSlots, bag) or 0
    local bagFree = Safe(GetContainerNumFreeSlots, bag) or 0
    total = total + slots
    free = free + bagFree
    if bag > 0 then
      local invID = Safe(ContainerIDToInventoryID, bag)
      local bagLink = invID and Safe(GetInventoryItemLink, "player", invID) or nil
      local b = { bag = bag, slots = slots }
      if bagLink then
        local p = VE.ParseItemLink(bagLink)
        local info = VE.GetItemInfoSafe(bagLink)
        b.itemID = p and p.itemID
        b.name = (info and info.name) or (p and p.name)
      end
      table.insert(bags, b)
    end
    for slot = 1, slots do
      local link = Safe(GetContainerItemLink, bag, slot)
      if link then
        local _, count = Safe(GetContainerItemInfo, bag, slot)
        local p = VE.ParseItemLink(link)
        table.insert(entries, { link = link, itemID = p and p.itemID, count = tonumber(count) or 1, bag = bag, slot = slot })
      end
    end
  end
  return entries, bags, free, total
end

function C.Bags()
  local entries, bags, free, total = scanBagsRange(0, NUM_BAG_SLOTS or 4)
  local out = { items = C.AggregateItems(entries, true), bags = bags, free = free, total = total, rawCount = #entries }
  -- Keyring
  local keyring = KEYRING_CONTAINER or -2
  local kslots = Safe(GetContainerNumSlots, keyring) or 0
  local kentries = {}
  for slot = 1, kslots do
    local link = Safe(GetContainerItemLink, keyring, slot)
    if link then
      local _, count = Safe(GetContainerItemInfo, keyring, slot)
      local p = VE.ParseItemLink(link)
      table.insert(kentries, { link = link, itemID = p and p.itemID, count = tonumber(count) or 1, bag = keyring, slot = slot })
    end
  end
  out.keyring = C.AggregateItems(kentries, true)
  return out
end

function C.Bank()
  local db = VE.InitDB()
  if VE.Bank and VE.Bank.IsReadable() then
    pcall(VE.Bank.Snapshot)
  end
  local cache = db.bank
  if not cache then return { cached = false } end
  local entries = {}
  for _, e in ipairs(cache.main or {}) do table.insert(entries, e) end
  for _, e in ipairs(cache.bagItems or {}) do table.insert(entries, e) end
  return {
    cached = true,
    updatedAt = cache.updatedAt,
    mainSlots = cache.mainSlots,
    bags = cache.bags,
    items = C.AggregateItems(entries),
    isOpenNow = VE.Bank and VE.Bank.IsReadable() or false,
  }
end

-- 10. Reputations -------------------------------------------------------------------

function C.Reputations()
  -- Expand collapsed headers so every faction is enumerable, then restore.
  local collapsedNames = {}
  if ExpandFactionHeader then
    for _ = 1, 50 do
      local found = false
      local n = Safe(GetNumFactions) or 0
      for i = 1, n do
        local name, _, _, _, _, _, _, _, isHeader, isCollapsed = Safe(GetFactionInfo, i)
        if isHeader and isCollapsed then
          collapsedNames[name] = true
          pcall(ExpandFactionHeader, i)
          found = true
          break
        end
      end
      if not found then break end
    end
  end

  local out = {}
  local category = nil
  local n = Safe(GetNumFactions) or 0
  for i = 1, n do
    local name, description, standingID, bottomValue, topValue, earnedValue, atWarWith, canToggleAtWar,
      isHeader, isCollapsed, hasRep, isWatched, isChild = Safe(GetFactionInfo, i)
    if name then
      if isHeader and not hasRep then
        category = { name = name, factions = {} }
        table.insert(out, category)
      else
        if not category then
          category = { name = nil, factions = {} }
          table.insert(out, category)
        end
        local standing = standingID and _G["FACTION_STANDING_LABEL" .. tostring(standingID)] or nil
        local cur = (tonumber(earnedValue) or 0) - (tonumber(bottomValue) or 0)
        local max = (tonumber(topValue) or 0) - (tonumber(bottomValue) or 0)
        table.insert(category.factions, {
          name = name, standingID = standingID, standing = standing,
          current = cur, max = max, earnedValue = earnedValue,
          isHeader = isHeader and true or false,
        })
      end
    end
  end

  if CollapseFactionHeader and next(collapsedNames) then
    for _ = 1, 50 do
      local found = false
      local cnt = Safe(GetNumFactions) or 0
      for i = cnt, 1, -1 do
        local name, _, _, _, _, _, _, _, isHeader, isCollapsed = Safe(GetFactionInfo, i)
        if isHeader and collapsedNames[name] and not isCollapsed then
          pcall(CollapseFactionHeader, i)
          collapsedNames[name] = nil
          found = true
          break
        end
      end
      if not found then break end
    end
  end
  return out
end

-- 11. Lockouts ----------------------------------------------------------------------

local DIFFICULTY_NAMES = {
  [1] = "Normal (5 / 10)", [2] = "Heroic (5) / 25", [3] = "10 Heroic", [4] = "25 Heroic",
}

function C.Lockouts()
  local out = {}
  local n = Safe(GetNumSavedInstances) or 0
  for i = 1, n do
    local name, id, reset, difficulty, locked, extended, _, isRaid, maxPlayers, difficultyName = Safe(GetSavedInstanceInfo, i)
    if name then
      table.insert(out, {
        name = name, instanceID = id, reset = reset,
        difficulty = difficulty, difficultyName = difficultyName or DIFFICULTY_NAMES[difficulty or 0],
        locked = locked and true or false, extended = extended and true or false,
        isRaid = isRaid and true or false, maxPlayers = maxPlayers,
      })
    end
  end
  return out
end

-- Collect everything ------------------------------------------------------------------

-- Cached profession recipes (see RecipeCache.lua)
function C.Recipes()
  if VE.Recipes and VE.Recipes.IsOpen and VE.Recipes.IsOpen() then
    pcall(VE.Recipes.Snapshot)
  end
  local db = VE.InitDB()
  local out = {}
  if type(db.recipes) == "table" then
    for name, prof in pairs(db.recipes) do
      if type(prof) == "table" then
        table.insert(out, prof)
      end
    end
  end
  table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
  return out
end

function C.CollectAll()
  VE.errors = {}
  if RequestRaidInfo then pcall(RequestRaidInfo) end
  local data = {}
  data.overview = VE.Try("Overview", C.Overview, {})
  data.stats = VE.Try("Stats", C.Stats, {})
  data.equipment = VE.Try("Equipment", C.Equipment, {})
  data.talents = VE.Try("Talents", C.Talents, { specs = {} })
  data.glyphs = VE.Try("Glyphs", C.Glyphs, { specs = {} })
  data.skills = VE.Try("Skills", C.Skills, {})
  data.recipes = VE.Try("Recipes", C.Recipes, {})
  data.currencies = VE.Try("Currencies", C.Currencies, { list = {} })
  data.bags = VE.Try("Bags", C.Bags, { items = {}, bags = {}, keyring = {} })
  data.bank = VE.Try("Bank", C.Bank, { cached = false })
  data.reputations = VE.Try("Reputations", C.Reputations, {})
  data.lockouts = VE.Try("Lockouts", C.Lockouts, {})
  data.actionBars = VE.Try("ActionBars", function()
    return VE.ActionBars and VE.ActionBars.Collect() or { specs = {} }
  end, { specs = {} })
  data.errors = VE.errors
  return data
end
