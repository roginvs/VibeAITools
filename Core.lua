-- VibeProf - Core
-- Namespace, saved variables, event dispatch with raid/party and combat dormancy, slash commands.
-- Target: World of Warcraft 3.3.5a (Interface 30300), ruRU client.

local ADDON_NAME = "VibeProf"
local VP = {}
_G.VibeProf = VP

VP.name = ADDON_NAME
VP.version = GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version") or "0.2.3"
VP.professions = {}   -- data modules register here (Data_JC.lua, later others)
VP.profOrder = {}

local PREFIX = "|cffffb347VibeProf|r: "

-- The 3.3.5a font may render some punctuation incorrectly.
local REPLACEMENTS = {
  { "\195\151", "x" },
  { "\194\171", '"' }, { "\194\187", '"' },
  { "\226\128\148", "-" }, { "\226\128\147", "-" },
  { "\226\128\166", "..." },
  { "\194\160", " " },
}
function VP.Clean(s)
  s = tostring(s or "")
  for _, r in ipairs(REPLACEMENTS) do s = s:gsub(r[1], r[2]) end
  return s
end

function VP.Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. VP.Clean(msg))
  end
end

function VP.Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local res = { pcall(fn, ...) }
  if not res[1] then return nil end
  return unpack(res, 2, res.n or #res)
end

function VP.RegisterProfession(data)
  VP.professions[data.key] = data
  table.insert(VP.profOrder, data.key)
end

local defaults = {
  capPercent = 200,
  prof = "jc",
  choices = {},   -- [profKey] = { [stepId] = optionId }
  bank = nil,     -- { updatedAt = , items = { [itemID] = count } }
  recipes = {},   -- [profKey] = { [spellID] = true }
  button = nil,
  window = nil,
  hidden = false, -- launcher hidden by user
  mail = {},        -- [itemID] = count waiting in mailbox
  mailPending = {}, -- purchases awaiting confirmation
}

function VP.InitDB()
  if type(VibeProfDB) ~= "table" then VibeProfDB = {} end
  for k, v in pairs(defaults) do
    if VibeProfDB[k] == nil then
      if type(v) == "table" then VibeProfDB[k] = {} else VibeProfDB[k] = v end
    end
  end
  -- One-time migration of the old default cap (130%) to the new default (200%).
  if not VibeProfDB.capMigrated200 then
    if VibeProfDB.capPercent == 130 then VibeProfDB.capPercent = 200 end
    VibeProfDB.capMigrated200 = true
  end
  VP.db = VibeProfDB
  return VP.db
end

-- Money formatting: 123456 -> "12з 34с 56м"
function VP.Money(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then
    if s > 0 then return string.format("%dз %dс", g, s) end
    return string.format("%dз", g)
  elseif s > 0 then
    if c > 0 then return string.format("%dс %dм", s, c) end
    return string.format("%dс", s)
  end
  return string.format("%dм", c)
end

-- State: dormant in raid/party instances, paused in combat -------------------

function VP.InCombat()
  if InCombatLockdown and InCombatLockdown() then return true end
  if UnitAffectingCombat and UnitAffectingCombat("player") then return true end
  return false
end

function VP.InGroupInstance()
  if not IsInInstance then return false end
  local inInstance, kind = IsInInstance()
  if not inInstance then return false end
  return kind == "raid" or kind == "party"
end

-- "active", "combat" or "instance"
function VP.State()
  if VP.InGroupInstance() then return "instance" end
  if VP.InCombat() then return "combat" end
  return "active"
end

function VP.IsActive()
  return VP.State() == "active"
end

-- Event dispatch ------------------------------------------------------------

local handlers = {}
local registered = {}

-- Events kept while dormant in an instance (everything else is unregistered).
local KEEP_IN_INSTANCE = {
  PLAYER_ENTERING_WORLD = true,
  ZONE_CHANGED_NEW_AREA = true,
  PLAYER_REGEN_ENABLED = true,
  PLAYER_REGEN_DISABLED = true,
  ADDON_LOADED = true,
  PLAYER_LOGIN = true,
}

function VP.On(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
end

local eventFrame = CreateFrame("Frame", "VibeProfEventFrame")
VP.eventFrame = eventFrame

function VP.ApplyEventRegistration()
  local dormant = VP.InGroupInstance()
  for event in pairs(handlers) do
    local want = (not dormant) or KEEP_IN_INSTANCE[event]
    if want and not registered[event] then
      pcall(eventFrame.RegisterEvent, eventFrame, event)
      registered[event] = true
    elseif not want and registered[event] then
      pcall(eventFrame.UnregisterEvent, eventFrame, event)
      registered[event] = nil
    end
  end
  VP.dormant = dormant
end

VP.registeredEvents = registered

eventFrame:SetScript("OnEvent", function(self, event, ...)
  if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    VP.ApplyEventRegistration()
  end
  local list = handlers[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, event, ...)
    if not ok then
      VP.Print("|cffff4040Ошибка в " .. tostring(event) .. ":|r " .. tostring(err))
    end
  end
end)

VP.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON_NAME then return end
  VP.InitDB()
end)

VP.On("PLAYER_LOGIN", function()
  VP.InitDB()
  VP.ApplyEventRegistration()
  if VP.UI and VP.UI.Init then VP.UI.Init() end
  VP.ApplyState()
end)

-- Called on state changes: hides or restores frames.
function VP.ApplyState()
  if VP.UI and VP.UI.ApplyState then VP.UI.ApplyState() end
end

VP.On("PLAYER_ENTERING_WORLD", function() VP.ApplyState(); VP.RequestUpdate() end)
VP.On("ZONE_CHANGED_NEW_AREA", function() VP.ApplyState(); VP.RequestUpdate() end)
VP.On("PLAYER_REGEN_DISABLED", function() VP.ApplyState() end)
VP.On("PLAYER_REGEN_ENABLED", function() VP.ApplyState(); VP.RequestUpdate() end)

-- Throttled updates ---------------------------------------------------------

local updateFrame = CreateFrame("Frame", "VibeProfUpdateFrame")
updateFrame:Hide()
local pending, elapsedAcc = false, 0
local THROTTLE = 0.4

function VP.RequestUpdate()
  if not VP.IsActive() then return end
  pending = true
  updateFrame:Show()
end

updateFrame:SetScript("OnUpdate", function(self, elapsed)
  elapsedAcc = elapsedAcc + (elapsed or 0)
  if not pending then self:Hide(); return end
  if elapsedAcc < THROTTLE then return end
  elapsedAcc = 0
  pending = false
  self:Hide()
  if not VP.IsActive() then return end
  if VP.Refresh then
    local ok, err = pcall(VP.Refresh)
    if not ok then VP.Print("|cffff4040Ошибка обновления:|r " .. tostring(err)) end
  end
end)

for _, ev in ipairs({ "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
  "SKILL_LINES_CHANGED", "TRADE_SKILL_UPDATE", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
  "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE",
  "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED" }) do
  VP.On(ev, function() VP.RequestUpdate() end)
end

-- Slash commands ------------------------------------------------------------

SLASH_VIBEPROF1 = "/vibeprof"
SlashCmdList["VIBEPROF"] = function(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, arg = msg:match("^(%S*)%s*(.-)$")
  cmd = string.lower(cmd or "")
  local db = VP.InitDB()
  if cmd == "reset" then
    if VP.UI and VP.UI.ResetPositions then VP.UI.ResetPositions() end
    VP.Print("Положение кнопки и окна сброшено.")
  elseif cmd == "cap" then
    local n = tonumber(arg)
    if n and n >= 100 and n <= 1000 then
      db.capPercent = math.floor(n)
      -- Re-evaluate the auction list already on screen (no new query, no purchase).
      local A = VP.Auction
      local plan = VP.plan
      if A and plan and VP.IsActive() and A.IsOpen() and A.itemID and (A.results or A.scanInfo) and not A.waiting then
        local buy = VP.UI and VP.UI.NextBuy(plan)
        if buy and buy.id == A.itemID then
          A.resultsReady = true
          A.confirm = nil
        end
      end
      VP.Print("Потолок цены: " .. db.capPercent .. "% от цены Аукционатора.")
      VP.RequestUpdate()
    else
      VP.Print("Сейчас потолок цены: " .. tostring(db.capPercent) .. "%. Изменить: /vibeprof cap 200 (от 100 до 1000).")
    end
  elseif cmd == "help" then
    VP.Print("/vibeprof - показать/скрыть окно; /vibeprof reset - вернуть кнопку и окно на место; /vibeprof cap <процент> - потолок цены от цены Аукционатора (по умолчанию 200); /vibeprof button - показать/скрыть кнопку; /vibeprof help - эта справка.")
  elseif cmd == "button" then
    db.hidden = not db.hidden
    VP.ApplyState()
  else
    if VP.UI and VP.UI.ToggleWindow then VP.UI.ToggleWindow() end
  end
end

VP.ApplyEventRegistration()
