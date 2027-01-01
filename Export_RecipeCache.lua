-- VibeExport - RecipeCache
-- Trade skill (profession) windows are only readable while open, so we snapshot the
-- player's own learned recipes into VibeAIToolsExportDB.recipes[professionName] whenever a
-- trade skill window is opened or updated. Linked recipes (from chat) and guild
-- views are ignored.

local VE = _G.VibeExport
local Recipes = {}
VE.Recipes = Recipes

local busy = false

local function truthy(v)
  return v ~= nil and v ~= false and v ~= 0
end

-- True if the currently shown trade skill belongs to someone else.
function Recipes.IsForeign()
  if truthy(VE.Safe(IsTradeSkillLinked)) then return true end
  if truthy(VE.Safe(IsTradeSkillGuild)) then return true end
  return false
end

function Recipes.IsOpen()
  if TradeSkillFrame and TradeSkillFrame.IsShown then
    local ok, shown = pcall(TradeSkillFrame.IsShown, TradeSkillFrame)
    if ok and shown then return true end
  end
  return false
end

-- Detect active trade skill filters (they hide recipes from the list).
local function detectFilters()
  local filters = {}
  if GetTradeSkillSubClassFilter then
    local all = VE.Safe(GetTradeSkillSubClassFilter, 0)
    if not truthy(all) then table.insert(filters, "subclass") end
  end
  if GetTradeSkillInvSlotFilter then
    local all = VE.Safe(GetTradeSkillInvSlotFilter, 0)
    if not truthy(all) then table.insert(filters, "slot") end
  end
  local cb = _G.TradeSkillFrameAvailableFilterCheckButton
  if cb and cb.GetChecked and truthy(VE.Safe(cb.GetChecked, cb)) then
    table.insert(filters, "only makeable")
  end
  local eb = _G.TradeSkillFrameEditBox
  if eb and eb.GetText then
    local text = VE.Safe(eb.GetText, eb)
    if type(text) == "string" and text ~= "" and text ~= _G.SEARCH then
      table.insert(filters, "search")
    end
  end
  return filters
end

-- Expand collapsed recipe headers; returns list of collapsed header names.
local function expandHeaders()
  local collapsed = {}
  if not ExpandTradeSkillSubClass then return collapsed end
  for _ = 1, 60 do
    local found = false
    local n = VE.Safe(GetNumTradeSkills) or 0
    for i = 1, n do
      local name, skillType, _, isExpanded = VE.Safe(GetTradeSkillInfo, i)
      if (skillType == "header" or skillType == "subheader") and not isExpanded then
        table.insert(collapsed, { name = name, skillType = skillType })
        pcall(ExpandTradeSkillSubClass, i)
        found = true
        break
      end
    end
    if not found then break end
  end
  return collapsed
end

local function restoreHeaders(collapsed)
  if not CollapseTradeSkillSubClass or #collapsed == 0 then return end
  -- Collapse from the bottom so indices of earlier headers stay valid.
  for c = #collapsed, 1, -1 do
    local target = collapsed[c]
    local n = VE.Safe(GetNumTradeSkills) or 0
    for i = n, 1, -1 do
      local name, skillType, _, isExpanded = VE.Safe(GetTradeSkillInfo, i)
      if name == target.name and skillType == target.skillType and isExpanded then
        pcall(CollapseTradeSkillSubClass, i)
        break
      end
    end
  end
end

local function readRecipes()
  local list = {}
  local header = nil
  local n = VE.Safe(GetNumTradeSkills) or 0
  for i = 1, n do
    local name, skillType = VE.Safe(GetTradeSkillInfo, i)
    if name then
      if skillType == "header" or skillType == "subheader" then
        header = name
      else
        local spellID, itemID
        local rlink = VE.Safe(GetTradeSkillRecipeLink, i)
        if type(rlink) == "string" then
          spellID = tonumber(rlink:match("enchant:(%d+)")) or tonumber(rlink:match("spell:(%d+)"))
        end
        local ilink = VE.Safe(GetTradeSkillItemLink, i)
        if type(ilink) == "string" then
          itemID = tonumber(ilink:match("item:(%d+)"))
        end
        table.insert(list, {
          name = name,
          spellID = spellID,
          itemID = itemID,
          difficulty = skillType,
          category = header,
        })
      end
    end
  end
  return list
end

-- Snapshot the currently open trade skill. Returns true if cached.
function Recipes.Snapshot()
  if busy then return false end
  if not GetTradeSkillLine or not GetNumTradeSkills then return false end
  if Recipes.IsForeign() then return false end

  local profName, rank, maxRank, modifier = VE.Safe(GetTradeSkillLine)
  if type(profName) ~= "string" or profName == "" or profName == "UNKNOWN" then return false end

  busy = true
  local ok, err = pcall(function()
    local filters = detectFilters()
    local collapsed = expandHeaders()
    local okRead, list = pcall(readRecipes)
    restoreHeaders(collapsed)
    if not okRead then error(list) end

    local db = VE.InitDB()
    db.recipes = db.recipes or {}
    local prev = db.recipes[profName]
    -- If filters hide recipes and we already have a larger cached list, keep the larger one.
    if #filters > 0 and prev and prev.recipes and #prev.recipes > #list then
      prev.filteredSeenAt = time()
      return
    end
    db.recipes[profName] = {
      name = profName,
      rank = tonumber(rank),
      maxRank = tonumber(maxRank),
      modifier = tonumber(modifier),
      updatedAt = time(),
      filtered = (#filters > 0) and table.concat(filters, ", ") or nil,
      recipes = list,
    }
  end)
  busy = false
  if not ok then
    VE.Print("|cffff4040Recipe cache error:|r " .. tostring(err))
    return false
  end
  return true
end

-- Deferred snapshot so the client finishes updating the list first.
local pending = false
Recipes.frame = CreateFrame("Frame", "VibeExportRecipeFrame")
Recipes.frame:Hide()
Recipes.frame:SetScript("OnUpdate", function(self, elapsed)
  if not pending then self:Hide(); return end
  Recipes.timer = (Recipes.timer or 0) + elapsed
  if Recipes.timer >= 0.15 then
    pending = false
    self:Hide()
    pcall(Recipes.Snapshot)
  end
end)

local function schedule()
  if busy then return end
  pending = true
  Recipes.timer = 0
  Recipes.frame:Show()
end
Recipes.Schedule = schedule

VE.On("TRADE_SKILL_SHOW", function() schedule() end)
VE.On("TRADE_SKILL_UPDATE", function()
  if not busy then schedule() end
end)
VE.On("TRADE_SKILL_CLOSE", function()
  -- Data may still be readable right at close; try once, guarded.
  if not busy and not Recipes.IsForeign() and (VE.Safe(GetNumTradeSkills) or 0) > 0 then
    pcall(Recipes.Snapshot)
  end
end)

for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_CLOSE" }) do
  pcall(VE.eventFrame.RegisterEvent, VE.eventFrame, ev)
end
