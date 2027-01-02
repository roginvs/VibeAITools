-- Общая ротация заработка: A x партия, B x партия, ... до лимита запаса.
-- Адаптеры дают прибыльные рецепты {item,name,materials,made?,group?,...}.
local VP = _G.VibeProf
local R = {}
VP.EarnRotation = R
R.tracked,R.products = {},{}
R.plans={}
local function n(t,id) return tonumber(t and t[id]) or 0 end
VP.RegisterSettings("EarnRotation",{earnRotationMail={}})

-- Purchase transit only tracks won auctions. Returned goods and gifts are also
-- owned stock; cache them on inbox events, never by polling OnUpdate.
function R.ScanMail()
  if not VP.Mail.inboxLoaded then return end
  local shown,total=VP.Safe(GetInboxNumItems)
  local counts={}
  for i=1,tonumber(shown) or 0 do
    local _,_,_,_,_,cod=VP.Safe(GetInboxHeaderInfo,i)
    if (tonumber(cod) or 0)==0 then
      for a=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
        local link=VP.Safe(GetInboxItemLink,i,a)
        local id=type(link)=="string" and tonumber(link:match("item:(%d+)"))
        local _,_,count=VP.Safe(GetInboxItem,i,a)
        if id and count then counts[id]=n(counts,id)+count end
      end
    end
  end
  local cache=VP.InitDB().earnRotationMail
  if (tonumber(shown) or 0)<(tonumber(total) or 0) and type(cache.counts)=="table" then
    for id,count in pairs(cache.counts) do
      if type(id)=="number" then counts[id]=math.max(n(counts,id),tonumber(count) or 0) end
    end
  end
  cache.counts,cache.at=counts,VP.Safe(time) or 0
end

function R.Inventory(inventory)
  inventory=inventory or VP.Planner.InventoryPlan()
  local cache=VP.InitDB().earnRotationMail
  if type(cache.counts)~="table" or (VP.Safe(time) or 0)-(tonumber(cache.at) or 0)>30*86400 then return inventory end
  local out={bags=inventory.bags,bank=inventory.bank,transit=inventory.transit,owned={},mail={}}
  for id,count in pairs(inventory.owned or {}) do out.owned[id]=count end
  for id,count in pairs(inventory.mail or {}) do out.mail[id]=count end
  for id,count in pairs(cache.counts) do
    if type(id)=="number" and (tonumber(count) or 0)>0 then
      out.mail[id]=math.max(n(out.mail,id),tonumber(count))
      out.owned[id]=math.max(n(out.owned,id),n(out.bags,id)+n(out.bank,id)+n(out.transit,id)+out.mail[id])
    end
  end
  return out
end

function R.Plan(prof, candidates, inventory)
  local E = VP.Earn
  inventory = R.Inventory(inventory)
  local result = {rows={},need={},complete=true,prof=prof}
  local seen, stock, bagStock = {}, {}, {}
  for _, row in ipairs(candidates) do
    local group = row.group or row.item
    if not seen[group] and #result.rows < E.TOP then
      seen[group] = true
      row.max = math.min(E.MaxStock(), (E.EffectiveMax(row.item)))
      row.finished = n(inventory.owned,row.item) + math.max(n(E.posted,row.item), E.LiquidityActive(row.item))
      row.prepared, row.crafts, row.ready = 0, 0, 0
      result.rows[#result.rows+1] = row
      R.tracked[row.item],R.products[row.item] = true,row.name
      for _, rg in ipairs(row.materials) do
        local id = rg[1]
        R.tracked[id]=true
        local reserved = VP.Account and VP.Account.OthersNeed and VP.Account.OthersNeed(id) or 0
        stock[id] = math.max(0,n(inventory.owned,id)-reserved)
        bagStock[id] = math.max(0,n(inventory.bags,id)-reserved)
      end

    end
  end
  local cumulative = {}
  for round=1,math.ceil(E.MaxStock()/E.Batch()) do
    for _, row in ipairs(result.rows) do
      local target = math.min(round*E.Batch(),row.max)
      local crafts = math.min(math.ceil(math.max(0,target-row.finished)/(row.made or 1)),
        math.floor(math.max(0,row.max-row.finished)/(row.made or 1)))
      local delta = math.max(0,crafts-row.crafts)
      local need, blocked = {}, false
      for _, rg in ipairs(row.materials) do
        local missing = math.max(0,n(cumulative,rg[1])+rg[2]*delta-n(stock,rg[1]))
        if missing>0 then
          need[rg[1]]=missing
          if VP.Auction.IsOpen() and VP.Auction.IsUnavailable(rg[1]) then blocked=true end
        end
      end
      if next(need) and not blocked and VP.Auction.IsOpen() then
        local money=tonumber(VP.Safe(GetMoney)) or 0
        local affordable=false
        for id in pairs(need) do
          local price=E.BuyPrice(prof,id)
          local room=not price or price<=money
          if VP.Auction.itemID==id and VP.Auction.results and #VP.Auction.results>0 then
            room=false
            for _,lot in ipairs(VP.Auction.results) do if lot.buyout<=money then room=true end end
          end
          if room then affordable=true end
        end
        if not affordable then
          blocked=true
          result.unfunded=result.unfunded or {row=row,need=need}
        end
      end
      if next(need) and not blocked then
        result.need,result.buy,result.complete = need,row,false
        row.target = target
        break
      elseif blocked then
        result.complete=false
      else
        for _, rg in ipairs(row.materials) do cumulative[rg[1]]=n(cumulative,rg[1])+rg[2]*delta end
        row.crafts,row.prepared = crafts,crafts*(row.made or 1)
      end
    end
    if result.buy then break end
  end
  if not result.buy and result.unfunded then
    result.buy,result.need = result.unfunded.row,result.unfunded.need
  end
  -- Report all complete material sets, including partial batches and bank/mail
  -- stock for later variants. Allocate shared ingredients once, in round order.
  local available={}
  for id,count in pairs(stock) do available[id]=count end
  for _,row in ipairs(result.rows) do row.prepared=0 end
  for round=1,math.ceil(E.MaxStock()/E.Batch()) do
    for _,row in ipairs(result.rows) do
      local made=row.made or 1
      local crafts=math.min(math.ceil(math.max(0,math.min(round*E.Batch(),row.max)-row.finished)/made),
        math.floor(math.max(0,row.max-row.finished)/made))-row.prepared/made
      for _,rg in ipairs(row.materials) do crafts=math.min(crafts,math.floor(n(available,rg[1])/rg[2])) end
      if crafts>0 then
        for _,rg in ipairs(row.materials) do available[rg[1]]=n(available,rg[1])-rg[2]*crafts end
        row.prepared=row.prepared+crafts*made
      end
    end
  end
  -- Craft evenly too: the least-filled product goes first, not always A.
  local readyOrder={}
  for _,row in ipairs(result.rows) do readyOrder[#readyOrder+1]=row end
  table.sort(readyOrder,function(a,b)
    local ar,br=math.floor(a.finished/E.Batch()),math.floor(b.finished/E.Batch())
    if ar~=br then return ar<br end
    return (a.profit or 0)>(b.profit or 0)
  end)
  for _,row in ipairs(readyOrder) do
    local made=row.made or 1
    local goal=math.min(row.max,(math.floor(row.finished/E.Batch())+1)*E.Batch())
    local crafts=math.min(math.ceil(math.max(0,goal-row.finished)/made),
      math.floor(math.max(0,row.max-row.finished)/made))
    for _,rg in ipairs(row.materials) do crafts=math.min(crafts,math.floor(n(bagStock,rg[1])/rg[2])) end
    row.ready=crafts
    if crafts>0 and not result.ready then result.ready=row end
  end
  R.plans[prof.key or prof.name]=result
  return result
end

-- Whole auction lots must fit the remaining total stock cap, not just the next round.
function R.Room(id)
  if not VP.Earn.On() then return nil end
  local inventory=R.Inventory()
  local required,found=0,false
  for _,rotation in pairs(R.plans) do
    for _,row in ipairs(rotation.rows) do
      local finished=n(inventory.owned,row.item)+math.max(n(VP.Earn.posted,row.item),VP.Earn.LiquidityActive(row.item))
      local crafts=math.floor(math.max(0,row.max-finished)/(row.made or 1))
      for _,rg in ipairs(row.materials) do
        if rg[1]==id then required=required+rg[2]*crafts;found=true end
      end
    end
  end
  if not found then return nil end
  local reserved=VP.Account and VP.Account.OthersNeed and VP.Account.OthersNeed(id) or 0
  return math.max(0,required-math.max(0,n(inventory.owned,id)-reserved))
end

function R.Missing(rotation)
  local out={}
  for id,count in pairs(rotation.need) do out[#out+1]={id=id,count=count} end
  table.sort(out,function(a,b)return a.id<b.id end)
  return out
end

function R.Lines(rotation)
  local out={}
  if not rotation or not rotation.rows or #rotation.rows==0 then return out end
  out[#out+1]="Интересное для заработка — ротация: "..rotation.prof.name.."; партия "..VP.Earn.Batch()..", лимит "..VP.Earn.MaxStock()
  for _,row in ipairs(rotation.rows) do
    local stock=row.source and row.source.stock or row.finished+row.prepared
    out[#out+1]="Рекомендовано изготовить: "..row.name.."; запас ~"..stock.."/"..row.max..", прибыль ~"..VP.Money(row.profit or 0)
  end
  if rotation.complete then out[#out+1]="Закупка завершена: лимит обеспечен. Забери материалы с почты и открой профессию — я изготовлю товары ротации."
  elseif rotation.buy then out[#out+1]="Сейчас закупаю партию для: "..rotation.buy.name end
  return out
end

function R.Notice(plan)
  local rotation=plan and plan.earnRotation
  if plan and plan.scrollEarn then rotation=VP.ScrollEarn.rotation
  elseif plan and plan.cookBest then rotation=VP.Cook.rotation end
  if rotation and rotation.complete and #rotation.rows>0 then
    return "Закупка до лимитов завершена. Новые материалы не покупаю; подготовленные — в крафт."
  end
end

function R.Full(plan)
  local rotation=plan and (plan.earnRotation or plan.earn and plan.earn.rotation)
  return rotation and rotation.complete and #rotation.rows>0
end
