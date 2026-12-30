-- VibeProf - Recipes
-- Persistent detection of learned recipes from trainer, system messages and profession window.

local VP = _G.VibeProf
local P = VP.Planner
local R = {}
VP.Recipes = R

local function truthy(v) return v ~= nil and v ~= false and v ~= 0 end

local function currentProf()
  local d = VP.InitDB()
  return VP.professions[d.prof] or VP.professions.jc
end

function P.MarkRecipeKnown(prof, spell)
  local d = VP.InitDB()
  if type(d.recipes) ~= "table" then d.recipes = {} end
  d.recipes[prof.key] = d.recipes[prof.key] or {}
  d.recipes[prof.key][spell] = true
end

local function normalize(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("|H.-|h(.-)|h", "%1")
  s = s:gsub("^%[(.*)%]$", "%1")
  return s
end

local function matchName(prof, name)
  name = normalize(name)
  if not name or name == "" then return {} end
  local found = {}
  for spell, r in pairs(prof.recipes) do
    local actual = GetSpellInfo and VP.Safe(GetSpellInfo, spell) or nil
    if name == r.name or (type(actual) == "string" and name == actual) then
      found[#found + 1] = spell
    end
  end
  table.sort(found)
  return found
end
R.MatchName = matchName

-- Trainer -------------------------------------------------------------------

local scanningTrainer = false

function R.ScanTrainer(full)
  if scanningTrainer or not VP.IsActive() then return end
  if not (ClassTrainerFrame and ClassTrainerFrame:IsShown()) then return end
  local prof = currentProf()
  if not prof then return end
  scanningTrainer = true

  local restoreUsed = false
  local collapsed, expanded = {}, false
  local selectedName
  local ok, err = pcall(function()
    if full then
      local selected = VP.Safe(GetTrainerSelectionIndex)
      if type(selected) == "number" and selected > 0 then
        selectedName = VP.Safe(GetTrainerServiceInfo, selected)
      end
      if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
        if not truthy(VP.Safe(GetTrainerServiceTypeFilter, "used")) then
          restoreUsed = true
          SetTrainerServiceTypeFilter("used", 1)
        end
      end
      if ExpandTrainerSkillLine and CollapseTrainerSkillLine then
        for i = 1, (VP.Safe(GetNumTrainerServices) or 0) do
          local name, _, category, isExpanded = VP.Safe(GetTrainerServiceInfo, i)
          if category == "header" and not truthy(isExpanded) then
            collapsed[name] = true
          end
        end
        if next(collapsed) then
          expanded = true
          ExpandTrainerSkillLine(0)
        end
      end
    end

    local d = VP.InitDB()
    d.recipesUnknown = d.recipesUnknown or {}
    d.recipesUnknown[prof.key] = d.recipesUnknown[prof.key] or {}
    for i = 1, (VP.Safe(GetNumTrainerServices) or 0) do
      local name, sub, category = VP.Safe(GetTrainerServiceInfo, i)
      if name and category ~= "header" then
        for _, spell in ipairs(matchName(prof, name)) do
          if category == "used" then
            P.MarkRecipeKnown(prof, spell)
            d.recipesUnknown[prof.key][spell] = nil
          elseif category == "available" or category == "unavailable" then
            d.recipesUnknown[prof.key][spell] = true
          end
        end
      end
    end
  end)

  if expanded then
    pcall(function()
      for i = (VP.Safe(GetNumTrainerServices) or 0), 1, -1 do
        local name, _, category, isExpanded = VP.Safe(GetTrainerServiceInfo, i)
        if category == "header" and collapsed[name] and truthy(isExpanded) then
          CollapseTrainerSkillLine(i)
        end
      end
    end)
  end
  if restoreUsed then pcall(SetTrainerServiceTypeFilter, "used", 0) end
  if full and selectedName and SelectTrainerService then
    pcall(function()
      local selected = VP.Safe(GetTrainerSelectionIndex)
      local current = selected and VP.Safe(GetTrainerServiceInfo, selected)
      if current ~= selectedName then
        for i = 1, (VP.Safe(GetNumTrainerServices) or 0) do
          if VP.Safe(GetTrainerServiceInfo, i) == selectedName then
            SelectTrainerService(i)
            break
          end
        end
      end
    end)
  end
  if full then R.trainerChangedView = restoreUsed or expanded end
  scanningTrainer = false
  if not ok then VP.Print("Ошибка проверки рецептов у тренера: " .. tostring(err)) end
end

-- Learned messages ----------------------------------------------------------

local function formatPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local out, i = {}, 1
  while i <= #fmt do
    local c = fmt:sub(i, i)
    if c == "%" and fmt:sub(i + 1, i + 1) == "s" then
      out[#out + 1] = "(.+)"
      i = i + 2
    else
      if c:find("[%^%$%(%)%%%.%[%]%*%+%-%?]") then out[#out + 1] = "%" .. c
      else out[#out + 1] = c end
      i = i + 1
    end
  end
  return "^" .. table.concat(out) .. "$"
end

function R.OnSystemMessage(msg)
  if type(msg) ~= "string" then return false end
  local patterns = {}
  for _, key in ipairs({ "ERR_LEARN_RECIPE_S", "ERR_LEARN_SPELL_S" }) do
    local p = formatPattern(_G[key])
    if p then patterns[#patterns + 1] = p end
  end
  patterns[#patterns + 1] = "^Вы получили новый рецепт: (.+)%.?$"
  patterns[#patterns + 1] = "^Вы изучили новую способность: (.+)%.?$"
  patterns[#patterns + 1] = "^You have learned how to create a new item: (.+)%.?$"
  patterns[#patterns + 1] = "^You have learned a new spell: (.+)%.?$"

  local learned = false
  for _, pat in ipairs(patterns) do
    local captured = msg:match(pat)
    if captured then
      for _, prof in pairs(VP.professions) do
        local found = matchName(prof, captured)
        if #found == 0 then found = matchName(prof, (captured:gsub("%.$", ""))) end
        for _, spell in ipairs(found) do
          P.MarkRecipeKnown(prof, spell)
          learned = true
        end
      end
    end
  end
  if learned then VP.RequestUpdate() end
  return learned
end

-- Profession window ---------------------------------------------------------

local scanningTrade = false

local function ownTradeWindow(prof, showing)
  if not TradeSkillFrame then return false end
  if not showing and not TradeSkillFrame:IsShown() then return false end
  if truthy(VP.Safe(IsTradeSkillLinked)) then return false end
  local line = VP.Safe(GetTradeSkillLine)
  return line ~= nil and prof.skillNames[line] == true
end

function R.TradeSpell(prof, i)
  local name, kind = VP.Safe(GetTradeSkillInfo, i)
  if not name or kind == "header" or kind == "subheader" then return nil end
  local link = VP.Safe(GetTradeSkillRecipeLink, i)
  local spell = type(link) == "string" and (tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)")))
  if spell and prof.recipes[spell] then return spell end
  local found = matchName(prof, name)
  return found[1]
end

local function pack(...)
  return { n = select("#", ...), ... }
end

-- Run fn with every recipe visible, then restore the user's filters and headers.
function R.WithAllRecipes(fn)
  if scanningTrade then return false end
  scanningTrade = true
  local restore = {}
  local function later(f) restore[#restore + 1] = f end
  local collapsed = {}

  local selectedKind, selectedName, selectedLink
  local selected = VP.Safe(GetTradeSkillSelectionIndex)
  if type(selected) == "number" and selected > 0 then
    selectedName, selectedKind = VP.Safe(GetTradeSkillInfo, selected)
    selectedLink = VP.Safe(GetTradeSkillRecipeLink, selected)
  end

  local ok, err = pcall(function()
    local function clearGroup(listFn, getFn, setFn)
      if not (listFn and getFn and setFn) then return end
      local list = pack(listFn())
      local states, filtered = {}, false
      for i = 1, list.n do
        states[i] = truthy(getFn(i))
        if not states[i] then filtered = true end
      end
      if filtered then
        later(function()
          -- Rebuild the previous combination.
          local first = true
          for i = 1, list.n do
            if states[i] then
              if first then setFn(i, 1, 1); first = false
              else setFn(i, 1, 0) end
            end
          end
          if first then
            for i = 1, list.n do setFn(i, 0, 0) end
          end
        end)
        setFn(0, 1, 1)
      end
    end
    clearGroup(GetTradeSkillSubClasses, GetTradeSkillSubClassFilter, SetTradeSkillSubClassFilter)
    clearGroup(GetTradeSkillInvSlots, GetTradeSkillInvSlotFilter, SetTradeSkillInvSlotFilter)

    local check = TradeSkillFrameAvailableFilterCheckButton
    if TradeSkillOnlyShowMakeable and check and check.GetChecked and truthy(check:GetChecked()) then
      later(function() TradeSkillOnlyShowMakeable(true) end)
      TradeSkillOnlyShowMakeable(false)
    end

    local box = TradeSkillFrameEditBox
    local text = box and box.GetText and box:GetText() or nil
    local minLevel, maxLevel
    if GetTradeSkillItemLevelFilter then
      minLevel, maxLevel = GetTradeSkillItemLevelFilter()
    end
    local hasLevels = (tonumber(minLevel) or 0) > 0 or (tonumber(maxLevel) or 0) > 0
    local hasText = type(text) == "string" and text ~= "" and text ~= _G.SEARCH
    if (hasText or hasLevels) and SetTradeSkillItemNameFilter then
      later(function()
        if hasText then
          SetTradeSkillItemNameFilter(hasLevels and nil or text)
        end
        if SetTradeSkillItemLevelFilter and hasLevels then
          SetTradeSkillItemLevelFilter(minLevel, maxLevel)
        end
      end)
      SetTradeSkillItemNameFilter("")
      if SetTradeSkillItemLevelFilter then SetTradeSkillItemLevelFilter(0, 0) end
    end

    if ExpandTradeSkillSubClass then
      for pass = 1, 3 do
        local any = false
        for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
          local name, kind, _, isExpanded = VP.Safe(GetTradeSkillInfo, i)
          if (kind == "header" or kind == "subheader") and not truthy(isExpanded) then
            collapsed[name] = true
            ExpandTradeSkillSubClass(i)
            any = true
          end
        end
        if not any then break end
      end
    end
    fn()
  end)

  for i = #restore, 1, -1 do pcall(restore[i]) end
  if CollapseTradeSkillSubClass and next(collapsed) then
    pcall(function()
      for i = (VP.Safe(GetNumTradeSkills) or 0), 1, -1 do
        local name, kind, _, isExpanded = VP.Safe(GetTradeSkillInfo, i)
        if (kind == "header" or kind == "subheader") and collapsed[name] and truthy(isExpanded) then
          CollapseTradeSkillSubClass(i)
        end
      end
    end)
  end
  if selectedName and selectedKind ~= "header" and SelectTradeSkill then
    pcall(function()
      for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
        local name, kind = VP.Safe(GetTradeSkillInfo, i)
        if name == selectedName and kind == selectedKind then
          local link = VP.Safe(GetTradeSkillRecipeLink, i)
          if not selectedLink or link == selectedLink then
            if VP.Safe(GetTradeSkillSelectionIndex) ~= i then SelectTradeSkill(i) end
            break
          end
        end
      end
    end)
  end
  scanningTrade = false
  R.changedView = (#restore > 0 or next(collapsed) ~= nil)
  if not ok then VP.Print("Ошибка проверки рецептов: " .. tostring(err)) end
  return ok
end

local function visibleSignature()
  local parts = {}
  for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
    local name, kind, _, ex = VP.Safe(GetTradeSkillInfo, i)
    parts[#parts + 1] = tostring(name) .. ":" .. tostring(kind) .. ":" .. tostring(truthy(ex))
  end
  return table.concat(parts, "|")
end

local lastSignature, lastScanTime

function R.ScanTrade(prof, full, showing)
  if scanningTrade or not VP.IsActive() then return false end
  prof = prof or currentProf()
  if not prof or not ownTradeWindow(prof, showing) then return false end

  local function recordVisible()
    local count = 0
    local seen = {}
    for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
      local _, kind = VP.Safe(GetTradeSkillInfo, i)
      if kind and kind ~= "header" and kind ~= "subheader" then count = count + 1 end
      local spell = R.TradeSpell(prof, i)
      if spell then
        seen[spell] = true
        P.MarkRecipeKnown(prof, spell)
      end
    end
    return count, seen
  end

  local t = GetTime and GetTime() or 0
  -- Filter restoration can itself generate an identical update event.
  -- Avoid toggling filters in an endless loop when nothing has changed.
  if full and not showing and R.changedView and lastSignature and t - lastScanTime < 1
      and visibleSignature() == lastSignature then
    recordVisible()
    return true
  end

  if full then
    local count, seen = 0, {}
    local ok = R.WithAllRecipes(function() count, seen = recordVisible() end)
    if ok and count > 0 then
      local d = VP.InitDB()
      d.recipesScanned = d.recipesScanned or {}
      d.recipesScanned[prof.key] = true
      -- The full list is authoritative: a stored "known" missing from it is corrected.
      local cache = d.recipes[prof.key]
      if type(cache) == "table" then
        for spell in pairs(cache) do
          local sp = tonumber(spell)
          if sp and prof.recipes[sp] and not seen[sp] then cache[spell] = nil end
        end
      end
      if d.recipesUnknown and type(d.recipesUnknown[prof.key]) == "table" then
        for spell in pairs(seen) do d.recipesUnknown[prof.key][spell] = nil end
      end
    end
    lastSignature = visibleSignature()
    lastScanTime = t
    return ok
  end
  recordVisible()
  return true
end

-- true: known; false: known to be missing after a full scan or trainer check; nil: unknown.
function P.KnowsRecipe(prof, spell)
  if VP.Safe(IsSpellKnown, spell) then
    P.MarkRecipeKnown(prof, spell)
    return true
  end
  local d = VP.InitDB()
  local cache = d.recipes[prof.key]
  if cache and cache[spell] then return true end
  local r = prof.recipes[spell]
  if r and r.source == "auto" then return true end
  if (d.recipesScanned and d.recipesScanned[prof.key])
      or (d.recipesUnknown and d.recipesUnknown[prof.key] and d.recipesUnknown[prof.key][spell]) then
    return false
  end
  return nil
end

function P.CacheTradeSkill(prof)
  return R.ScanTrade(prof, false, false)
end

local function professionEvent(event)
  if not VP.IsActive() then return end
  R.ScanTrade(currentProf(), true, event == "TRADE_SKILL_SHOW")
  VP.RequestUpdate()
end
VP.On("TRADE_SKILL_SHOW", professionEvent)
VP.On("TRADE_SKILL_UPDATE", professionEvent)

local lastTrainerTime, trainerChanged
local function trainerSignature()
  local parts = {}
  for i = 1, (VP.Safe(GetNumTrainerServices) or 0) do
    local name, sub, category = VP.Safe(GetTrainerServiceInfo, i)
    parts[#parts + 1] = tostring(name) .. ":" .. tostring(sub) .. ":" .. tostring(category)
  end
  return table.concat(parts, "|")
end
local lastTrainerSig

for _, ev in ipairs({ "TRAINER_SHOW", "TRAINER_UPDATE" }) do
  VP.On(ev, function(event)
    if not VP.IsActive() or scanningTrainer then return end
    local t = GetTime and GetTime() or 0
    if event == "TRAINER_UPDATE" and trainerChanged and t - lastTrainerTime < 1
        and trainerSignature() == lastTrainerSig then
      R.ScanTrainer(false)
    else
      R.ScanTrainer(true)
      lastTrainerTime = t
      lastTrainerSig = trainerSignature()
      trainerChanged = R.trainerChangedView
    end
    VP.RequestUpdate()
  end)
end
VP.On("TRAINER_CLOSED", function()
  if VP.IsActive() then VP.RequestUpdate() end
end)
VP.On("CHAT_MSG_SYSTEM", function(_, msg)
  -- Remember learning even if combat starts; this only stores persistent knowledge.
  if VP.InGroupInstance() then return end
  R.OnSystemMessage(msg)
end)
