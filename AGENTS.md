# AGENTS.md — VibeProf

Аддон WoW 3.3.5a (Interface 30300, ruRU), Lua 5.1. Ветка `vibeprof`; `main` — другой аддон VibeExport. Файлы в корне. Карта: [ARCHITECTURE.md](ARCHITECTURE.md). Отвечай пользователю по-русски.

Не читай большие файлы целиком: ищи `grep -n 'function UI.Decide'` и читай только нужную функцию.

## Что менять, чтобы изменить X

| X | Файлы |
|---|---|
| Маршрут ювелирки | `Data_JC.lua`, `Planner.Build` |
| Маршрут наложения чар | `Data_Enchant.lua`, `Enchant.lua` (`EN.Build`, `EN.Decide`, `EN.Perform`) |
| Выбор действия ЛКМ (ювелирка) | `Decision.lua` (`VP.Refresh`, `UI.Decide`), `Planner.Tasks` |
| Выполнение клика | `Actions.lua` (`UI.Perform`, `performAction`, `UI.BusyStatus`) |
| Тексты подсказки | `Text.lua` (`UI.Instruction`, `UI.TaskView`), `Tooltip.lua` |
| Кнопка, защищённые макросы, главное окно | `UI.lua` (`UI.UpdateSecure`) |
| Окно ПКМ, вкладки, настройки | `Options.lua`, `Modes.lua` |
| Покупка, потолок цены | `Auction.lua` (`A.Reference`, `A.Cap`, `A.RemainingNeed`), `Mail.lua` |
| Продажа | `Sell.lua`, `Auction.lua` (`A.ChooseSellUnit`, `A.PostOne`) |
| Зарабатывание | `Earn.lua`, `Data_Earn.lua`, стратегии `E.RegisterStrategy` |
| Почта, покупки в пути | `Mail.lua` |
| Сохранённые данные | `Core.lua` (`defaults`, `VP.ValidateDB`), `Store.lua` (spent/bulk по профессиям) |
| Сумки, место | `Space.lua`, `Inventory.lua` |
| Цены Аукционатора | `Prices.lua` |
| Между персонажами | `Account.lua` |

## Правила

- Все тексты по-русски; названия предметов в именительном падеже с количеством: «Мифриловый слиток x79». Каждое состояние говорит, что сделать и где.
- Никаких новых слеш-команд: всё в окне по ПКМ.
- ЛКМ — лучшее действие в текущем месте; ПКМ — окно. Повторные клики не дублируют действие. Когда всё сделано — «Хватит».
- Ничего в бою и в подземельях/рейдах (`VP.IsActive()`).
- Покупки только по клику, потолок цены — единственный лимит, одно подтверждение на предмет. Покупки в пути только после «Вы выиграли торги».
- Новый файл — в `VibeProf.toc` после зависимостей и в `MOCK.load` в `tests/mock.lua`. После нового файла нужен полный перезапуск игры.
- Данные игры (ID, названия) сверяй с ru.wowhead.com/wotlk.

## Тесты

```bash
bash tests/all.sh   # luac всех файлов, сверка MOCK.load с .toc, все тесты, код выхода честный
```

## Установка

Скопировать в `/media/vasilii/externalssd/WorldOfWarcraft/Interface/AddOns/VibeProf/` только файлы из `.toc` и сам `.toc`, удалить устаревшие, сверить md5. Git: `git pull --rebase origin vibeprof`, `git push origin vibeprof`, без force.

## 0.10.0

| X | Файлы |
|---|---|
| Просеивание | `Prospect.lua`, данные `Data_Extra.lua` (`VP.ProspectOres`) |
| Ежедневки ювелира | `Daily.lua`, `Data_Extra.lua` (`VP.JCDaily`) |
| Эмблемы | `Emblem.lua`, `Data_Extra.lua` (`VP.Emblems`, `VP.EmblemGems`) |
| Перевыставление перебитых лотов | `Repost.lua` |
| Сводка дня | `Summary.lua` |
| Подключение к решению | `Decision.lua` (конец `VP.Refresh`) |
