-- VibeAITools - Core
-- Namespace, saved variables, event dispatch with raid/party and combat dormancy, slash commands.
-- Target: World of Warcraft 3.3.5a (Interface 30300), ruRU client.

local ADDON_NAME = "VibeAITools"
local VP = {}
_G.VibeProf = VP
_G.VibeAITools = VP

VP.name = ADDON_NAME
VP.version = GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version") or "0.7.0"
VP.professions = {}   -- data modules register here (Data_JC.lua, later others)
VP.profOrder = {}
VP.UI = VP.UI or {}   -- filled by Decision/Text/Actions/UI/Options/Tooltip

local PREFIX = "|cffffb347VibeAITools|r: "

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

-- Pack preserving nil holes: WoW 3.3.5a APIs return nil for false booleans in the middle of tuples.
local function pack(...)
  return { n = select("#", ...), ... }
end

function VP.Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local res = pack(pcall(fn, ...))
  if not res[1] then return nil end
  return unpack(res, 2, res.n)
end

-- Russian pluralization: VP.Plural(n, "вещь", "вещи", "вещей")
function VP.Plural(n, one, few, many)
  n = math.abs(math.floor(tonumber(n) or 0))
  local m100 = n % 100
  local m10 = n % 10
  if m100 >= 11 and m100 <= 19 then return many end
  if m10 == 1 then return one end
  if m10 >= 2 and m10 <= 4 then return few end
  return many
end

function VP.RegisterProfession(data)
  VP.professions[data.key] = data
  table.insert(VP.profOrder, data.key)
  VP.profGeneration = (VP.profGeneration or 0) + 1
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
  mailMeta = {},    -- [itemID] = { at, confirmed, verified }
  mailPending = {}, -- purchases awaiting confirmation
  spent = nil,      -- { purchases, training, sales, steps }
  bulk = nil,       -- { on, target, auth, budget, spent, base }
  sellAH = true,    -- sell surplus on the auction house when it pays clearly more
  sellFirst = true, -- post all AH-destined surplus before buying or crafting
  auction48h = true, -- post auctions for 48h (otherwise 24h)
  workMode = "level",  -- "level" or "earn"
  earnBatch = 10,     -- earn: batch per product and rotation round
  earnMax = 30,       -- earn: max stock per cut
  sellPriceMode = "fast", -- "fast" sells quickly, "high" posts at lowest - 1c
  autoBags = true,  -- move profession items into the bag holding the profession tool
  autoBagsEvict = true, -- evict unrelated items from the tool bag when full
}

VP.SCHEMA = 2

local function copyDefaults(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copyDefaults(x) end
  return r
end

VP.settingOwners = {}
function VP.RegisterSettings(owner, values)
  assert(type(owner) == "string" and type(values) == "table", "settings owner/table required")
  local fields = {}
  for key, value in pairs(values) do
    assert(defaults[key] == nil, "duplicate setting: " .. key)
    defaults[key] = copyDefaults(value)
    fields[#fields + 1] = key
  end
  table.sort(fields)
  VP.settingOwners[owner] = fields
  VP.dbValidated = nil
  if VP.Store then VP.Store.OWNERS[owner] = fields end
end

local function validID(id)
  id = tonumber(id)
  return id and id > 0 and id == math.floor(id) and id or nil
end

local function cleanCounts(t, known)
  local out = {}
  if type(t) ~= "table" then return out end
  for id, n in pairs(t) do
    local iid = validID(id)
    n = tonumber(n)
    if iid and n and n > 0 and (not known or known(iid)) then
      out[iid] = math.floor(n)
    end
  end
  return out
end

local function knownItem(id)
  for _, prof in pairs(VP.professions) do
    if prof.items and prof.items[id] then return true end
    if VP.Mail and VP.Mail.IsPlanItem and VP.Mail.IsPlanItem(prof, id) then return true end
  end
  return false
end

local function knownSpell(spell)
  for _, prof in pairs(VP.professions) do
    if prof.recipes and prof.recipes[spell] then return true end
  end
  return false
end

local function validPos(p)
  if type(p) ~= "table" then return nil end
  if type(p.point) ~= "string" or type(p.relPoint) ~= "string" then return nil end
  if type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
  return p
end

-- Validate saved data. Each section is checked separately, so one corrupt
-- section is reset without touching the others.
function VP.ValidateDB(d)
  local fixed = {}
  local function section(name, fn)
    local ok = pcall(fn)
    if not ok then
      d[name] = copyDefaults(defaults[name])
      fixed[#fixed + 1] = name
    end
  end

  section("workMode", function()
    if d.workMode ~= "level" and d.workMode ~= "earn" then d.workMode = "level" end
  end)
  section("earnLimit", function()
    -- 0.13.7: old earnLimit becomes the batch, except old defaults 3/10 -> 20.
    if not d.earnSplit then
      d.earnSplit = true
      local old = tonumber(d.earnLimit)
      if old and old ~= 3 and old ~= 10 then d.earnBatch = old else d.earnBatch = 10 end
    end
    local b = tonumber(d.earnBatch)
    d.earnBatch = b and math.max(1, math.min(50, math.floor(b))) or 10
    if not d.earnRoundRobin1519 then
      if d.earnBatch == 20 then d.earnBatch = 10 end
      d.earnRoundRobin1519 = true
    end
    local m = tonumber(d.earnMax)
    d.earnMax = m and math.max(1, math.min(50, math.floor(m))) or 30
  end)
  section("sellPriceMode", function()
    if d.sellPriceMode ~= "fast" and d.sellPriceMode ~= "high" then d.sellPriceMode = defaults.sellPriceMode end
  end)

  section("auction48h", function()
    if type(d.auction48h) ~= "boolean" then d.auction48h = defaults.auction48h end
  end)
  section("autoBags", function()
    if type(d.autoBags) ~= "boolean" then d.autoBags = defaults.autoBags end
    if type(d.autoBagsEvict) ~= "boolean" then d.autoBagsEvict = defaults.autoBagsEvict end
  end)
  section("shoppingSteps", function()
    if d.shoppingSteps ~= nil then
      local value = tonumber(d.shoppingSteps)
      d.shoppingSteps = value and value == value and math.max(0, math.min(1000, math.floor(value))) or nil
    end
  end)
  section("capPercent", function()
    local n = tonumber(d.capPercent)
    if not n then d.capPercent = defaults.capPercent
    else d.capPercent = math.max(100, math.min(1000, math.floor(n))) end
  end)
  section("prof", function()
    if type(d.prof) ~= "string" or not VP.professions[d.prof] then d.prof = "jc" end
  end)
  section("hidden", function()
    if type(d.hidden) ~= "boolean" then d.hidden = false end
  end)
  section("button", function() d.button = validPos(d.button) end)
  section("window", function() d.window = validPos(d.window) end)
  section("choices", function()
    if type(d.choices) ~= "table" then d.choices = {}; return end
    for key, steps in pairs(d.choices) do
      if type(key) ~= "string" or type(steps) ~= "table" then
        d.choices[key] = nil
      else
        for sid, oid in pairs(steps) do
          if type(sid) ~= "string" or type(oid) ~= "string" then steps[sid] = nil end
        end
      end
    end
  end)
  section("bank", function()
    if d.bank == nil then return end
    if type(d.bank) ~= "table" or type(d.bank.items) ~= "table" then d.bank = nil; return end
    d.bank.items = cleanCounts(d.bank.items)
    local at = tonumber(d.bank.updatedAt)
    if not at or at <= 0 then d.bank = nil else d.bank.updatedAt = at end
  end)
  section("recipes", function()
    if type(d.recipes) ~= "table" then d.recipes = {}; return end
    for key, set in pairs(d.recipes) do
      if type(set) ~= "table" then d.recipes[key] = nil
      else
        for spell, v in pairs(set) do
          local sp = validID(spell)
          if not sp or v ~= true or not knownSpell(sp) then set[spell] = nil
          elseif sp ~= spell then set[spell] = nil; set[sp] = true end
        end
      end
    end
  end)
  section("recipesUnknown", function()
    if d.recipesUnknown == nil then return end
    if type(d.recipesUnknown) ~= "table" then d.recipesUnknown = {}; return end
    for key, set in pairs(d.recipesUnknown) do
      if type(set) ~= "table" then d.recipesUnknown[key] = nil
      else
        for spell, v in pairs(set) do
          if not validID(spell) or v ~= true or not knownSpell(tonumber(spell)) then set[spell] = nil end
        end
      end
    end
  end)
  section("recipesScanned", function()
    if d.recipesScanned == nil then return end
    if type(d.recipesScanned) ~= "table" then d.recipesScanned = {}; return end
    for key, v in pairs(d.recipesScanned) do
      if type(key) ~= "string" or v ~= true then d.recipesScanned[key] = nil end
    end
  end)
  section("spent", function()
    if d.spent == nil then return end
    if type(d.spent) ~= "table" then d.spent = nil; return end
    local function money(v)
      v = tonumber(v)
      if not v or v ~= v or v < 0 then return 0 end
      return math.floor(v)
    end
    d.spent.purchases = money(d.spent.purchases)
    d.spent.training = money(d.spent.training)
    d.spent.sales = money(d.spent.sales)
    if type(d.spent.steps) ~= "table" then d.spent.steps = {} end
    for key, e in pairs(d.spent.steps) do
      if type(key) ~= "string" or type(e) ~= "table" then
        d.spent.steps[key] = nil
      else
        e.purchases = money(e.purchases)
        e.training = money(e.training)
        e.sales = money(e.sales)
      end
    end
  end)
  section("mail", function()
    d.mail = cleanCounts(d.mail, knownItem)
  end)
  section("mailMeta", function()
    if type(d.mailMeta) ~= "table" then d.mailMeta = {}; return end
    for id, m in pairs(d.mailMeta) do
      local iid = validID(id)
      if not iid or type(m) ~= "table" or not tonumber(m.at) then
        d.mailMeta[id] = nil
      else
        m.at = tonumber(m.at)
        m.confirmed = m.confirmed and true or false
        m.verified = m.verified and true or false
        if iid ~= id then d.mailMeta[id] = nil; d.mailMeta[iid] = m end
      end
    end
  end)
  section("mailBuys", function()
    if d.mailBuys == nil then return end
    if type(d.mailBuys) ~= "table" then d.mailBuys = {}; return end
    local out, seen = {}, {}
    for _, r in ipairs(d.mailBuys) do
      if type(r) == "table" and validID(r.id) and tonumber(r.count) and tonumber(r.count) > 0 and tonumber(r.at) then
        local key = r.key
        if not (key and seen[key]) then
          if key then seen[key] = true end
          out[#out + 1] = {
            id = validID(r.id), count = math.floor(tonumber(r.count)), at = tonumber(r.at),
            state = r.state == "inbox" and "inbox" or "transit",
            key = type(key) == "string" and key or nil,
          }
        end
      end
    end
    d.mailBuys = out
  end)
  section("mailPending", function()
    if type(d.mailPending) ~= "table" then d.mailPending = {}; return end
    local out = {}
    for _, p in ipairs(d.mailPending) do
      if type(p) == "table" and validID(p.id) and tonumber(p.count) and tonumber(p.count) > 0
          and tonumber(p.buyout) and tonumber(p.at) then
        p.id = validID(p.id)
        p.count = math.floor(tonumber(p.count))
        p.buyout = tonumber(p.buyout)
        p.at = tonumber(p.at)
        out[#out + 1] = p
      end
    end
    d.mailPending = out
  end)
  section("milestones", function()
    if d.milestones ~= nil and type(d.milestones) ~= "table" then d.milestones = {} end
  end)
  section("debug", function()
    if d.debug == nil then return end
    if type(d.debug) ~= "table" then d.debug = {}; return end
    local limit = (VP.Debug and VP.Debug.LIMIT) or 100
    local out = {}
    for _, line in ipairs(d.debug) do
      if type(line) == "string" then out[#out + 1] = line end
    end
    while #out > limit do table.remove(out, 1) end
    d.debug = out
  end)
  section("lastError", function()
    if d.lastError ~= nil and type(d.lastError) ~= "string" then d.lastError = nil end
    if d.lastErrorAt ~= nil and type(d.lastErrorAt) ~= "number" then d.lastErrorAt = nil end
    if d.lastErrorStack ~= nil and type(d.lastErrorStack) ~= "string" then d.lastErrorStack = nil end
  end)
  for _, fields in pairs(VP.settingOwners) do
    for _, key in ipairs(fields) do
      if type(d[key]) ~= type(defaults[key]) then d[key] = copyDefaults(defaults[key]) end
    end
  end
  d.schema = VP.SCHEMA
  return fixed
end

-- WotLK 3.3.5a StartAuction / CalculateAuctionDeposit: 2 = 24 hours, 3 = 48 hours.
function VP.AuctionDuration()
  local d = _G.VibeAIToolsDB
  if type(d) == "table" and d.auction48h == false then return 2 end
  return 3
end

function VP.InitDB()
  if type(VibeAIToolsDB) ~= "table" then VibeAIToolsDB = {} end
  for k, v in pairs(defaults) do
    if VibeAIToolsDB[k] == nil then VibeAIToolsDB[k] = copyDefaults(v) end
  end
  -- One-time migration of the old default cap (130%) to the new default (200%).
  if not VibeAIToolsDB.capMigrated200 then
    if VibeAIToolsDB.capPercent == 130 then VibeAIToolsDB.capPercent = 200 end
    VibeAIToolsDB.capMigrated200 = true
  end
  -- 0.10.7 changed the default to off; restore eviction from the jewelcrafting kit bag once.
  if not VibeAIToolsDB.evictDefault108 then
    VibeAIToolsDB.autoBagsEvict = true
    VibeAIToolsDB.evictDefault108 = true
  end
  if not VibeAIToolsDB.sellFirstDefault109 then
    VibeAIToolsDB.sellFirst = true
    VibeAIToolsDB.sellFirstDefault109 = true
  end
  -- 0.11.0: enchant own equipped items by default (once).
  if not VibeAIToolsDB.enchOwnDefault110 then
    VibeAIToolsDB.enchOwnGear = true
    VibeAIToolsDB.enchOwnDefault110 = true
  end
  -- The launcher is the only way into the window, so restore it if an older version hid it.
  if not VibeAIToolsDB.launcherShown041 then
    VibeAIToolsDB.hidden = false
    VibeAIToolsDB.launcherShown041 = true
  end
  if VibeAIToolsDB.mailMeta == nil then VibeAIToolsDB.mailMeta = {} end
  if VP.db ~= VibeAIToolsDB or VibeAIToolsDB.schema ~= VP.SCHEMA or not VP.dbValidated then
    local ok, fixed = pcall(VP.ValidateDB, VibeAIToolsDB)
    if not ok then
      -- Validation itself failed: keep going with defaults for missing sections only.
      fixed = nil
    end
    VP.dbValidated = true
    if type(fixed) == "table" and #fixed > 0 then
      VP.lastError = "Исправлены сохранённые данные: " .. table.concat(fixed, ", ")
    end
  end
  VP.db = VibeAIToolsDB
  if VP.Store then VP.Store.Bind() end
  -- An error saved by an older addon version is stale: it was fixed by the update.
  if VibeAIToolsDB.lastError and VibeAIToolsDB.lastErrorVersion ~= VP.version then
    VibeAIToolsDB.lastError, VibeAIToolsDB.lastErrorAt, VibeAIToolsDB.lastErrorStack = nil, nil, nil
  end
  if VP.lastError == nil and type(VibeAIToolsDB.lastError) == "string" then
    VP.lastError = VibeAIToolsDB.lastError
    VP.lastErrorAt = VibeAIToolsDB.lastErrorAt
  end
  return VP.db
end

function VP.RecordError(where, err)
  local stack = debugstack and debugstack(2, 8, 0) or ""
  VP.lastError = tostring(where) .. ": " .. tostring(err)
  VP.lastErrorAt = time and time() or 0
  local db = VP.InitDB()
  db.lastError = VP.lastError
  db.lastErrorAt = VP.lastErrorAt
  db.lastErrorStack = stack
  db.lastErrorVersion = VP.version
  if VP.Debug then VP.Debug.Add("ошибка " .. VP.lastError .. " " .. tostring(stack):gsub("\n", " | ")) end
end

-- Money formatting: 123456 -> "12з 34с 56м"
-- Always shows gold, silver and copper: 77989559 -> "7798з 95с 59м".
function VP.MoneyFull(copper)
  copper = math.floor(tonumber(copper) or 0)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  return string.format("%s%dз %dс %dм", sign, math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100)
end

function VP.Money(copper)
  copper = math.floor(tonumber(copper) or 0)
  local sign = copper < 0 and "-" or ""
  copper = math.abs(copper)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then
    if s > 0 then return string.format("%s%dз %dс", sign, g, s) end
    return string.format("%s%dз", sign, g)
  elseif s > 0 then
    if c > 0 then return string.format("%s%dс %dм", sign, s, c) end
    return string.format("%s%dс", sign, s)
  end
  return string.format("%s%dм", sign, c)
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

-- In dungeon/raid instances the addon wakes only for the duration of a user click.
local wakeDepth = 0

function VP.IsPassive()
  return VP.InGroupInstance() and not VP.InCombat()
end

function VP.IsActive()
  if wakeDepth > 0 and VP.InGroupInstance() then return not VP.InCombat() end
  return VP.State() == "active"
end

-- Once per session, on the first addon click: warn when Auctionator prices are old or missing.
VP.PRICE_STALE_DAYS = 3
local freshnessChecked = false
function VP.CheckPriceFreshness()
  if freshnessChecked then return end
  freshnessChecked = true
  local now = time and time() or 0
  local scanned = tonumber(_G.AUCTIONATOR_LAST_SCAN_TIME)
  if not _G.AUCTIONATOR_PRICE_DATABASE then
    VP.Print("|cffff8000Цен Аукционатора нет (аддон не загружен?). Покупка и продажа будут без рыночных цен.|r")
  elseif not scanned or scanned <= 0 then
    VP.Print("|cffff8000Аукционатор ещё ни разу не делал полное сканирование. Сделай его на аукционе, иначе цены неточные.|r")
  elseif now - scanned > VP.PRICE_STALE_DAYS * 86400 then
    local days = math.floor((now - scanned) / 86400)
    VP.Print("|cffff8000Цены Аукционатора устарели: последнее полное сканирование " .. days
      .. " дн. назад. Сделай полное сканирование на аукционе.|r")
  end
end

function VP.WithClick(fn, ...)
  pcall(VP.CheckPriceFreshness)
  if not VP.IsPassive() then return fn(...) end
  wakeDepth = wakeDepth + 1
  local res = pack(pcall(fn, ...))
  wakeDepth = wakeDepth - 1
  if not res[1] then error(res[2], 0) end
  return unpack(res, 2, res.n)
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

local eventFrame = CreateFrame("Frame", "VibeAIToolsEventFrame")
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
      VP.RecordError(event, err)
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

local updateFrame = CreateFrame("Frame", "VibeAIToolsUpdateFrame")
updateFrame:Hide()
local pending, elapsedAcc = false, 0
local THROTTLE = 0.4

function VP.RequestUpdate()
  if VP.InGroupInstance() or not VP.IsActive() then return end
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
    local t0 = VP.Debug and VP.Debug.NowMs and VP.Debug.NowMs() or nil
    local ok, err = pcall(VP.RefreshThrottled or VP.Refresh)
    if t0 and VP.Debug and VP.Debug.NoteSlow then
      VP.Debug.NoteSlow("Core.OnUpdate", VP.Debug.NowMs() - t0)
    end
    if not ok then
      VP.RecordError("обновление", err)
      VP.Print("|cffff4040Ошибка обновления:|r " .. tostring(err))
    end
  end
end)

for _, ev in ipairs({ "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
  "SKILL_LINES_CHANGED", "TRADE_SKILL_UPDATE", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
  "AUCTION_HOUSE_SHOW", "AUCTION_OWNED_LIST_UPDATE", "AUCTION_HOUSE_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE",
  "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
  "ITEM_LOCK_CHANGED" }) do
  VP.On(ev, function() VP.RequestUpdate() end)
end
for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN" }) do
  VP.On(ev, function() VP.RequestUpdate() end)
end

-- Slash commands ------------------------------------------------------------

-- Shared actions for slash commands and the options section of the window.
function VP.SetCap(n)
  local db = VP.InitDB()
  n = tonumber(n)
  if not n or n < 100 or n > 1000 then return false end
  db.capPercent = math.floor(n)
  if VP.Auction and VP.Auction.ForgetScan then VP.Auction.ForgetScan() end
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
  return true
end

function VP.ResetSpent()
  if VP.Spend then VP.Spend.Reset() end
  VP.Print("Счётчик расходов на прокачку сброшен.")
  VP.RequestUpdate()
end

-- Move the launcher back to its corner and show it. Does not touch mail or auction state.
function VP.ReturnButton()
  local db = VP.InitDB()
  db.button = nil
  db.hidden = false
  if VP.UI and VP.UI.PlaceButtonDefault then VP.UI.PlaceButtonDefault() end
  VP.ApplyState()
  VP.Print("Кнопка VibeAITools возвращена в угол.")
end

function VP.FullReset()
  if VP.UI and VP.UI.ResetPositions then VP.UI.ResetPositions() end
  VP.Print("Положение кнопки и окна сброшено.")
end

SLASH_VIBEPROF1 = "/vibeprof"
SlashCmdList["VIBEPROF"] = function(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, arg = msg:match("^(%S*)%s*(.-)$")
  cmd = string.lower(cmd or "")
  local db = VP.InitDB()
  if cmd ~= "help" and cmd ~= "" and not VP.IsActive() then
    VP.Print(VP.State() == "instance" and "VibeAITools выключен в подземелье и рейде." or "VibeAITools: дождись окончания боя.")
    return
  end
  if cmd == "reset" then
    VP.FullReset()
  elseif cmd == "cap" then
    if not VP.SetCap(arg) then
      VP.Print("Сейчас потолок цены: " .. tostring(db.capPercent) .. "%. Изменить: ПКМ по кнопке -> Общие (от 100 до 1000%).")
    end
  elseif cmd == "debug" then
    if VP.UI and VP.UI.ShowDetail then VP.UI.ShowDetail("debug") end
  elseif cmd == "resetspent" then
    VP.ResetSpent()
  elseif cmd == "help" then
    if VP.IsActive() and VP.UI and VP.UI.ShowDetail then
      VP.UI.ShowDetail("help")
    else
      VP.Print("Все настройки VibeAITools: ПКМ по кнопке.")
    end
  elseif cmd == "button" then
    db.hidden = not db.hidden
    VP.ApplyState()
  else
    if VP.UI and VP.UI.ToggleWindow then VP.UI.ToggleWindow() end
  end
end

VP.ApplyEventRegistration()
