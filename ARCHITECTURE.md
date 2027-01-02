# VibeAITools 0.15 — короткая карта

Задача → `python3 tools/vpcontext.py --task '…'`. Функция → `--symbol Имя --lines 60`.
Контракт и шаблон: [docs/EXTENDING.md](docs/EXTENDING.md). Полный перечень загрузки — **VibeAITools.toc**, а не эта карта.

| Зона | Где читать | Контракт |
|---|---|---|
| Данные профессии | `Data_*.lua`, `Core.lua` | `VP.RegisterProfession`; порядок `VP.profOrder` |
| Режим | `Modes.lua`, пример `Blacksmith.lua` | `Register`, `Attach`, `Profession`, `ForProfession` |
| Обычный маршрут | `RouteMode.lua`, `Planner.lua` | `RouteMode.New`, контроллер `Build/Decide/Perform` |
| Нестандартные чары | `Enchant.lua` | собственный план/решение; тот же общий конвейер |
| Порядок действий режима | `ModeRuntime.lua` | почта, продажи, необязательные задачи, tooltip, публикация |
| Новое действие | `ActionRegistry.lua` | `Register(id, {perform, macro?, arm?, mode?})` |
| Закупка | `Shopping.lua`, `Auction.lua` | `Shopping.AhBuy`, `A.RemainingNeed/Buy/Cap` |
| Ротация заработка | `EarnRotation.lua` | `Plan`: рецепты и материалы → очередная партия; `Room`: предел целого лота; `Lines`: рекомендации и лимиты |
| Почта и расходы | `Mail.lua`, `Spend.lua`, `Store.lua` | подтверждение покупки; профессия/шаг сохраняются до ответа сервера |
| Рецепты/крафт/учитель | `Recipes.lua`, `Craft.lua` | текущая профессия из Modes; learned cache, `DoCraft/Learn` |
| Продажа | `Sell.lua`, `SellRules.lua` | изделия и защита инструментов из реестра профессий |
| Место/сортировка | `Space.lua` | принадлежность сумок по инструментам; общие реагенты не гоняются между сумками |
| ЛКМ и интерфейс | `Actions.lua`, `UI.lua`, `Options.lua` | действия из реестра, настройки из `mode.options` |
| Подсказка | `Text.lua`, `Tooltip.lua` | текущий шаг и `mode.tooltipLines`; дорогие данные готовятся при Refresh |
| Заработок | `Earn.lua`, `Data_Earn.lua` | `Earn.RegisterStrategy`; свои приоритеты сохранены |
| Остальные фичи | `Daily/Prospect/Emblem/Repost/Account/Summary.lua` | см. карту `vpcontext.py`; сводка обходит все профессии |
| Экспорт/начало/таланты | `Export_*.lua`, `Start.lua`, `Talents.lua` | отдельный существующий формат экспорта |
| Координаты/лог | `NPCMap.lua`, `Debug.lua`, `tools/vplog.py` | источники Questie/Wowhead, `VP.Debug.Add` |

## Поток и границы

Событие → RequestUpdate → Refresh → один снимок `Planner.InventoryPlan` → план текущего режима → решение → кнопка/окно/tooltip. ЛКМ → общий контроль занятости → зарегистрированное действие или старое стандартное действие. Secure-макрос исполняется **до PostClick**; проверка занятости для чар есть и в `EN.DoCast`.

`managed`-режим определяется наличием `build` и `decide` в `Modes.Attach` и проходит через `ModeRuntime`. Ювелирка/заработок продолжают использовать проверенный конвейер `Decision.lua`; его приоритеты не переписаны. `ActionRegistry.RegisterFamily` и `EN.AhBuy` — совместимые адаптеры старых действий, новым фичам нужны точные ID и `Shopping.AhBuy`.

Снимок сумок/банка/почты живёт только в одном Refresh и не хранится между событиями. Чары больше не строят маршрут ювелирки ради инвентаря. Raw `Planner.Build(key, horizon)` считает стандартный маршрут; нестандартный формат может дать `routeBuilder` в Attach. Внутри обычного контроллера нельзя направлять raw Build обратно в его собственный Build.

## Данные

`VibeAIToolsDB` — персонаж, `VibeAIToolsAccountDB` — аккаунт. Владелец поля указан в `Store.OWNERS`; `RegisterSettings` дополняет его автоматически. `spentByProf[key]`/`bulkByProf[key]` отделены по профессиям; старые `spent`/`bulk` остаются ссылками на выбранную. Не меняй эти ссылки вручную.

`shoppingSteps`: 1 — текущий шаг, N — N шагов с текущим, 0 — весь остаток. Настройка общая для трёх профессий на персонаже; nil сохраняет прежний режим до первого изменения ползунка. Покупки учитывают банк, почту и подтверждённый transit; неподтверждённая покупка остаётся pending. Обучение и покупки записываются в исходную профессию/шаг даже после смены вкладки.

## Проверка расширения

`bash tests/all.sh` проверяет синтаксис и запускает все Lua-тесты. Mock загружает файлы непосредственно из игрового `.toc`. `tests/review_runtime.lua` подключает синтетическую четвёртую профессию без изменения общих модулей; `tests/review_correctness.lua` проверяет расходы, снимок инвентаря и повторные secure-касты. В игре эти тестовые ID отсутствуют.
