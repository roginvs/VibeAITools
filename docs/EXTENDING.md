# Добавить фичу без чтения всего аддона

Найди точку через `python3 tools/vpcontext.py --task '…'`. Читай только выбранные функции, обычно до 60 строк за раз. Не копируй ветку Refresh из Decision.lua.

## Обычная профессия: данные + маленький модуль

Данные повторяют Data_Blacksmith.lua: `key/name/skillNames/target/ranks/items/recipes/steps/crafted`, необязательные `tool/toolVendor/vendorReagents/craftPlace`. У рецепта `name/colours/reagents/source/item`, у чертежа `design/designVendor`. Стандартный шаг: `from/to/options`, вариант: `id/parts`, часть: `{spellID, targetSkill}`. Источники игровых значений обязательны. У недоступного чертежа должен быть достигающий конца шага запасной рецепт.

Минимальный модуль (key берётся из файла данных, пример имён — не новая игровая профессия):

```lua
local VP = _G.VibeProf
local key = "your_profession"
VP.Modes.Register({ id = key, title = "Название", prof = key })
VP.RegisterSettings("YourModule", {
  [key .. "VendorOn"] = true, [key .. "DesignAHOn"] = true,
})
local C = VP.RouteMode.New(key)
VP.Modes.Attach(key, {
  build = C.Build, decide = C.Decide, canAct = C.CanAct,
  chooseOption = C.ChooseOption, remainingNeed = C.RemainingNeed,
  cacheTooltip = C.CacheTooltip, tooltipLines = C.TooltipLines,
  surplus = true, space = true, organize = true,
})
VP.Actions.RegisterFamily(key, key, { mode = key, perform = C.Perform })
```

`RouteMode` уже умеет цвета, полные партии на выбранный горизонт, учителя, торговцев, чертежи, запасной рецепт, защиту повторных кликов и подробный tooltip. Особую подсказку можно дать через `C.SocketHint(plan)` (совместимое имя существующего необязательного расширения); особые решения — обёрткой над `C.Decide`. Рабочий образец с чекбоксами и гнёздами — Blacksmith.lua, всего 26 строк.

Далее: включить данные и модуль в `.toc` после зависимостей, написать поведенческий тест, выполнить `bash tests/all.sh`. Mock сам прочитает `.toc`. Регистрации выполняются при загрузке модуля, **до** PLAYER_LOGIN/построения интерфейса. После нового файла нужен полный перезапуск игры.

## Особый режим: контракт Attach

| Поле | Когда нужно |
|---|---|
| `build()`, `decide(plan)` | обязательная пара для самостоятельного режима |
| `canAct()` | дополнительное ограничение поверх общего VP.IsActive |
| `flag` | только совместимость решений старого режима; новые используют d.mode |
| `cacheTooltip(plan,d)`, `tooltipLines(plan,d)` | подробности подготовить при Refresh, выводить без сканирования на hover |
| `remainingNeed(itemID)` | недостача без неподтверждённых покупок; общий аукцион сам вычтет pending |
| `chooseOption(prof,step,skill,owned)` | свой выбор варианта стандартного маршрута |
| `routeBuilder(horizon)` | только для нестандартной схемы данных, как у чар |
| `holdSales(plan)` | временно не перебивать партию продажами |
| `recordNeeds(plan)`, `sendMail`, `optionalNecklace` | существующие особенности чар |
| `surplus`, `space`, `organize` | подключить общие излишки, проверку места, сортировку |
| `options`, `optionsHint` | чекбоксы `{key,label,tip}` и необязательная поясняющая строка |

`decide` возвращает `{click, label, ...}` с русским действием и местом. Режим получает d.mode автоматически. Ключи build/decide — функции; не результаты их вызова. Внутри Build/Decide не выполнять покупки, крафт, обучение или применение чар.

## Новое действие

В модуле фичи вызови `VP.Actions.Register("unique_action", {mode = "mode_id", perform = function(d,plan) ... end})`. Общие обработчики ЛКМ и признак доступного действия подключатся сами. `perform` вызывается только из обработчика клика; возвращает сообщение пользователю. Пересчитывай недостачу перед покупкой, не доверяй старому d.count.

Защищённое действие добавляет `macro = function(d,plan) return text, targetBag, targetSlot end`; `arm(d)` необязателен. Общий UI установит/очистит атрибуты. Сам secure-макрос исполняется раньше PostClick, поэтому проверку повторного запуска нельзя оставлять только в perform. Из старой вкладки действие с `mode` не выполняется.

## Что обычно НЕ менять

Расходы, почта, список изделий, инструменты, сводка и вкладки находят профессии через реестр. Для стандартного расширения не нужны новые условия `if key == ...` в Auction/Actions/Spend/Store/Summary/SellRules/Options/Decision. Если общего поведения недостаточно, добавляй маленький контракт с поведенческим тестом, а не новую копию большого конвейера. Не дроби файл только ради количества файлов.
