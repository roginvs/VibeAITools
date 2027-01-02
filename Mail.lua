-- VibeAITools - Mail
-- Auction purchases arrive by mail. Confirmed purchases are remembered as estimates
-- until the mailbox is opened. The inbox itself is the source of truth and replaces
-- estimates completely. Taking attachments happens only from a hardware click.

local VP = _G.VibeProf
local M = {}
VP.Mail = M

M.open = false
M.PENDING_TIMEOUT = 10          -- seconds before an unconfirmed bid stops blocking clicks
M.PENDING_KEEP = 10 * 60        -- seconds to accept a late confirmation
M.ESTIMATE_TTL = 10 * 60        -- unconfirmed estimate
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
  -- Also called while validating SavedVariables: never re-enter InitDB here.
  if VibeAIToolsDB and VibeAIToolsDB.workMode == "earn" and VP.EarnRotation and VP.EarnRotation.tracked[id] then return true end
  if id == 43299 and VP.professions and prof == VP.professions.jc then return true end
  local set = planItems[prof.key]
  if not set then
    set = {}
    for _, r in pairs(prof.recipes or {}) do
      for _, rg in ipairs(r.reagents or {}) do set[rg[1]] = true end
      if r.design then set[r.design] = true end
    end
    -- Extra enchanting scrolls are valid purchases even outside the leveling route.
    for _, r in pairs(prof.scrolls or {}) do
      for _, rg in ipairs(r.reagents or {}) do set[rg[1]] = true end
    end
    for _, tiers in pairs(prof.vellum or {}) do
      for _, id in pairs(tiers) do set[id] = true end
    end
    if prof.vendorReagents then
      for rid in pairs(prof.vendorReagents) do set[rid] = true end
    end
    if prof.tool then set[prof.tool] = true end
    if prof.finish and prof.finish.questItem then set[prof.finish.questItem] = true end
    planItems[prof.key] = set
  end
  return set[id] == true
end

local function currentProf()
  local d = VP.InitDB()
  return VP.Modes and VP.Modes.Profession() or VP.professions[d.prof] or VP.professions.jc
end

local function meta(d, id)
  local m = d.mailMeta[id]
  if type(m) ~= "table" then
    m = { at = wall(), confirmed = false, verified = false }
    d.mailMeta[id] = m
  end
  return m
end

M.TRANSIT_TTL = 10 * 60         -- AH won mail arrives almost immediately; auto-expire stale records
M.ARRIVAL_GRACE = 45            -- seconds before an open full mailbox drops absent transit records
M.GONE_GRACE = 8

local function records(d)
  if type(d.mailBuys) ~= "table" then d.mailBuys = {} end
  return d.mailBuys
end

function M.AddRecord(id, count, key, confirmed)
  local d = db()
  local list = records(d)
  if key then
    for _, r in ipairs(list) do
      if r.key == key then return end
    end
  end
  list[#list + 1] = { id = id, count = count, at = wall(), state = "transit", key = key, confirmed = (confirmed ~= false) }
end

-- Old saved counts become in-transit records once.
function M.MigrateRecords()
  local d = db()
  if d.mailBuysMigrated then return end
  d.mailBuysMigrated = true
  local list = records(d)
  for id, count in pairs(d.mail or {}) do
    local m = d.mailMeta and d.mailMeta[id]
    local at = type(m) == "table" and tonumber(m.at) or wall()
    list[#list + 1] = { id = id, count = count, at = at or wall(), state = "transit", confirmed = false }
  end
end

local function expireRecords()
  local d = db()
  local list = records(d)
  local now = wall()
  local i = 1
  while i <= #list do
    local r = list[i]
    local age = now - (tonumber(r.at) or now)
    if r.state ~= "inbox" and (age > M.TRANSIT_TTL or age < -86400) then
      table.remove(list, i)
    else
      i = i + 1
    end
  end
end

-- Drop estimates that are too old to trust.
function M.ExpireEstimates()
  M.MigrateRecords()
  expireRecords()
  return false
end

-- Inbox counts from the last scan, plus in-transit records.
function M.InboxCounts()
  M.MigrateRecords()
  return db().mail or {}
end

function M.TransitPending()
  M.MigrateRecords()
  expireRecords()
  local out, bought = {}, {}
  local now = wall()
  local maxAge = math.min(M.TRANSIT_TTL or 600, 3600)
  for _, r in ipairs(records(db())) do
    local age = now - (tonumber(r.at) or now)
    if r.confirmed ~= false and age <= maxAge and age >= -86400 then
      bought[r.id] = (bought[r.id] or 0) + r.count
      if r.state ~= "inbox" then
        out[r.id] = (out[r.id] or 0) + r.count
      end
    end
  end
  for id, n in pairs(out) do
    local cap = bought[id] or 0
    if n > cap then out[id] = cap end
    if out[id] <= 0 then out[id] = nil end
  end
  return out
end

function M.TransitRemaining(id)
  M.MigrateRecords()
  expireRecords()
  local now = wall()
  local best
  for _, r in ipairs(records(db())) do
    if r.id == id and r.state ~= "inbox" then
      local left = M.TRANSIT_TTL - (now - (tonumber(r.at) or now))
      if left < 0 then left = 0 end
      if not best or left > best then best = left end
    end
  end
  return best
end

function M.FormatRemaining(sec)
  sec = math.max(0, math.floor(tonumber(sec) or 0))
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if h > 0 then return string.format("%dч %dм", h, m) end
  if m > 0 then return string.format("%dм", m) end
  return string.format("%dс", s)
end

function M.Counts()
  local out = {}
  for id, n in pairs(M.InboxCounts()) do out[id] = n end
  for id, n in pairs(M.TransitPending()) do out[id] = (out[id] or 0) + n end
  return out
end

function M.IsEstimate(id)
  return false
end

function M.HasEstimate()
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
    step = VP.Spend and VP.Spend.StepKey(VP.plan),
    prof = VP.Spend and VP.Spend.ProfForItem and VP.Spend.ProfForItem(id) or nil,
    earn = (VP.Earn and VP.Earn.On and VP.Earn.On()) or nil,
  }
  p.key = tostring(id) .. ":" .. tostring(p.at) .. ":" .. tostring(clock()) .. ":" .. tostring(#d.mailPending) .. ":" .. tostring(lot.buyout)
  d.mailPending[#d.mailPending + 1] = p
  M.StartTimer()
  return p
end

local function confirm(index)
  local d = db()
  local p = table.remove(d.mailPending, index)
  if not p then return end
  M.AddRecord(p.id, p.count, p.key or (tostring(p.id) .. ":" .. tostring(p.at) .. ":" .. tostring(p.buyout) .. ":" .. tostring(p.count)))
  if VP.Debug then VP.Debug.Add("purchase confirmed in transit: " .. tostring(p.name) .. " x" .. tostring(p.count)) end
  M.buyOverride = nil
  if VP.Spend then VP.Spend.AuctionConfirmed(p.buyout, p.prof, p.earn, p.step) end
  VP.RequestUpdate()
end

local function failPending(index, reason)
  local d = db()
  local p = table.remove(d.mailPending, index or 1)
  if not p then return end
  if p.necklaceShop and VP.Necklace and VP.Necklace.ShopFailed then VP.Necklace.ShopFailed(p) end
  if VP.Debug then VP.Debug.Add("purchase failed: " .. tostring(p.name) .. " x" .. tostring(p.count)) end
  local A = VP.Auction
  if A then
    A.spent = math.max(0, (A.spent or 0) - (p.buyout or 0))
    A.bought[p.id] = math.max(0, (A.bought[p.id] or 0) - (p.count or 0))
    if p.bulk then
      local b = VP.InitDB().bulk
      if type(b) == "table" then b.spent = math.max(0, (b.spent or 0) - (p.buyout or 0)) end
    end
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

local function pendingAge(p)
  local nowWall = wall()
  local wallAge = nowWall - (tonumber(p.at) or nowWall)
  local t = tonumber(p.t)
  local clockAge
  if t then
    clockAge = clock() - t
  end
  -- GetTime resets on reload, and older records may have no t.
  -- Wall time keeps the wait bounded at 10 seconds from the bid.
  if clockAge and clockAge >= 0 and wallAge >= 0 then
    return math.max(clockAge, wallAge)
  end
  if wallAge >= 0 then return wallAge end
  if clockAge and clockAge >= 0 then return clockAge end
  return M.PENDING_TIMEOUT + 1
end

-- After the confirmation window, an unconfirmed bid is dropped rather than
-- assumed bought. Only CHAT_MSG_SYSTEM auction-won messages record transit.
function M.SettlePending()
  local d = db()
  M.Expire()
  local i = 1
  while i <= #d.mailPending do
    local p = d.mailPending[i]
    if pendingAge(p) > M.PENDING_TIMEOUT then
      if VP.Debug then VP.Debug.Add("purchase unconfirmed after timeout (dropped): " .. tostring(p.name) .. " x" .. tostring(p.count)) end
      failPending(i, "нет подтверждения")
    else
      i = i + 1
    end
  end
end

-- Remaining seconds before pending bids stop blocking clicks (0 if none).
function M.PendingRemaining()
  M.SettlePending()
  local maxLeft = 0
  for _, p in ipairs(db().mailPending) do
    local age = pendingAge(p)
    if age >= 0 and age <= M.PENDING_TIMEOUT then
      local left = M.PENDING_TIMEOUT - age
      if left > maxLeft then maxLeft = left end
    end
  end
  return maxLeft
end

-- The player explicitly says the expected items never arrived.
-- Forget only the recorded in-transit purchases of this item; do not buy anything.
function M.ForgetMissing(id)
  local d = db()
  local count = 0
  for _, list in ipairs({ records(d), d.mailPending }) do
    for i = #list, 1, -1 do
      local r = list[i]
      if r.id == id and r.state ~= "inbox" then
        count = count + (tonumber(r.count) or 0)
        table.remove(list, i)
      end
    end
  end
  M.buyOverride = nil
  if VP.Debug then VP.Debug.Add("missing mail forgotten: " .. tostring(id) .. " x" .. tostring(count)) end
  VP.RequestUpdate()
  return count
end

-- Clear all in-transit and pending purchase records (from the options menu).
function M.ClearTransit()
  local d = db()
  local count = 0
  for _, list in ipairs({ records(d), d.mailPending }) do
    for i = #list, 1, -1 do
      local r = list[i]
      if r.state ~= "inbox" then
        count = count + (tonumber(r.count) or 0)
        table.remove(list, i)
      end
    end
  end
  M.buyOverride = nil
  if VP.Debug then VP.Debug.Add("transit cleared by user: " .. tostring(count)) end
  VP.RequestUpdate()
  return count
end

-- Pending blocks another purchase only for a few seconds.
function M.HasPending()
  return M.PendingRemaining() > 0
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
  patterns[#patterns + 1] = "^Вы выиграли торги за (.-)%.?$"
  patterns[#patterns + 1] = "^You won an auction for (.-)%.?$"
  for _, pat in ipairs(patterns) do
    local won = msg:match(pat)
    if won then
      local linkId = tonumber((msg:match("item:(%d+)")))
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

-- Money changes alone do not prove an auction was won (bids or unrelated spends
-- can match the buyout amount). Transit is recorded only on CHAT_MSG_SYSTEM.
function M.OnMoney()
  M.Expire()
end

-- Refresh the UI when a pending bid stops blocking. Only runs while pending.
local timer
function M.StartTimer()
  if not CreateFrame then return end
  if not timer then
    timer = CreateFrame("Frame", "VibeAIToolsMailTimer")
    timer.elapsed = 0
    timer:SetScript("OnUpdate", function(self, elapsed)
      if VP.InGroupInstance() then self:Hide(); return end
      self.elapsed = (self.elapsed or 0) + (elapsed or 0)
      if self.elapsed < 0.25 then return end
      self.elapsed = 0
      if not VP.IsActive() then return end
      if not M.HasPending() then
        -- Pending block ended; late confirmations arrive via events.
        self:Hide()
        VP.RequestUpdate()
      end
    end)
  end
  timer.elapsed = 0
  timer:Show()
end

-- Inbox ----------------------------------------------------------------------

local function bagCounts()
  if VP.Planner and VP.Planner.ScanBags then return (VP.Planner.ScanBags(false)) end
  return {}
end

local function wonMail(i)
  local _, _, sender, subject = VP.Safe(GetInboxHeaderInfo, i)
  if type(subject) ~= "string" then return false end
  local prefixes = {}
  local fmt = _G.AUCTION_WON_MAIL_SUBJECT
  if type(fmt) == "string" then
    local prefix = fmt:match("^(.-)%%s")
    if prefix and prefix ~= "" then prefixes[#prefixes + 1] = prefix end
  end
  prefixes[#prefixes + 1] = "Аукцион выигран:"
  prefixes[#prefixes + 1] = "Аукцион: выиграно"
  prefixes[#prefixes + 1] = "Auction won:"
  for _, prefix in ipairs(prefixes) do
    if subject:sub(1, #prefix) == prefix then return true end
  end
  return false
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
        local id = type(link) == "string" and tonumber((link:match("item:(%d+)"))) or nil
        if not id and prof then
          for itemId, ru in pairs(prof.items or {}) do
            if ru == name then id = itemId; break end
          end
        end
        if id and M.IsPlanItem(prof, id) and (tonumber(cod) or 0) == 0 and wonMail(i) then
          count = tonumber(count) or 1
          counts[id] = (counts[id] or 0) + count
          entries[#entries + 1] = { mail = i, attach = a, id = id, name = name, count = count }
        end
      end
    end
  end
  return counts, entries
end

-- Match confirmed purchase records against auction-won mails in the inbox.
-- When the mailbox is fully read, stale transit records whose expected arrival
-- time has passed without appearing in the inbox are dropped and logged.
function M.ScanInbox(prevBagsOverride)
  if not VP.IsActive() or not M.IsOpen() then return false end
  M.MigrateRecords()
  local d = db()
  local list = records(d)
  expireRecords()
  local inbox = M.ReadInbox()
  local bags = bagCounts()
  local prevBags = prevBagsOverride or M.bagsAtScan or bags
  local nowWall = wall()
  local shownCount, totalCount = VP.Safe(GetInboxNumItems)
  shownCount = tonumber(shownCount) or 0
  totalCount = tonumber(totalCount) or shownCount
  local fullInbox = (M.inboxLoaded == true) and (shownCount >= totalCount)

  local byId = {}
  for _, r in ipairs(list) do
    byId[r.id] = byId[r.id] or {}
    table.insert(byId[r.id], r)
  end

  local ids = {}
  for id in pairs(byId) do ids[id] = true end
  for id in pairs(inbox) do ids[id] = true end
  for id in pairs(d.mail or {}) do ids[id] = true end

  for id in pairs(ids) do
    local recs = byId[id] or {}
    table.sort(recs, function(a, b) return (a.at or 0) < (b.at or 0) end)
    local available = inbox[id] or 0
    local prevInbox = 0
    for _, r in ipairs(recs) do
      if r.state == "inbox" then prevInbox = prevInbox + r.count end
    end

    if available < prevInbox then
      local missing = prevInbox - available
      for _, r in ipairs(recs) do
        if missing <= 0 then break end
        if r.state == "inbox" and not r.remove then
          r.remove = true
          missing = missing - r.count
        end
      end
    end

    -- Assign current inbox contents to records, previously matched first.
    local left = available
    for _, r in ipairs(recs) do
      if not r.remove and r.state == "inbox" and r.count <= left then
        left = left - r.count
        r.goneAt = nil
      end
    end
    for _, r in ipairs(recs) do
      if not r.remove and r.state ~= "inbox" and r.count <= left then
        left = left - r.count
        r.state = "inbox"
        r.goneAt = nil
      end
    end

    -- Reconcile transit records taken directly into bags (e.g. manual or Postal).
    local gained = (bags[id] or 0) - (prevBags[id] or 0)
    if gained > 0 then
      for _, r in ipairs(recs) do
        if gained <= 0 then break end
        if not r.remove and r.state ~= "inbox" and r.count <= gained then
          r.remove = true
          gained = gained - r.count
          if VP.Debug then
            VP.Debug.Add("transit reconciled (received into bags at mailbox): id=" .. tostring(r.id) .. " x" .. tostring(r.count))
          end
        end
      end
    end

    -- If the mailbox is fully loaded and an expected transit item is absent
    -- after the arrival grace window, drop the phantom/already-taken record.
    if fullInbox then
      for _, r in ipairs(recs) do
        if not r.remove and r.state ~= "inbox" then
          local age = nowWall - (tonumber(r.at) or nowWall)
          if age >= M.ARRIVAL_GRACE then
            r.remove = true
            if VP.Debug then
              VP.Debug.Add("transit reconciled (absent from full mailbox after " .. tostring(age) .. "s): id=" .. tostring(r.id) .. " x" .. tostring(r.count))
            end
          end
        end
      end
    end
  end

  local kept = {}
  for _, r in ipairs(list) do
    if not r.remove then kept[#kept + 1] = r end
  end
  d.mailBuys = kept
  M.bagsAtScan = bags

  local result = {}
  for id, c in pairs(inbox) do
    if c > 0 then result[id] = c end
  end
  d.mail = result
  local money = 0
  local shown = tonumber((VP.Safe(GetInboxNumItems))) or 0
  for i = 1, shown do
    local _, _, _, _, m, cod, _, itemCount, _, _, _, _, isGM = VP.Safe(GetInboxHeaderInfo, i)
    local hasItems = (tonumber(itemCount) or 0) > 0 or (isGM ~= nil and isGM ~= false and isGM ~= 0)
    if not hasItems and (tonumber(m) or 0) > 0 then
      for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
        if VP.Safe(GetInboxItem, i, a) then hasItems = true; break end
      end
    end
    if not hasItems and (tonumber(cod) or 0) == 0 and (tonumber(m) or 0) > 0 then
      money = money + tonumber(m)
    end
  end
  d.moneyMail = money
  d.mailScannedAt = wall()
  M.bagsAtScan = bags
  M.lastInbox = inbox
  M.buyOverride = nil
  if VP.EarnRotation then VP.EarnRotation.ScanMail() end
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
  M.ScanInbox(before)
  VP.RequestUpdate()
end

local startOpenAll
function M.MoneyMail()
  return tonumber(db().moneyMail) or 0
end

function M.OnInboxUpdate()
  if not M.IsOpen() then return end
  M.inboxLoaded = true
  if M.autoTake and VP.IsActive() then
    M.autoTake = nil
    local n, hidden = M.OpenAllCount()
    if (n > 0 or hidden > 0) and not M.OpenAllRunning() then
      startOpenAll(n, hidden)
      if VP.UI and VP.UI.ShowHint then
        local st = M.openAll
        VP.UI.ShowHint(st and ("Забираю почту: " .. tostring(st.done) .. "/" .. tostring(st.total)) or "Забираю почту...")
      end
    elseif VP.UI and VP.UI.ShowHint then
      VP.UI.ShowHint("В почтовом ящике нечего забирать. Закрой почтовый ящик и продолжи прокачку.")
    end
  end
  if not VP.IsActive() then return end
  M.ScanInbox()
  if VP.Refresh then VP.Refresh() else VP.RequestUpdate() end
end

function M.NextAttachment()
  if not M.IsOpen() then return nil end
  local _, entries = M.ReadInbox()
  return entries[1]
end

-- Open all -------------------------------------------------------------------
-- Like Postal's Open All: takes every attachment and all money from non-COD,
-- non-GM mail, one take at a time. TakeInboxItem and TakeInboxMoney are not
-- hardware-protected in 3.3.5. Mails are never deleted by the addon.

M.OPENALL_DELAY = 0.4
M.OPENALL_WAIT = 3

local function truthy(v) return v ~= nil and v ~= false and v ~= 0 end

local function header(i)
  local _, _, sender, subject, money, cod, _, itemCount, _, _, _, _, isGM = VP.Safe(GetInboxHeaderInfo, i)
  return {
    sender = sender, subject = subject,
    money = tonumber(money) or 0,
    cod = tonumber(cod) or 0,
    items = tonumber(itemCount) or 0,
    gm = truthy(isGM),
  }
end

local function attachments(i)
  local out = {}
  for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
    if VP.Safe(GetInboxItem, i, a) then out[#out + 1] = a end
  end
  return out
end

local function collectible(i)
  local h = header(i)
  if h.cod > 0 or h.gm then return nil end
  local att = attachments(i)
  if #att == 0 and h.money <= 0 then return nil end
  return h, att
end

function M.OpenAllCount()
  if not M.IsOpen() then return 0, 0 end
  local shown, total = VP.Safe(GetInboxNumItems)
  shown = tonumber(shown) or 0
  total = tonumber(total) or shown
  local n = 0
  for i = 1, shown do
    if collectible(i) then n = n + 1 end
  end
  return n, math.max(0, total - shown)
end

local openFrame

local function addCollected(items, order, name, n)
  name = tostring(name or "предмет")
  if not items[name] then
    items[name] = 0
    order[#order + 1] = name
  end
  items[name] = items[name] + (tonumber(n) or 1)
end

local function collectedText(items, order, money)
  local parts = {}
  for _, name in ipairs(order) do
    parts[#parts + 1] = name .. " x" .. tostring(items[name])
  end
  if money and money > 0 then parts[#parts + 1] = VP.Money(money) end
  return table.concat(parts, ", ")
end

local function auctionMail(h)
  local subject = tostring(h.subject or "")
  local sender = tostring(h.sender or "")
  if sender == "Аукционный дом" or sender == "Auction House" then return true end
  for _, key in ipairs({ "AUCTION_WON_MAIL_SUBJECT", "AUCTION_SOLD_MAIL_SUBJECT",
    "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT" }) do
    local fmt = _G[key]
    if type(fmt) == "string" then
      local prefix = fmt:match("^(.-)%%")
      if prefix and prefix ~= "" and subject:sub(1, #prefix) == prefix then return true end
    end
  end
  return subject:find("Аукцион", 1, true) == 1 or subject:find("Auction", 1, true) == 1
end

local function flushMailLog(st)
  local log = st.mailLog
  if not log then return end
  st.mailLog = nil
  st.logged = (st.logged or 0) + 1
  VP.Print("письмо " .. tostring(st.logged) .. "/" .. tostring(st.total) .. " - "
    .. (log.auction and "Аукцион: " or "")
    .. collectedText(log.items, log.order, log.money))
end

local function reportSkipped(st)
  if not M.IsOpen() then return end
  st.skipped = st.skipped or {}
  local shown = tonumber((VP.Safe(GetInboxNumItems))) or 0
  for i = 1, shown do
    local h = header(i)
    if (h.cod > 0 or h.gm) and not st.skipped[i]
        and (h.money > 0 or #attachments(i) > 0) then
      st.skipped[i] = true
      VP.Print("письмо - пропущено (" .. (h.cod > 0 and "COD" or "GM") .. ")"
        .. (h.subject and h.subject ~= "" and (": " .. tostring(h.subject)) or ""))
    end
  end
end

local function confirmMailLog(st, p)
  if not st.mailLog or st.mailLog.index ~= p.mail then
    flushMailLog(st)
    st.mailLog = { index = p.mail, auction = p.auction, items = {}, order = {}, money = 0 }
  end
  local log = st.mailLog
  if p.kind == "money" then
    local money = tonumber(p.money) or 0
    log.money = log.money + money
    if p.auction and VP.Earn and VP.Earn.Stats then
      local es = VP.Earn.Stats()
      es.earned = (es.earned or 0) + money
    end
    st.gotMoney = (st.gotMoney or 0) + money
    M.sessionGotMoney = (M.sessionGotMoney or 0) + money
  else
    addCollected(log.items, log.order, p.name, p.count)
    st.gotItems = st.gotItems or {}
    st.gotOrder = st.gotOrder or {}
    addCollected(st.gotItems, st.gotOrder, p.name, p.count)
    M.sessionGot = M.sessionGot or {}
    M.sessionGotOrder = M.sessionGotOrder or {}
    addCollected(M.sessionGot, M.sessionGotOrder, p.name, p.count)
  end
  if not collectible(p.mail) then flushMailLog(st) end
end

local function stopOpenAll(reason, message)
  local st = M.openAll
  if not st then return end
  if st.pending and M.IsOpen() then
    local p = st.pending
    local stillThere
    if p.kind == "money" then stillThere = header(p.mail).money > 0
    else stillThere = VP.Safe(GetInboxItem, p.mail, p.attach) ~= nil end
    if not stillThere then confirmMailLog(st, p) end
    st.pending = nil
  end
  flushMailLog(st)
  st.running = false
  M.openAll = nil
  if openFrame then openFrame:Hide() end
  M.openAllLast = { reason = reason, done = st.done, total = st.total }
  if st.gotOrder or (st.gotMoney or 0) > 0 or reason == "done" then
    local items = collectedText(st.gotItems or {}, st.gotOrder or {}, 0)
    local money = (st.gotMoney or 0) > 0 and VP.Money(st.gotMoney) or "0м"
    VP.Print("Итого получено с почты: " .. (items ~= "" and (items .. "; ") or "") .. "деньги " .. money)
  end
  if message then
    VP.Print(message)
    if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(message) end
  end
  VP.RequestUpdate()
end
M.StopOpenAll = stopOpenAll

function M.OpenAllRunning()
  return M.openAll ~= nil and M.openAll.running == true
end

function M.OpenAllProgress()
  local st = M.openAll
  if not st then return nil end
  return st.done, st.total
end

local function schedule(delay)
  if not openFrame then
    openFrame = CreateFrame("Frame", "VibeAIToolsMailOpenAll")
    openFrame:SetScript("OnUpdate", function(self, elapsed)
      if VP.InGroupInstance() then
        if M.openAll and M.openAll.running then stopOpenAll("inactive") end
        self:Hide()
        return
      end
      local st = M.openAll
      if not st or not st.running then self:Hide(); return end
      st.wait = (st.wait or 0) - (elapsed or 0)
      if st.wait > 0 then return end
      M.OpenAllStep()
    end)
  end
  local st = M.openAll
  if st then st.wait = delay or M.OPENALL_DELAY end
  openFrame:Show()
end

-- One step of the loop. Called by the timer.
function M.OpenAllStep()
  local st = M.openAll
  if not st or not st.running then return end
  if not M.IsOpen() then stopOpenAll("closed"); return end
  if not VP.IsActive() then stopOpenAll("inactive"); return end

  if st.pending then
    if M.bagsFull and st.pending.kind == "item" then
      st.pending = nil
      st.pendingAge = 0
    end
  end
  if st.pending then
    -- Wait until the inbox shows that the take happened.
    local h = header(st.pending.mail)
    local stillThere
    if st.pending.kind == "money" then
      stillThere = h.money > 0
    else
      stillThere = VP.Safe(GetInboxItem, st.pending.mail, st.pending.attach) ~= nil
    end
    if stillThere then
      st.pendingAge = (st.pendingAge or 0) + M.OPENALL_DELAY
      if st.pendingAge >= M.OPENALL_WAIT then
        if st.pending.kind == "item" then
          stopOpenAll("stuck", "Открой оставшиеся письма вручную у почтового ящика: забери вложения, автоматический сбор остановлен.")
        else
          st.pending = nil
          schedule(M.OPENALL_DELAY)
        end
        return
      end
      schedule(M.OPENALL_DELAY)
      return
    end
    local confirmed = st.pending
    st.pending = nil
    st.pendingAge = 0
    confirmMailLog(st, confirmed)
    local shownNow = tonumber((VP.Safe(GetInboxNumItems))) or 0
    local leftNow, hiddenNow = 0, 0
    do
      local _, totalNow = VP.Safe(GetInboxNumItems)
      hiddenNow = math.max(0, (tonumber(totalNow) or shownNow) - shownNow)
    end
    for i = 1, shownNow do if collectible(i) then leftNow = leftNow + 1 end end
    st.done = math.max(st.done, st.total - leftNow - hiddenNow)
    VP.RequestUpdate()
  end

  local shown, total = VP.Safe(GetInboxNumItems)
  shown = tonumber(shown) or 0
  total = tonumber(total) or shown

  -- Process from the end so removed mails do not shift earlier indices.
  reportSkipped(st)
  for i = shown, 1, -1 do
    local h, att = collectible(i)
    if h then
      if st.mailLog and st.mailLog.index ~= i then flushMailLog(st) end
      if #att > 0 then
        if M.bagsFull then
          -- Money can still be taken when bags are full.
          if h.money > 0 then
            TakeInboxMoney(i)
            st.pending = { mail = i, kind = "money", money = h.money, auction = auctionMail(h) }
            schedule(M.OPENALL_DELAY)
            return
          end
        else
          local a = att[#att]
          local name, _, itemCount = VP.Safe(GetInboxItem, i, a)
          TakeInboxItem(i, a)
          st.pending = { mail = i, kind = "item", attach = a, name = name,
            count = tonumber(itemCount) or 1, auction = auctionMail(h) }
          st.takenMails[i] = true
          schedule(M.OPENALL_DELAY)
          return
        end
      elseif h.money > 0 then
        TakeInboxMoney(i)
        st.pending = { mail = i, kind = "money", money = h.money, auction = auctionMail(h) }
        schedule(M.OPENALL_DELAY)
        return
      end
    end
  end

  -- Count finished mails for progress.
  local left = 0
  for i = 1, shown do if collectible(i) then left = left + 1 end end
  st.done = math.max(0, st.total - left - math.max(0, total - shown))

  if M.bagsFull and left > 0 then
    local onlyMoney = true
    for i = 1, shown do
      local h, att = collectible(i)
      if h and #att > 0 then onlyMoney = false end
    end
    if not onlyMoney then
      stopOpenAll("full", VP.Sell.FullBagsText(VP.plan, true) .. ". Затем вернись к почтовому ящику и забери остальное.")
      return
    end
  end

  if total > shown then
    -- More mail than the client shows: refresh and continue.
    st.refreshes = (st.refreshes or 0) + 1
    if st.refreshes > 20 then stopOpenAll("done", "Закрой почтовый ящик и открой ювелирное дело: сделай предметы из забранных материалов."); return end
    if CheckInbox then pcall(CheckInbox) end
    st.refreshing = true
    schedule(1.0)
    return
  end

  if left > 0 and M.bagsFull then
    stopOpenAll("full", VP.Sell.FullBagsText(VP.plan, true) .. ". Затем вернись к почтовому ящику и забери остальное.")
    return
  end
  stopOpenAll("done", "Почта забрана: " .. tostring(st.done) .. " из " .. tostring(st.total) .. ". Закрой почтовый ящик и нажми ЛКМ по VibeAITools для следующего шага.")
end

-- Hardware click at the mailbox. Repeated clicks only show progress.
-- Mailbox visit: the inbox arrives asynchronously after MAIL_SHOW.
M.inboxLoaded = false
M.autoTake = nil

function startOpenAll(n, hidden)
  M.bagsFull = nil
  M.openAll = {
    running = true, done = 0,
    total = n + hidden,
    takenMails = {},
  }
  M.openAllLast = nil
  M.OpenAllStep()
  VP.RequestUpdate()
end

-- First left click while the mailbox is open: take everything collectible,
-- regardless of the plan. If the inbox is not loaded yet, ask for it and
-- start automatically on MAIL_INBOX_UPDATE.
function M.TakeAllAtMailbox()
  if M.OpenAllRunning() then
    local st = M.openAll
    return "Забираю почту: " .. tostring(st.done) .. "/" .. tostring(st.total)
  end
  if not VP.IsActive() then return nil end
  if not M.IsOpen() then return nil end
  if M.autoTake then return "Забираю почту..." end
  local n, hidden = M.OpenAllCount()
  if n == 0 and hidden == 0 then
    if not M.inboxLoaded then
      M.autoTake = true
      M.autoTakeAt = GetTime and GetTime() or 0
      if CheckInbox then pcall(CheckInbox) end
      VP.RequestUpdate()
      return "Забираю почту..."
    end
    M.ScanInbox()
    return "В почтовом ящике нечего забирать. Закрой почтовый ящик и продолжи прокачку."
  end
  startOpenAll(n, hidden)
  local st = M.openAll
  if st then return "Забираю почту: " .. tostring(st.done) .. "/" .. tostring(st.total) end
  return M.openAllLast and nil or nil
end

function M.ToggleOpenAll()
  if M.OpenAllRunning() then
    local st = M.openAll
    local msg = "Забираю почту: " .. tostring(st.done) .. "/" .. tostring(st.total)
    if VP.UI then
      if VP.UI.ShowHint then VP.UI.ShowHint(msg) end
      if VP.UI.UpdateLauncher then VP.UI.UpdateLauncher(VP.decision, VP.plan) end
    end
    return nil
  end
  if not VP.IsActive() then return nil end
  if not M.IsOpen() then return "Открой ближайший почтовый ящик - я заберу письма." end
  return M.TakeAllAtMailbox()
end

function M.TakeOne()
  if not VP.IsActive() then return nil end
  if not M.IsOpen() then return "Открой ближайший почтовый ящик - я заберу письма." end
  local e = M.NextAttachment()
  if not e then
    M.ScanInbox()
    return "Закрой почтовый ящик и иди к аукционеру или открой ювелирное дело: продолжи прокачку."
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
  M.inboxLoaded = false
  M.autoTake = nil
  M.lastInbox = nil
  M.transit = {}
  M.bagsAtScan = bagCounts()
  if VP.IsActive() then
    M.ScanInbox()
    if VP.Refresh then VP.Refresh() else VP.RequestUpdate() end
  end
end)
VP.On("MAIL_INBOX_UPDATE", function()
  M.OnInboxUpdate()
end)
VP.On("MAIL_CLOSED", function()
  M.autoTake = nil
  M.inboxLoaded = false
  if M.OpenAllRunning() then stopOpenAll("closed") end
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

local function isAuctionFailMessage(msg)
  for _, key in ipairs(FAIL_KEYS) do
    local s = _G[key]
    if type(s) == "string" and s ~= "" and msg == s then return true end
  end
  for _, s in ipairs(FAIL_TEXT) do
    if msg == s then return true end
  end
  return false
end

VP.On("UI_ERROR_MESSAGE", function(_, msg)
  if type(msg) ~= "string" then return end
  if VP.Debug then VP.Debug.Add("ошибка игры: " .. msg) end
  VP.lastGameError = msg
  VP.lastGameErrorAt = GetTime and GetTime() or 0
  if not VP.InGroupInstance() and isAuctionFailMessage(msg) then
    local d = db()
    if #(d.mailPending or {}) > 0 then
      failPending(1, msg)
    end
  end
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
