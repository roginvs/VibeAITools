-- VibeProf - account-wide data: enchanting mats each character still needs.
-- VibeAIToolsAccountDB.enchNeedsByChar = { ["Name-Realm"] = { char = name, needs = { [itemID] = count }, at = } }
-- Old 0.9.1 format VibeAIToolsAccountDB.enchNeeds = { char = , needs = } is migrated on first use.

local VP = _G.VibeProf
local AC = {}
VP.Account = AC

AC.OWL = "Булкодевка"

local function adb()
  if type(VibeAIToolsAccountDB) ~= "table" then VibeAIToolsAccountDB = {} end
  local a = VibeAIToolsAccountDB
  if type(a.enchNeedsByChar) ~= "table" then a.enchNeedsByChar = {} end
  local old = a.enchNeeds
  if type(old) == "table" and type(old.needs) == "table" then
    if type(old.char) ~= "string" then old.char = AC.OWL end
    if a.enchNeedsByChar[old.char] == nil then
      a.enchNeedsByChar[old.char] = { char = old.char, needs = old.needs, at = old.at }
    end
  end
  a.enchNeeds = nil
  return a
end

local function me()
  local name = VP.Safe(UnitName, "player") or ""
  local realm = VP.Safe(GetRealmName)
  if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
  return name
end
AC.Me = me

local function shortName(key)
  return (tostring(key):match("^([^%-]+)")) or tostring(key)
end

local function sameChar(a, b)
  a, b = tostring(a), tostring(b)
  if a == b then return true end
  if not a:find("-", 1, true) or not b:find("-", 1, true) then return shortName(a) == shortName(b) end
  return false
end


-- Record remaining enchanting needs of this character (any character that has enchanting).
function AC.RecordEnchNeeds(plan)
  if not plan or not plan.enchMode then return end
  local prof = plan.prof
  local needs = {}
  local skill = plan.skill or 0
  if plan.learned and skill < (prof.target or 450) then
    -- Sum reagents of all remaining route steps, rough count by step length.
    for _, step in ipairs(prof.steps) do
      if step.to > skill then
        local r = prof.recipes[step.spell]
        local span = math.max(0, step.to - math.max(skill, step.from))
        local crafts = (step.kind == "craft") and 1 or math.max(1, math.ceil(span / 0.75))
        for _, rg in ipairs(r.reagents) do needs[rg[1]] = (needs[rg[1]] or 0) + rg[2] * crafts end
      end
    end
    for id, n in pairs(needs) do
      local have = (plan.bags[id] or 0) + (plan.bank[id] or 0) + (plan.mail[id] or 0)
      needs[id] = math.max(0, n - have)
      if needs[id] == 0 then needs[id] = nil end
    end
  end
  local a = adb()
  a.enchNeedsByChar[me()] = { char = me(), needs = needs, at = time and time() or 0 }
end

-- Refresh this character's record on any tab, if it has enchanting.
function AC.RecordOwn()
  if not VP.Enchant or not VP.Planner or not VP.Planner.GetSkill then return end
  local learned = VP.Planner.GetSkill(VP.professions.ench)
  local a = adb()
  if not learned then
    if a.enchNeedsByChar[me()] then a.enchNeedsByChar[me()] = nil end
    return
  end
  AC.RecordEnchNeeds(VP.Enchant.Build())
end

local function needsOf(key)
  local a = adb()
  local e = a.enchNeedsByChar[key]
  return type(e) == "table" and type(e.needs) == "table" and e.needs or nil
end

-- How many of item id this character's own enchanting route still needs.
function AC.OwnNeed(id)
  local n = needsOf(me())
  return n and (tonumber(n[id]) or 0) or 0
end

-- Other characters that still need item id: returns total count and the first such character key.
function AC.OthersNeed(id)
  local a = adb()
  local total, who = 0, nil
  for key, e in pairs(a.enchNeedsByChar) do
    if not sameChar(key, me()) and type(e) == "table" and type(e.needs) == "table" then
      local n = tonumber(e.needs[id]) or 0
      if n > 0 then
        total = total + n
        if not who or tostring(key) < tostring(who) then who = key end
      end
    end
  end
  return total, who
end

-- Kept for older callers: reserved by another character.
function AC.ReservedForOwl(id)
  return (AC.OthersNeed(id)) > 0
end

-- Count of item id that must stay in bags: own need plus other characters' needs.
function AC.ReservedCount(id)
  return AC.OwnNeed(id) + (AC.OthersNeed(id))
end

-- Stacks in bags that belong to another character's enchanting (own need kept first).
-- Returns list and the recipient key.
function AC.ReservedStacks()
  local out, recipient = {}, nil
  local ownLeft, otherLeft = {}, {}
  VP.Inventory.EachSlot(function(bag, slot, id, count, locked)
    if locked and locked ~= 0 then return end
    local _, who = AC.OthersNeed(id)
    who = recipient or who
    local target = who and needsOf(who)
    local other = target and (tonumber(target[id]) or 0) or 0
    if other <= 0 then return end
    count = tonumber(count) or 1
    if ownLeft[id] == nil then ownLeft[id] = AC.OwnNeed(id) end
    if otherLeft[id] == nil then otherLeft[id] = other end
    local keepOwn = math.min(count, ownLeft[id])
    ownLeft[id] = ownLeft[id] - keepOwn
    local avail = count - keepOwn
    -- Only whole stacks that do not exceed what the other character needs.
    if avail == count and count <= otherLeft[id] then
      otherLeft[id] = otherLeft[id] - count
      out[#out + 1] = { bag = bag, slot = slot, id = id, count = count }
      recipient = recipient or who
    end
  end)
  return out, recipient
end

function AC.MailOpen()
  return MailFrame and MailFrame.IsShown and MailFrame:IsShown() and true or false
end

local function sendClock() return GetTime and GetTime() or (time and time() or 0) end

local function sendFailed(reason)
  if not AC.pendingSend then return end
  AC.pendingSend, AC.confirmArmed = nil, nil
  AC.sendError = tostring(reason or "сервер отклонил отправку")
  local text = "Письмо не отправлено: " .. AC.sendError .. ". Проверь вложения во вкладке «Отправка письма»."
  if VP.Debug then VP.Debug.Add("почта: " .. text) end
  if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(text) end
  VP.RequestUpdate()
end

function AC.SendPending()
  if AC.pendingSend and sendClock() - AC.pendingSend.at > 15 then
    sendFailed("сервер не подтвердил отправку; проверь письмо перед повтором")
  end
  return AC.pendingSend ~= nil
end

-- Decision at an open mailbox: send reserved mats to the owl.
function AC.SendDecision()
  if not AC.MailOpen() then return nil end
  if AC.SendPending() then
    local text = "Жду подтверждения отправки письма: " .. shortName(AC.pendingSend.to)
    return { click = "wait", label = text, todo = text }
  end
  if AC.sendError then
    local text = "Письмо не отправлено: " .. AC.sendError .. ". Проверь вкладку «Отправка письма»."
    return { click = "window", label = text, todo = text }
  end
  local stacks, who = AC.ReservedStacks()
  if #stacks == 0 or not who or who == me() then return nil end
  local names = {}
  for i, s in ipairs(stacks) do
    if i > 3 then break end
    names[#names + 1] = VP.Planner.ItemName(VP.professions.ench, s.id) .. " x" .. s.count
  end
  local target = shortName(who)
  local label = (target == AC.OWL) and ("сове (" .. target .. ")") or target
  local text = "я отправлю " .. label .. ": " .. table.concat(names, ", ") .. " (ЛКМ)"
  return { click = "sendowl", stacks = stacks, to = who, label = text, todo = text }
end

function AC.SendToOwl(stacks, to)
  if not VP.IsActive() then return "Дождись окончания боя." end
  if not AC.MailOpen() then return "Открой почтовый ящик, вкладку «Отправка письма»." end
  if not SendMail then return "Отправка почты недоступна." end
  if AC.SendPending() then return "Дождись подтверждения отправки письма: " .. shortName(AC.pendingSend.to) end
  if not to then local _, t = AC.ReservedStacks(); to = t end
  if not to or sameChar(to, me()) then return "Некому отправлять: материалы нужны этому же персонажу." end
  local target = shortName(to)
  local label = (target == AC.OWL) and ("сове (" .. target .. ")") or target
  if AC.confirmArmed ~= to then
    AC.confirmArmed = to
    return "Подтверди отправку материалов " .. label .. ": нажми ЛКМ ещё раз."
  end
  AC.confirmArmed, AC.sendError = nil, nil
  if ClearSendMail then ClearSendMail() end
  local attached, sent = 0, {}
  for _, s in ipairs(stacks or {}) do
    if attached >= 12 then break end
    local link = VP.Safe(GetContainerItemLink, s.bag, s.slot)
    if VP.Inventory.ItemID(link) == s.id and PickupContainerItem and ClickSendMailItemButton then
      PickupContainerItem(s.bag, s.slot)
      ClickSendMailItemButton(attached + 1)
      attached = attached + 1
      sent[s.id] = (sent[s.id] or 0) + (tonumber(s.count) or 1)
    end
  end
  if attached == 0 then return "Не удалось вложить материалы: открой вкладку «Отправка письма» и нажми ЛКМ ещё раз." end
  AC.pendingSend = { to = to, items = sent, stacks = attached, at = sendClock() }
  local ok, err = pcall(SendMail, target, "Материалы для наложения чар", "")
  if not ok then sendFailed(err); return "Письмо не отправлено: " .. AC.sendError end
  if not AC.pendingSend then
    return AC.sendError and ("Письмо не отправлено: " .. AC.sendError) or "Письмо обработано сервером; проверь результат отправки."
  end
  if VP.Debug then VP.Debug.Add("почта: запрос отправки " .. target .. ", стопок " .. attached) end
  return "Отправляю " .. label .. ": стопок " .. attached .. ". Жду подтверждения сервера."
end

VP.On("MAIL_SEND_SUCCESS", function()
  local sent = AC.pendingSend
  if not sent then return end
  AC.pendingSend, AC.sendError = nil, nil
  local record = adb().enchNeedsByChar[sent.to]
  if record and record.needs then
    for id, count in pairs(sent.items) do record.needs[id] = math.max(0, (tonumber(record.needs[id]) or 0) - count) end
  end
  local text = "Отправлено " .. shortName(sent.to) .. ": стопок " .. sent.stacks .. "."
  if VP.Debug then VP.Debug.Add("почта: " .. text) end
  if VP.UI and VP.UI.ShowHint then VP.UI.ShowHint(text) end
  VP.RequestUpdate()
end)
VP.On("MAIL_FAILED", function() sendFailed("сервер отклонил отправку") end)
VP.On("UI_ERROR_MESSAGE", function(_, code, message)
  local text = type(message) == "string" and message or code
  if type(text) == "string" and (text:find("адресатов", 1, true) or text:find("письм", 1, true)) then sendFailed(text) end
end)
VP.On("MAIL_SHOW", function() if not AC.pendingSend then AC.sendError = nil end end)
