-- VibeProf - Recipes
-- Persistent detection of learned recipes from trainer, system messages and profession window.

local VP = _G.VibeProf
local P = VP.Planner
local R = {}
VP.Recipes = R

local function truthy(v) return v ~= nil and v ~= false and v ~= 0 end

local function currentProf()
  local d = VP.InitDB()
  if d.tab == "bs" then return VP.professions.bs end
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
  local spell = type(link) == "string" and (tonumber((link:match("enchant:(%d+)"))) or tonumber((link:match("spell:(%d+)"))))
  if spell and prof.recipes[spell] then return spell end
  local found = matchName(prof, name)
  return found[1]
end

-- Read-only check: is the list already showing every recipe?
local function fullyVisible(collapsed, count)
  if collapsed or count == 0 then return false end
  if not truthy(VP.Safe(GetTradeSkillSubClassFilter, 0)) then return false end
  if not truthy(VP.Safe(GetTradeSkillInvSlotFilter, 0)) then return false end
  local check = TradeSkillFrameAvailableFilterCheckButton
  if check and check.GetChecked and truthy(check:GetChecked()) then return false end
  local box = TradeSkillFrameEditBox
  local text = box and box.GetText and box:GetText() or nil
  if type(text) == "string" and text ~= "" and text ~= _G.SEARCH then return false end
  local minLevel, maxLevel = VP.Safe(GetTradeSkillItemLevelFilter)
  if (tonumber(minLevel) or 0) > 0 or (tonumber(maxLevel) or 0) > 0 then return false end
  return true
end

-- Scanning never changes headers, filters, search text or selection.
function R.ScanTrade(prof, full, showing)
  if scanningTrade or not VP.IsActive() then return false end
  prof = prof or currentProf()
  if not prof or not ownTradeWindow(prof, showing) then return false end
  scanningTrade = true
  local ok, err = pcall(function()
    local d = VP.InitDB()
    local count, seen, collapsed = 0, {}, false
    for i = 1, (VP.Safe(GetNumTradeSkills) or 0) do
      local _, kind, _, expanded = VP.Safe(GetTradeSkillInfo, i)
      if kind == "header" or kind == "subheader" then
        if not truthy(expanded) then collapsed = true end
      elseif kind then
        count = count + 1
        local spell = R.TradeSpell(prof, i)
        if spell then
          seen[spell] = true
          P.MarkRecipeKnown(prof, spell)
        end
      end
    end
    if d.recipesUnknown and type(d.recipesUnknown[prof.key]) == "table" then
      for spell in pairs(seen) do d.recipesUnknown[prof.key][spell] = nil end
    end
    -- Only a list that is already complete and unfiltered is authoritative.
    if full and fullyVisible(collapsed, count) then
      d.recipesScanned = d.recipesScanned or {}
      d.recipesScanned[prof.key] = true
      local cache = d.recipes[prof.key]
      if type(cache) == "table" then
        for spell in pairs(cache) do
          local sp = tonumber(spell)
          if sp and prof.recipes[sp] and not seen[sp] then cache[spell] = nil end
        end
      end
    end
  end)
  scanningTrade = false
  if not ok then
    VP.RecordError("проверка рецептов", err)
  end
  return ok
end

local repairedThisSession = false
local repairWaiting = false

-- One-time repair of filters broken by versions up to 0.2.4.
-- Those versions treated "all" as no individual filter selected and then
-- disabled every individual subclass and inventory slot.
function R.RepairTradeList(showing)
  local prof = VP.professions.jc
  if not prof or not ownTradeWindow(prof, showing) then return false end
  local d = VP.InitDB()
  if repairedThisSession or d.tradeFilterRepair025 then return false end
  if not VP.IsActive() then
    repairWaiting = true
    return false
  end
  if type(SetTradeSkillSubClassFilter) ~= "function" or type(SetTradeSkillInvSlotFilter) ~= "function" then
    return false
  end

  -- Set guards before any call: filter changes can fire TRADE_SKILL_UPDATE.
  repairedThisSession = true
  repairWaiting = false
  d.tradeFilterRepair025 = true
  local previous = scanningTrade
  scanningTrade = true
  local ok, err = pcall(function()
    -- 3.3.5: (index, onOff, exclusive), as used by Blizzard_TradeSkillUI.
    SetTradeSkillSubClassFilter(0, 1, 1)
    SetTradeSkillInvSlotFilter(0, 1, 1)

    local sub = TradeSkillSubClassDropDown
    local inv = TradeSkillInvSlotDropDown
    if UIDropDownMenu_SetSelectedID then
      if sub then UIDropDownMenu_SetSelectedID(sub, 1) end
      if inv then UIDropDownMenu_SetSelectedID(inv, 1) end
    end
    if UIDropDownMenu_SetText then
      if sub then UIDropDownMenu_SetText(sub, _G.ALL_SUBCLASSES or "Все подклассы") end
      if inv then UIDropDownMenu_SetText(inv, _G.ALL_INVENTORY_SLOTS or "Все ячейки") end
    end
    if inv then inv.selected = nil end

    -- There is no getter for the internal name filter, so clear it once.
    if SetTradeSkillItemNameFilter then SetTradeSkillItemNameFilter("") end
    if SetTradeSkillItemLevelFilter then
      local minLevel, maxLevel = VP.Safe(GetTradeSkillItemLevelFilter)
      if not GetTradeSkillItemLevelFilter or (tonumber(minLevel) or 0) ~= 0
          or (tonumber(maxLevel) or 0) ~= 0 then
        SetTradeSkillItemLevelFilter(0, 0)
      end
    end
    local box = TradeSkillFrameEditBox
    if box and box.GetText and box.SetText and _G.SEARCH then
      local text = box:GetText()
      if text ~= _G.SEARCH and not (box.HasFocus and box:HasFocus()) then
        box:SetText(_G.SEARCH)
      end
    end
    if TradeSkillOnlyShowMakeable then
      TradeSkillOnlyShowMakeable(false)
      local check = TradeSkillFrameAvailableFilterCheckButton
      if check and check.SetChecked then check:SetChecked(false) end
    end

    if VP.Safe(GetNumTradeSkills) == 1 and ExpandTradeSkillSubClass then
      local _, kind, _, expanded = VP.Safe(GetTradeSkillInfo, 1)
      if (kind == "header" or kind == "subheader") and not truthy(expanded) then
        ExpandTradeSkillSubClass(0)
      end
    end
    if type(TradeSkillFrame_Update) == "function" and TradeSkillFrame:IsShown() then
      TradeSkillFrame_Update()
    end
  end)
  scanningTrade = previous
  if not ok then VP.RecordError("восстановление фильтров ювелирного дела", err) end
  return ok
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
  if scanningTrade then return end
  if event == "TRADE_SKILL_SHOW" or repairWaiting then
    R.RepairTradeList(event == "TRADE_SKILL_SHOW")
  end
  if not VP.IsActive() then return end
  R.ScanTrade(currentProf(), true, event == "TRADE_SKILL_SHOW")
  VP.RequestUpdate()
end
VP.On("TRADE_SKILL_SHOW", professionEvent)
VP.On("TRADE_SKILL_UPDATE", professionEvent)
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do
  VP.On(ev, function()
    if scanningTrade then return end
    if R.RepairTradeList(false) then
      R.ScanTrade(currentProf(), true, false)
      VP.RequestUpdate()
    end
  end)
end
VP.On("PLAYER_REGEN_ENABLED", function()
  if repairWaiting and not scanningTrade and R.RepairTradeList(false) then
    R.ScanTrade(currentProf(), true, false)
    VP.RequestUpdate()
  end
end)
VP.On("TRADE_SKILL_CLOSE", function()
  -- If the window closed before a deferred repair, wait for the next JC opening.
  repairWaiting = false
end)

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
