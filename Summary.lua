-- VibeAITools - daily summary per character: spent, earned, net, skill gained per profession.
-- db.daily = { day = "YYYY-MM-DD", base = snapshot at day start, prev = finished previous day, shown = day }

local VP = _G.VibeProf
local SU = {}
VP.Summary = SU

local function db() return VP.InitDB() end
local function today() return date and date("%Y-%m-%d") or "" end

local function snapshot()
  local d = db()
  local s = { spent = {}, skill = {} }
  for _, key in ipairs(VP.profOrder) do
    local sp = VP.Store and VP.Store.Spent(key) or { purchases = 0, training = 0, sales = 0 }
    s.spent[key] = (tonumber(sp.purchases) or 0) + (tonumber(sp.training) or 0)
    s.sales = (s.sales or 0) + (tonumber(sp.sales) or 0)
    local prof = VP.professions[key]
    local learned, skill = VP.Planner.GetSkill(prof)
    s.skill[key] = learned and skill or 0
  end
  local es = d.earnStats
  s.earnEarned = type(es) == "table" and (tonumber(es.earned) or 0) or 0
  s.earnSpent = type(es) == "table" and (tonumber(es.spent) or 0) or 0
  return s
end

local function diff(base, now)
  local r = { spent = 0, earned = 0, skill = {} }
  for _, key in ipairs(VP.profOrder) do
    r.spent = r.spent + math.max(0, (now.spent[key] or 0) - (base.spent[key] or 0))
    r.skill[key] = math.max(0, (now.skill[key] or 0) - (base.skill[key] or 0))
  end
  r.earned = math.max(0, (now.sales or 0) - (base.sales or 0)) + math.max(0, (now.earnEarned or 0) - (base.earnEarned or 0))
  r.net = r.earned - r.spent
  return r
end

function SU.Update()
  local d = db()
  if type(d.daily) ~= "table" then d.daily = {} end
  local D = d.daily
  local day = today()
  local now = snapshot()
  if D.day ~= day then
    if D.day and D.base then
      D.prev = diff(D.base, D.last or now)
      D.prevDay = D.day
    end
    D.day = day
    D.base = now
  end
  D.last = now
  return D
end

local function money(n)
  n = math.floor(tonumber(n) or 0)
  return VP.MoneyFull and VP.MoneyFull(math.abs(n)) or tostring(math.abs(n))
end

function SU.Line(r, title)
  if not r then return title .. ": данных нет" end
  local skills = {}
  local labels = { jc = "ювелирка", ench = "наложение чар", bs = "кузнечное дело" }
  for _, key in ipairs(VP.profOrder) do
    local prof = VP.professions[key]
    skills[#skills + 1] = (labels[key] or prof.summaryName or prof.name) .. " +" .. tostring(r.skill and r.skill[key] or 0)
  end
  return title .. ": потрачено " .. money(r.spent) .. ", получено " .. money(r.earned)
    .. ", итог " .. ((r.net or 0) < 0 and "-" or "+") .. money(r.net)
    .. ", навык: " .. table.concat(skills, ", ")
end

function SU.Lines()
  local D = SU.Update()
  local lines = {}
  lines[#lines + 1] = SU.Line(diff(D.base, D.last), "Сегодня")
  if D.prev then lines[#lines + 1] = SU.Line(D.prev, "Прошлый день " .. tostring(D.prevDay or "")) end
  return lines
end

function SU.OnLogin()
  local d = db()
  local D = SU.Update()
  local day = today()
  if D.shown == day then return end
  D.shown = day
  local text
  if D.prev then text = SU.Line(D.prev, "VibeAITools, итоги за " .. tostring(D.prevDay or "прошлый день"))
  else text = "VibeAITools: сводка дня начнёт считаться с сегодняшнего дня." end
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffb347" .. text .. "|r") end
end

VP.On("PLAYER_LOGIN", function() SU.OnLogin() end)
