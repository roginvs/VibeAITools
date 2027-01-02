-- Кузнечное дело: данные Data_Blacksmith.lua, общий маршрут RouteMode.lua.
local VP = _G.VibeProf
VP.Modes.Register({ id = "bs", title = "Кузнечное", prof = "bs",
  tip = "Прокачка кузнечного дела по маршруту 1–450." })
VP.RegisterSettings("Blacksmith", { bsVendorOn = true, bsDesignAHOn = true, bsSocketsOn = true })
local BS = VP.RouteMode.New("bs")
VP.Blacksmith = BS

function BS.SocketHint(plan)
  if VP.InitDB().bsSocketsOn == false or (plan.skill or 0) < 400 then return "" end
  return "Гнёзда кузнеца: выучи у Аларда Шмида «Гнездо в наручах» и «Гнездо в перчатках». "
    .. "По очереди надень сеты Outfitter «Протовар» и «Фури» и примени гнёзда к наручам и перчаткам каждого сета. "
    .. "На одну пару: Слиток саронита x8, Извечная земля x1, Извечная тьма x1. "
    .. "Если предмет общий для сетов, гнездо добавляется один раз. Вставь камни через окно гнёзд."
end
VP.Modes.Attach("bs", {
  build = BS.Build, remainingNeed = BS.RemainingNeed, chooseOption = BS.ChooseOption, decide = BS.Decide, flag = "bs", canAct = BS.CanAct,
  cacheTooltip = BS.CacheTooltip, tooltipLines = BS.TooltipLines, surplus = true, space = true, organize = true,
  options = {
    { key = "bsVendorOn", label = "Покупать реагенты у торговца", tip = "Плавни, уголь, краску и молот покупать у указанного торговца." },
    { key = "bsDesignAHOn", label = "Чертежи: искать на аукционе", tip = "Сначала аукцион, затем торговец; при распродаже использовать запасной рецепт." },
    { key = "bsSocketsOn", label = "Предлагать гнёзда кузнеца", tip = "После 400 подсказать гнёзда для наручей/перчаток обоих сетов Outfitter: Протовар и Фури." },
  },
  optionsHint = "После навыка 400: гнёзда кузнеца на наручи и перчатки для сетов Outfitter «Протовар» и «Фури»." ,
})
VP.Actions.RegisterFamily("bs", "bs", { mode = "bs", perform = BS.Perform })
