-- Общий выбор поиска/покупки: партии, штатные подтверждения, банк и доставка.
local VP = _G.VibeProf
local S = {}
VP.Shopping = S
local function n(t, id) return tonumber(t and t[id]) or 0 end

-- Only the earliest incomplete step may spend money. Shared reagents are bought
-- again for later steps after every ingredient of the earlier step is covered.
-- field="buy" accepts already-net planner rows; gross rows also need stock.
function S.StepNeeds(steps, field, remaining, stock)
  if not steps then return remaining or {} end
  local cumulative = {}
  for index, step in ipairs(steps) do
    local missing = {}
    for id, count in pairs(step[field] or {}) do
      cumulative[id] = n(cumulative, id) + count
      local need = math.min(n(remaining, id), math.max(0, cumulative[id] - n(stock, id)))
      if need > 0 then missing[id] = need end
    end
    if next(missing) then return missing, index end
  end
  return {}
end

local function decide(plan, id, count, why)
  local name = VP.Planner.ItemName(plan.prof, id)
  plan.buyNow[id] = count
  if VP.Mail and VP.Mail.IsOpen and VP.Mail.IsOpen() then
    return { click = "mail", label = "я заберу почту", todo = "Я заберу почту." }
  end
  if VP.Auction.IsOpen() then
    if VP.Mail and VP.Mail.HasPending and VP.Mail.HasPending() then
      return { click = "wait", label = "Покупка подтверждается", todo = "Покупка подтверждается." }
    end
    local kind = VP.Auction.NextClickKind(id)
    if kind == "unavailable" then
      local u = VP.Auction.UnavailableInfo(id)
      local text = (u and u.status) or ("На аукционе нет предмета: " .. name)
      return { click = "unavailable", buy = { id = id, count = count }, unavailable = u, label = text, todo = text }
    end
    local text
    if kind == "buy" and VP.Auction.results and VP.Auction.results[1] then
      local lot = VP.Auction.results[1]
      text = "я куплю " .. name .. " x" .. lot.count .. " за " .. VP.Money(lot.buyout)
    else
      text = "я найду на аукционе " .. name .. " x" .. count
    end
    return { click = kind == "buy" and "buy" or "search", buy = { id = id, count = count }, label = text, todo = text }
  end
  if n(plan.mail, id) > 0 then
    local text = "Открой почтовый ящик — я заберу " .. name .. " x" .. n(plan.mail, id)
    return { click = "window", label = text, todo = text }
  end
  if n(plan.transit, id) > 0 then
    local text = "Дождись доставки и открой почтовый ящик. Я заберу " .. name .. " x" .. n(plan.transit, id) .. " (почта)"
    return { click = "window", label = text, todo = text }
  end
  if n(plan.bank, id) > 0 then
    local text = "Забери " .. name .. " x" .. n(plan.bank, id) .. " из банка"
    return { click = "window", label = text, todo = text }
  end
  local text = "Иди к аукционеру и открой аукцион. Я найду и куплю " .. name .. " x" .. count .. (why and (" " .. why) or "")
  return { click = "window", label = text, todo = text }
end

function S.AhBuy(plan, id, count, why)
  local d = decide(plan, id, count, why)
  d.mode, d[plan.prof.key] = plan.prof.key, true
  return d
end
