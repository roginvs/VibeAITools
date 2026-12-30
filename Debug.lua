-- VibeProf - Debug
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
