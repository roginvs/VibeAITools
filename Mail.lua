-- VibeProf - Mail
-- Auction purchases arrive by mail. Confirmed purchases are remembered as estimates
-- until the mailbox is opened. The inbox itself is the source of truth and replaces
-- estimates completely. Taking attachments happens only from a hardware click.

local VP = _G.VibeProf
local M = {}
VP.Mail = M

M.open = false
M.PENDING_TIMEOUT = 10          -- seconds before an unconfirmed bid stops blocking clicks
M.PENDING_KEEP = 2 * 3600       -- seconds to accept a late confirmation
M.ESTIMATE_TTL = 2 * 3600       -- unconfirmed estimate
M.CONFIRMED_TTL = 30 * 86400    -- confirmed purchase, mail expiry
M.TRANSIT_TIMEOUT = 5           -- seconds to wait for bags after an attachment leaves the inbox

local function wall()
  return time and time() or 0
end

local function clock()
  if GetTime then return GetTime() end
  return wall()
end

local function db()
  local d = VP.InitDB()
  if type(d.mail) ~= "table" then d.mail = {} end
  if type(d.mailMeta) ~= "table" then d.mailMeta = {} end
  if type(d.mailPending) ~= "table" then d.mailPending = {} end
  return d
end

function M.IsOpen()
  if MailFrame and MailFrame.IsShown and MailFrame:IsShown() then return true end
  return M.open and true or false
end

local planItems = {}
function M.IsPlanItem(prof, id)
  if not prof or not id then return false end
  local set = planItems[prof.key]
  if not set then
    set = {}
    for _, r in pairs(prof.recipes) do
      for _, rg in ipairs(r.reagents) do set[rg[1]] = true end
      if r.design then set[r.design] = true end
    end
    if prof.tool then set[prof.tool] = true end
    if prof.finish and prof.finish.questItem then set[prof.finish.questItem] = true end
    planItems[prof.key] = set
  end
  return set[id] == true
end

local function currentProf()
  local d = VP.InitDB()
  return VP.professions[d.prof] or VP.professions.jc
end

local function meta(d, id)
  local m = d.mailMeta[id]
  if type(m) ~= "table" then
    m = { at = wall(), confirmed = false, verified = false }
    d.mailMeta[id] = m
  end
  return m
end

-- Drop estimates that are too old to trust.
function M.ExpireEstimates()
  local d = db()
  local now = wall()
  local changed = false
  for id, count in pairs(d.mail) do
    local m = meta(d, id)
    local age = now - (tonumber(m.at) or now)
    local ttl = m.confirmed and M.CONFIRMED_TTL or M.ESTIMATE_TTL
    if (tonumber(count) or 0) <= 0 or age > ttl or age < -86400 then
      d.mail[id] = nil
      d.mailMeta[id] = nil
      changed = true
    end
  end
  for id in pairs(d.mailMeta) do
    if d.mail[id] == nil then d.mailMeta[id] = nil end
  end
  return changed
end

function M.Counts()
  M.ExpireEstimates()
  return db().mail
end

function M.IsEstimate(id)
  local d = db()
  local m = d.mailMeta[id]
  if not d.mail[id] then return false end
  return not (type(m) == "table" and m.verified)
end

function M.HasEstimate()
  local d = db()
  M.ExpireEstimates()
  for id in pairs(d.mail) do
    if M.IsEstimate(id) then return true end
  end
  return false
end

function M.Total()
  local n = 0
  for _, c in pairs(M.Counts()) do n = n + (tonumber(c) or 0) end
  return n
end

-- Confirmation of purchases -------------------------------------------------

local function patternFrom(fmt)
  if type(fmt) ~= "string" then return nil end
  local parts = {}
  local i = 1
  while i <= #fmt do
    local two = fmt:sub(i, i + 1)
    if two == "%s" then
      parts[#parts + 1] = "(.-)"
      i = i + 2
    elseif two == "%d" then
      parts[#parts + 1] = "(%d+)"
      i = i + 2
    else
      local c = fmt:sub(i, i)
      if c:find("[%^%$%(%)%%%.%[%]%*%+%-%?]") then c = "%" .. c end
      parts[#parts + 1] = c
      i = i + 1
    end
  end
  return "^" .. table.concat(parts) .. "$"
end

function M.BeginPurchase(id, lot)
  local d = db()
  local p = {
    id = id, name = lot.name, count = lot.count, buyout = lot.buyout,
    money = VP.Safe(GetMoney), at = wall(), t = clock(),
  }
  d.mailPending[#d.mailPending + 1] = p
  M.StartTimer()
  return p
end

local function confirm(index)
  local d = db()
  local p = table.remove(d.mailPending, index)
  if not p then return end
  d.mail[p.id] = (d.mail[p.id] or 0) + p.count
  local m = meta(d, p.id)
  m.at = wall()
  m.confirmed = true
  -- A purchase after the last inbox scan is not verified by that scan.
  m.verified = false
  M.buyOverride = nil
  VP.RequestUpdate()
end

local function failPending(index, reason)
  local d = db()
  local p = table.remove(d.mailPending, index or 1)
  if not p then return end
  local A = VP.Auction
  if A then
    A.spent = math.max(0, (A.spent or 0) - (p.buyout or 0))
    A.bought[p.id] = math.max(0, (A.bought[p.id] or 0) - (p.count or 0))
    A.status = "Покупка не прошла: " .. tostring(p.name) .. (reason and (" (" .. reason .. ")") or "")
  end
  VP.RequestUpdate()
end

function M.DiscardPending()
  db().mailPending = {}
  VP.RequestUpdate()
end

function M.Expire()
  local d = db()
  local i = 1
  while i <= #d.mailPending do
    local p = d.mailPending[i]
    local age = wall() - (tonumber(p.at) or 0)
    if age > M.PENDING_KEEP or age < -86400 then
      table.remove(d.mailPending, i)
    else
      i = i + 1
    end
  end
end

-- Pending blocks another purchase only for a few seconds.
function M.HasPending()
  M.Expire()
  local t = clock()
  for _, p in ipairs(db().mailPending) do
    local age = t - (tonumber(p.t) or t)
    if age >= 0 and age <= M.PENDING_TIMEOUT then return true end
  end
  return false
end

local FAIL_KEYS = {
  "ERR_AUCTION_HIGHER_BID", "ERR_AUCTION_UNAVAILABLE", "ERR_ITEM_NOT_FOUND",
  "ERR_NOT_ENOUGH_MONEY", "ERR_AUCTION_CLOSED", "ERR_AUCTION_DATABASE_ERROR", "ERR_AUCTION_EXPIRED",
}
local FAIL_TEXT = {
  "Ваша ставка слишком мала.",
  "Этот предмет уже продан.",
  "Предмет не найден.",
  "Недостаточно денег.",
  "Аукцион закрыт.",
}

function M.OnSystemMessage(msg)
  if type(msg) ~= "string" then return end
  local d = db()
  M.Expire()
  if #d.mailPending == 0 then return end

  local patterns = {}
  for _, key in ipairs({ "ERR_AUCTION_WON_S", "ERR_AUCTION_WON" }) do
    local p = patternFrom(_G[key])
    if p then patterns[#patterns + 1] = p end
  end
  patterns[#patterns + 1] = "^Вы выиграли торги по предмету (.-)%.?$"
  patterns[#patterns + 1] = "^You won an auction for (.-)$"
  for _, pat in ipairs(patterns) do
    local won = msg:match(pat)
    if won then
      local linkId = tonumber(msg:match("item:(%d+)"))
      for i, p in ipairs(d.mailPending) do
        if linkId == p.id or won == p.name or (p.name and msg:find(p.name, 1, true)) then
          confirm(i)
          return
        end
      end
      return
    end
  end

  for _, key in ipairs(FAIL_KEYS) do
    local s = _G[key]
    if type(s) == "string" and s ~= "" and msg == s then
      failPending(1)
      return
    end
  end
  for _, s in ipairs(FAIL_TEXT) do
    if msg == s then
      failPending(1)
      return
    end
  end
end

function M.OnMoney()
  local d = db()
  M.Expire()
  local money = VP.Safe(GetMoney)
  if type(money) ~= "number" then return end
  for i, p in ipairs(d.mailPending) do
    if type(p.money) == "number" and type(p.buyout) == "number" and p.money - money == p.buyout then
      confirm(i)
      for j = i, #d.mailPending do
        if d.mailPending[j].money == p.money then
          d.mailPending[j].money = money
        end
      end
      return
    end
  end
end

-- Refresh the UI when a pending bid stops blocking. Only runs while pending.
local timer
function M.StartTimer()
  if not CreateFrame then return end
  if not timer then
    timer = CreateFrame("Frame", "VibeProfMailTimer")
    timer:SetScript("OnUpdate", function(self)
      local d = db()
      if #d.mailPending == 0 then self:Hide(); return end
      if not VP.IsActive() then return end
      local before = M.HasPending()
      if not before then
        VP.RequestUpdate()
        -- Keep the timer until late confirmations can no longer arrive.
        local any = #db().mailPending > 0
        if not any then self:Hide() end
      end
    end)
  end
  timer:Show()
end

-- Inbox ----------------------------------------------------------------------

local function bagCounts()
  if VP.Planner and VP.Planner.ScanBags then return (VP.Planner.ScanBags(false)) end
  return {}
end

function M.ReadInbox()
  local prof = currentProf()
  local counts, entries = {}, {}
  local n = VP.Safe(GetInboxNumItems) or 0
  local maxAtt = ATTACHMENTS_MAX_RECEIVE or 16
  for i = 1, n do
    local _, _, _, _, _, cod = VP.Safe(GetInboxHeaderInfo, i)
    for a = 1, maxAtt do
      local name, _, count = VP.Safe(GetInboxItem, i, a)
      if name then
        local link = VP.Safe(GetInboxItemLink, i, a)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        if not id and prof then
          for itemId, ru in pairs(prof.items or {}) do
            if ru == name then id = itemId; break end
          end
        end
        if id and M.IsPlanItem(prof, id) and (tonumber(cod) or 0) == 0 then
          count = tonumber(count) or 1
          counts[id] = (counts[id] or 0) + count
          entries[#entries + 1] = { mail = i, attach = a, id = id, name = name, count = count }
        end
      end
    end
  end
  return counts, entries
end

-- The inbox replaces stored estimates. Items that left the inbox are counted as
-- mail only for a few seconds, until they appear in bags.
function M.ScanInbox()
  if not VP.IsActive() or not M.IsOpen() then return false end
  local d = db()
  local inbox = M.ReadInbox()
  M.transit = M.transit or {}
  local now = clock()

  if M.lastInbox then
    local ids = {}
    for id in pairs(inbox) do ids[id] = true end
    for id in pairs(M.lastInbox) do ids[id] = true end
    for id in pairs(ids) do
      local delta = (inbox[id] or 0) - (M.lastInbox[id] or 0)
      if delta < 0 then
        local tr = M.transit[id]
        if not tr then tr = { count = 0, t = now }; M.transit[id] = tr end
        tr.count = tr.count + (-delta)
        tr.t = now
      end
    end
  else
    M.transit = {}
  end
  M.lastInbox = inbox

  local bags = bagCounts()
  M.bagsAtScan = M.bagsAtScan or bags

  local result, newMeta = {}, {}
  for id, c in pairs(inbox) do
    if c > 0 then
      result[id] = c
      newMeta[id] = { at = wall(), confirmed = true, verified = true }
    end
  end
  d.mail = result
  d.mailMeta = newMeta
  d.mailScannedAt = wall()
  M.buyOverride = nil
  return true
end

function M.TransitCounts()
  local out = {}
  if not M.IsOpen() or not M.transit then return out end
  local now = clock()
  for id, tr in pairs(M.transit) do
    if now - (tr.t or now) <= M.TRANSIT_TIMEOUT and tr.count > 0 then
      out[id] = tr.count
    else
      M.transit[id] = nil
    end
  end
  return out
end

function M.OnBagUpdate()
  if not VP.IsActive() or not M.IsOpen() then return end
  if not M.open then M.open = true end
  local before = M.bagsAtScan or {}
  local current = bagCounts()
  M.bagsAtScan = current
  if M.transit then
    for id, tr in pairs(M.transit) do
      local delta = (current[id] or 0) - (before[id] or 0)
      if delta > 0 then
        tr.count = tr.count - delta
        if tr.count <= 0 then M.transit[id] = nil end
      end
    end
  end
  M.ScanInbox()
  VP.RequestUpdate()
end

function M.OnInboxUpdate()
  if not VP.IsActive() or not M.IsOpen() then return end
  M.ScanInbox()
  VP.RequestUpdate()
end

function M.NextAttachment()
  if not M.IsOpen() then return nil end
  local _, entries = M.ReadInbox()
  return entries[1]
end

function M.TakeOne()
  if not VP.IsActive() then return nil end
  if not M.IsOpen() then return "Почтовый ящик не открыт." end
  local e = M.NextAttachment()
  if not e then
    M.ScanInbox()
    return "На почте нет материалов для прокачки."
  end
  TakeInboxItem(e.mail, e.attach)
  return nil
end

VP.On("CHAT_MSG_SYSTEM", function(_, msg)
  if not VP.InGroupInstance() then M.OnSystemMessage(msg) end
end)
VP.On("PLAYER_MONEY", function()
  if not VP.InGroupInstance() then M.OnMoney() end
end)
VP.On("MAIL_SHOW", function()
  M.open = true
  M.lastInbox = nil
  M.transit = {}
  M.bagsAtScan = bagCounts()
  if VP.IsActive() then M.ScanInbox(); VP.RequestUpdate() end
end)
VP.On("MAIL_INBOX_UPDATE", function()
  M.OnInboxUpdate()
end)
VP.On("MAIL_CLOSED", function()
  if VP.IsActive() and M.open then M.ScanInbox() end
  M.open = false
  M.lastInbox = nil
  M.transit = {}
  M.bagsAtScan = nil
  VP.RequestUpdate()
end)
VP.On("BAG_UPDATE", function(_, bag)
  if not bag or (bag >= 0 and bag <= (NUM_BAG_SLOTS or 4)) then M.OnBagUpdate() end
end)

VP.On("UI_ERROR_MESSAGE", function(_, msg)
  if type(msg) ~= "string" then return end
  local full = _G.ERR_INV_FULL
  if (type(full) == "string" and msg == full) or msg == "Инвентарь полон." or msg == "Inventory is full." then
    M.bagsFull = true
    VP.RequestUpdate()
  end
end)
VP.On("PLAYER_ENTERING_WORLD", function()
  if not (MailFrame and MailFrame:IsShown()) then
    M.open = false
    M.lastInbox = nil
    M.transit = {}
    M.bagsAtScan = nil
  end
  M.ExpireEstimates()
end)
