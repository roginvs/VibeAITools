-- VibeProf - Mail
-- Auction purchases arrive by mail. Track them persistently until collected.
-- Taking attachments happens only from a hardware click.

local VP = _G.VibeProf
local M = {}
VP.Mail = M

M.open = false
M.PENDING_TIMEOUT = 10

local function now()
  if GetTime then return GetTime() end
  return time()
end

local function db()
  local d = VP.InitDB()
  if type(d.mail) ~= "table" then d.mail = {} end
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

function M.Counts()
  return db().mail
end

function M.Total()
  local n = 0
  for _, c in pairs(db().mail) do n = n + (tonumber(c) or 0) end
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

local function identicalLots(p)
  local same, itemLots, total = 0, 0, 0
  local n = VP.Safe(GetNumAuctionItems, "list") or 0
  for i = 1, n do
    local name, _, count, _, _, _, _, _, buyout = VP.Safe(GetAuctionItemInfo, "list", i)
    if name then
      total = total + 1
      local link = VP.Safe(GetAuctionItemLink, "list", i)
      local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
      if id == p.id or (id == nil and name == p.name) then
        itemLots = itemLots + 1
        if tonumber(count) == p.count and tonumber(buyout) == p.buyout then same = same + 1 end
      end
    end
  end
  return same, itemLots, total
end

function M.BeginPurchase(id, lot)
  local d = db()
  local p = {
    id = id, name = lot.name, count = lot.count, buyout = lot.buyout,
    money = VP.Safe(GetMoney), at = time and time() or 0, t = now(),
  }
  p.same, p.itemLots = identicalLots(p)
  d.mailPending[#d.mailPending + 1] = p
  M.StartTimer()
  return p
end

local function confirm(index)
  local d = db()
  local p = table.remove(d.mailPending, index)
  if not p then return end
  d.mail[p.id] = (d.mail[p.id] or 0) + p.count
  VP.RequestUpdate()
end

function M.DiscardPending()
  local d = db()
  d.mailPending = {}
  VP.RequestUpdate()
end

function M.Expire()
  local d = db()
  local i = 1
  while i <= #d.mailPending do
    local p = d.mailPending[i]
    local age = (time and time() or 0) - (p.at or 0)
    if age > M.PENDING_TIMEOUT or age < 0 then
      table.remove(d.mailPending, i)
      VP.Print("Не получено подтверждение покупки: " .. tostring(p.name) .. " x" .. tostring(p.count) .. ". Проверь почту перед повторной покупкой.")
    else
      i = i + 1
    end
  end
end

function M.HasPending()
  M.Expire()
  return #db().mailPending > 0
end

function M.OnSystemMessage(msg)
  if type(msg) ~= "string" then return end
  local d = db()
  if #d.mailPending == 0 then return end
  local patterns = {}
  local p1 = patternFrom(_G.ERR_AUCTION_WON)
  if p1 then patterns[#patterns + 1] = p1 end
  patterns[#patterns + 1] = "^Вы выиграли торги.-(.-)$"
  patterns[#patterns + 1] = "^You won an auction for (.-)$"
  for _, pat in ipairs(patterns) do
    local won = msg:match(pat)
    if won then
      local linkId = tonumber(msg:match("item:(%d+)"))
      for i, p in ipairs(d.mailPending) do
        if linkId == p.id or won == p.name or msg:find(p.name, 1, true) then
          confirm(i)
          return
        end
      end
      -- Some clients report only a generic message.
      return
    end
  end
  for _, key in ipairs({ "ERR_AUCTION_HIGHER_BID", "ERR_AUCTION_UNAVAILABLE", "ERR_ITEM_NOT_FOUND",
      "ERR_NOT_ENOUGH_MONEY", "ERR_AUCTION_CLOSED", "ERR_AUCTION_DATABASE_ERROR", "ERR_AUCTION_EXPIRED" }) do
    local s = _G[key]
    if type(s) == "string" and msg == s then
      local p = table.remove(d.mailPending, 1)
      if p then
        local A = VP.Auction
        if A then
          A.spent = math.max(0, (A.spent or 0) - p.buyout)
          A.bought[p.id] = math.max(0, (A.bought[p.id] or 0) - p.count)
          A.status = "Покупка не прошла: " .. tostring(p.name)
        end
      end
      VP.RequestUpdate()
      return
    end
  end
end

function M.OnMoney()
  local d = db()
  local money = VP.Safe(GetMoney)
  if type(money) ~= "number" then return end
  for i, p in ipairs(d.mailPending) do
    if type(p.money) == "number" and p.money - money == p.buyout then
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

function M.OnAuctionList()
  local d = db()
  for i, p in ipairs(d.mailPending) do
    local same, itemLots, total = identicalLots(p)
    -- Only trust the list if it still shows this item, or became empty.
    if (p.same or 0) > 0 and same < p.same and (itemLots > 0 or total == 0) then
      local A = VP.Auction
      local userSearch = A and A.waiting and A.itemID ~= p.id
      if not userSearch then
        confirm(i)
        return
      end
    end
  end
end

-- Refresh the UI when a purchase confirmation times out. Only runs while pending.
local timer
function M.StartTimer()
  if not CreateFrame then return end
  if not timer then
    timer = CreateFrame("Frame", "VibeProfMailTimer")
    timer:SetScript("OnUpdate", function(self)
      local d = db()
      if #d.mailPending == 0 then self:Hide(); return end
      if not VP.IsActive() then return end
      M.Expire()
      if #d.mailPending == 0 then
        self:Hide()
        VP.RequestUpdate()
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

-- Reconciliation between inbox and bags, which may update in either order.
-- removed[id]: items already seen in bags, but the inbox still shows them.
-- credited[id]: items already removed from the inbox, but bags have not shown them yet.
function M.ScanInbox(fromBags)
  if not VP.IsActive() or not M.IsOpen() then return false end
  local d = db()
  local inbox = M.ReadInbox()
  M.removed = M.removed or {}
  M.credited = M.credited or {}
  if M.lastInbox then
    local ids = {}
    for id in pairs(inbox) do ids[id] = true end
    for id in pairs(M.lastInbox) do ids[id] = true end
    for id in pairs(M.removed) do ids[id] = true end
    for id in pairs(M.credited) do ids[id] = true end
    for id in pairs(ids) do
      local delta = (inbox[id] or 0) - (M.lastInbox[id] or 0)
      if delta < 0 then
        local gone = -delta
        local already = math.min(gone, M.removed[id] or 0)
        M.removed[id] = (M.removed[id] or 0) - already
        M.credited[id] = (M.credited[id] or 0) + (gone - already)
      elseif delta > 0 then
        M.removed[id] = 0
      end
    end
  else
    M.removed = {}
    M.credited = {}
  end
  M.lastInbox = inbox
  local result = {}
  for id, c in pairs(inbox) do
    local v = c - (M.removed[id] or 0)
    if v > 0 then result[id] = v end
  end
  d.mail = result
  if not fromBags then M.bagsAtScan = bagCounts() end
  return true
end

function M.OnBagUpdate()
  if not VP.IsActive() or not M.IsOpen() then return end
  if not M.open then M.open = true end
  local d = db()
  if not M.lastInbox then M.ScanInbox(); return end
  local before = M.bagsAtScan or {}
  local current = bagCounts()
  M.bagsAtScan = current
  M.ScanInbox(true)
  local changed = false
  for id, c in pairs(current) do
    local delta = c - (before[id] or 0)
    if delta > 0 then
      local credit = math.min(delta, M.credited[id] or 0)
      M.credited[id] = (M.credited[id] or 0) - credit
      delta = delta - credit
      if delta > 0 and (d.mail[id] or 0) > 0 then
        local take = math.min(delta, d.mail[id])
        M.removed[id] = (M.removed[id] or 0) + take
        d.mail[id] = d.mail[id] - take
        if d.mail[id] <= 0 then d.mail[id] = nil end
        changed = true
      end
    end
  end
  if changed then VP.RequestUpdate() end
end

function M.OnInboxUpdate()
  if not VP.IsActive() or not M.IsOpen() then return end
  -- Account for bags that changed before reconciling, without rescanning wrongly.
  M.ScanInbox(true)
  VP.RequestUpdate()
end

-- Take one attachment of a plan item. Call only from a click handler.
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
VP.On("AUCTION_ITEM_LIST_UPDATE", function()
  if VP.IsActive() then M.OnAuctionList() end
end)
VP.On("MAIL_SHOW", function()
  M.open = true
  M.lastInbox = nil
  M.removed = {}
  if VP.IsActive() then M.ScanInbox(); VP.RequestUpdate() end
end)
VP.On("MAIL_INBOX_UPDATE", function()
  M.OnInboxUpdate()
end)
VP.On("MAIL_CLOSED", function()
  if VP.IsActive() and M.open then M.ScanInbox() end
  M.open = false
  M.lastInbox = nil
  M.removed = {}
  M.bagsAtScan = nil
  VP.RequestUpdate()
end)
VP.On("BAG_UPDATE", function(_, bag)
  if not bag or (bag >= 0 and bag <= (NUM_BAG_SLOTS or 4)) then M.OnBagUpdate() end
end)

VP.On("PLAYER_ENTERING_WORLD", function()
  if not (MailFrame and MailFrame:IsShown()) then
    M.open = false
    M.lastInbox = nil
    M.removed = {}
    M.credited = {}
    M.bagsAtScan = nil
  end
end)
