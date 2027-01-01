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
