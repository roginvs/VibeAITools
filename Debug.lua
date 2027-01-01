-- VibeAITools - Debug
-- Persistent ring buffer of recent actions, for diagnosis after /reload.

local VP = _G.VibeProf
local D = {}
VP.Debug = D
D.LIMIT = 100

local function buf()
  local db = VP.InitDB()
  if type(db.debug) ~= "table" then db.debug = {} end
  return db.debug
end

function D.Add(msg)
  local b = buf()
  local stamp = date and date("%H:%M:%S") or tostring(time and time() or 0)
  b[#b + 1] = stamp .. " " .. tostring(msg)
  while #b > D.LIMIT do table.remove(b, 1) end
end

function D.PrintLast(n)
  local b = buf()
  n = math.min(n or 20, #b)
  if n == 0 then
    VP.Print("Отладка: записей пока нет.")
    return
  end
  VP.Print("Отладка, последние " .. n .. " записей:")
  for i = #b - n + 1, #b do
    VP.Print(b[i])
  end
end

-- Full report for the read-only panel inside the main window.
function D.Report()
  local db = VP.InitDB()
  local out = { "VibeAITools " .. tostring(VP.version or "") }
  local err = db.lastError or VP.lastError
  if type(err) == "string" and err ~= "" then
    local at = tonumber(db.lastErrorAt or VP.lastErrorAt)
    local when = ""
    if at and at > 0 and date then when = " (" .. date("%d.%m %H:%M:%S", at) .. ")" end
    out[#out + 1] = ""
    out[#out + 1] = "Последняя ошибка" .. when .. ": " .. err
    local stack = db.lastErrorStack
    if type(stack) == "string" and stack ~= "" then
      out[#out + 1] = "Стек вызовов:"
      out[#out + 1] = stack
    end
  else
    out[#out + 1] = ""
    out[#out + 1] = "Сохранённых ошибок нет."
  end
  local b = buf()
  out[#out + 1] = ""
  out[#out + 1] = "Последние события: " .. tostring(#b) .. " (сначала новые)"
  if #b == 0 then out[#out + 1] = "Записей пока нет." end
  for i = #b, 1, -1 do
    if type(b[i]) == "string" then out[#out + 1] = b[i] end
  end
  local text = VP.Clean(table.concat(out, "\n"))
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return text
end

-- 0.13.2: lightweight in-game profiler for slow handlers (> 30ms) and hover storms (> 10 OnEnter/s).
D.SLOW_MS = 30
D.ENTER_LIMIT = 10
D.PERF_THROTTLE = 5

local slowLast = {}
local enterTimes = {}
local enterStormLast = -1e9

function D.NowMs()
  if debugprofilestop then return debugprofilestop() end
  return (GetTime and GetTime() or 0) * 1000
end

function D.ResetPerf()
  slowLast = {}
  enterTimes = {}
  enterStormLast = -1e9
end

function D.NoteSlow(tag, ms)
  if type(ms) ~= "number" or ms <= D.SLOW_MS then return false end
  local now = GetTime and GetTime() or 0
  local key = tostring(tag or "handler")
  if slowLast[key] and (now - slowLast[key]) < D.PERF_THROTTLE then return false end
  slowLast[key] = now
  D.Add(string.format("perf slow %s: %.1fms", key, ms))
  return true
end

function D.NoteEnter()
  local now = GetTime and GetTime() or 0
  local keep = 1
  for i = 1, #enterTimes do
    if (now - enterTimes[i]) <= 1 then
      enterTimes[keep] = enterTimes[i]
      keep = keep + 1
    end
  end
  for i = keep, #enterTimes do enterTimes[i] = nil end
  enterTimes[#enterTimes + 1] = now
  if #enterTimes > D.ENTER_LIMIT and (now - enterStormLast) >= D.PERF_THROTTLE then
    enterStormLast = now
    D.Add(string.format("perf hover storm: OnEnter %d/s", #enterTimes))
    return true
  end
  return false
end
