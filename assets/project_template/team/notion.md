# The project board in Notion

How the board of {{project}} is built in Notion and how to work in it. The names of its fields are Russian: keep them letter
for letter, the filters and formulas use them. Talk with the owner in the language they write in.

Who does what and how a task becomes part of the app is in `docs/team.md`. The two must agree.

These steps describe a board that is in use, but nobody has run them from the first to the last yet. Read every answer of
Notion while you build, and correct the step that turned out different.

## Rules

- Everything that is work is one card in one database, `BACKLOG`. A board is a filtered view of it,
  never a second database: two copies of a card drift apart. See "The pages".
- A card has one of three levels: epic, main task, subtask. An epic and a main task are two
  different relations, `Эпик` and `Основная задача`. See "Card levels".
- A card has two statuses, `Статус Product` (is it wanted and described) and `Статус DEV` (is it
  built). A card that sits in the wrong list usually has one of them wrong. See "Statuses".
- A sprint holds subtasks and tasks that have none, but no requirements card (БФТ). An epic goes
  into neither a sprint nor a milestone.
- One thing has one name, in Notion, in the docs and in chat. A milestone is "milestone", also in
  Russian text.
- Add no section, tab or field that nobody asked for. The board is read by people who are learning
  it, and each extra place makes it harder.
- Before deleting anything, look inside it and ask the owner. Prefer the trash. Never change who can
  see the pages.
- No keys, passwords or personal data in Notion. No ids of cards or databases in the repository.
- After a change, read it back, from the connector and on the page itself. See "Check".
- A change to the setup (a database, tab, field, status, formula) changes this file in the same session. See "Keep this
  file true".

## Before you start

- **The board exists already**: do not build it again. Ask the owner for the link if you do not have it, read the main page
  and «Правила работы», then go to "Working with cards".
- **There is no board yet**: agree with the owner on the name, a prefix for card numbers (2 to 10 letters, such as `SHOP`;
  one prefix can belong to only one database in a workspace), who is on the team, the first milestones and where the main
  page goes. Then follow "Building it from zero".
- **There are no Notion tools**: the owner connects Notion to Claude Code once, in a terminal, and then starts a new chat:

  ```bash
  claude mcp add --transport http --scope user notion https://mcp.notion.com/mcp
  claude mcp login notion
  ```

Read the connector's own guides before writing: `notion://docs/view-dsl-spec` for tabs,
`notion://docs/database-page-layouts` for page layouts and
`notion://docs/notion-flavored-markdown-spec` for page text.

## The pages

```
<Project>                  what the project is, the sections, the path of a card
├── Правила работы         levels, both statuses, what every card must have
│   └── Команда и встречи
│       ├── Команда        database: one page per person or AI helper, with their open cards
│       ├── Встречи        database, optional: notes of the Scrum meetings
│       └── Devlog         database: what was done, by whom, which commits
├── Milestones             database: the large goals
├── BACKLOG                database: every card
├── Product board          page with a view of BACKLOG
├── DEV Board              page with a view of BACKLOG, three tabs
└── Sprints                database: the weeks of work
```

«Команда и встречи» and the two boards start with a sentence or two saying what they are for. On the main
page the sections stand below the text in this order: Sprints, Milestones, BACKLOG, Правила работы,
Product board, DEV Board. If they come out in another order, the owner drags them in the app. All the texts
are in step 10.

## Card levels

| Level | `Тип аджайл` | Belongs to | Example |
|---|---|---|---|
| Epic | Эпик | nothing | "Orders" |
| Main task | Задача | `Эпик` | "Cancel an order" |
| Subtask | Подзадача | `Основная задача` | "Requirements", "Build the dialog" |
| Standalone task, often a bug | Задача | nothing | "The button does nothing after a restart" |

- `Эпик` is filled only in main tasks, `Основная задача` only in subtasks. With one relation for
  both, an epic showed its main tasks under «Подзадачи», and nobody could tell what they saw.
- Every main task gets an epic. A subtask has no subtasks of its own: small steps are a list in its
  text, and a large subtask is split in two beside it.
- `Тип аджайл` is the level, `Тип задачи` is the kind of work. A main task has no kind, except
  «Гипотеза» while nobody has decided whether to do it. Work without code has none either.
- All levels share one numbering, `ID`.

## Statuses

What to set:

| Card | `Статус Product` | `Статус DEV` | `Команда` |
|---|---|---|---|
| Epic | Принято | Архив | empty, or it would show on the Product board |
| New idea (`Тип задачи` = Гипотеза) | Бэклог | Бэклог | Продукт |
| Idea the owner refused | Архив | Архив | Продукт |
| Main task | В работу, then Принято when its requirements are ready | Бэклог until its first subtask starts, then the stage of its subtasks | Продукт |
| БФТ (requirements) | В процессе, then Готово | Бэклог, then Архив when it is written | Продукт |
| Question (Вопросы к обсуждению) | Принято, then Готово when it is answered | Бэклог, then Готово when it is answered | Продукт |
| Work the owner has not decided on yet: a new bug, a subtask before its БФТ is ready | Бэклог | Бэклог | who will do it |
| The same work once it is wanted and described | Принято | Бэклог | who will do it |

«Who will do it»: Разработка for code and tests, Дизайн for mockups, Маркетинг for the store pages,
Операции for accounts, keys and releases. While a mockup is being drawn for a development card, the card
has Дизайн and the designer; when the owner has chosen, it goes back to Разработка and the developer.

- «Бэклог DEV» shows only cards that are «Принято» or «Готово» in Product, «Бэклог» in DEV, have
  no epic and do not belong to Продукт (an open question is not work for a developer yet). A card that is still «Бэклог» in Product is invisible to the developer, on purpose.
- «Отложена» means later, «Архив» in Product means never.
- When all subtasks are done and the owner accepted the result, the main task gets «Готово» in both. So does
  a standalone task when it is done; a finished subtask may stay «Принято» in Product.

`Статус DEV` then moves:

| `Статус DEV` | What happens |
|---|---|
| Тех. проработка | The developer reads the requirements, asks, and estimates: up to an hour, up to a day, more than a day (split it). If a screen changes, the designer draws it and the owner chooses, before any code |
| В работу | Everything is clear, it can start |
| В процессе | Code and tests, then the developer tries it in the app. At most two cards per person |
| Код ревью | The code is ready, and somebody who did not write it reads it |
| Тестирование | The review has nothing open, and somebody who did not write the code tries it in the app |
| Доработка | The review or the test found something. Fixed, it goes through review and testing again |
| Готово | The owner said to merge, it is in `main`, `Результат` is filled |

- Work without code goes from «В процессе» straight to «Готово».
- When something blocks a card, its status stays, and the reason goes into its discussion.

## What goes into a sprint and a milestone

`Спринт` and `Milestone` are labels on a card, not folders. Fill them in the card.

- **Sprint**: a week of work with one goal. It holds subtasks, and tasks without subtasks. Not a БФТ: it is
  written before the sprint. Not a main task that has subtasks: its parts are often built in different weeks.
- **Milestone**: a large goal, closed by its condition «Готово, когда» and not by a date; it may take
  several sprints. It holds main tasks, their subtasks and standalone tasks, once they are wanted. An idea
  stands in the milestone it would belong to, often a last one made for later ideas. Not a БФТ, not an
  epic, not a refused idea.

Milestones and Sprints show the cards in two columns, `Задачи` and `Подзадачи`: one mixed list hid
which card was part of which. Both columns are formulas over the hidden relation `Все карточки`:

- Never delete `Все карточки`, and never try to write into the two columns.
- In a milestone, `Подзадачи` shows only subtasks whose main task is in *another* milestone. The
  rest are seen inside their task. An empty column is therefore normal.

## Building it from zero

The order matters: a relation needs the database it points to. After each step note the
`collection://` id of what was made; `<…>` below stands for such an id.

### 1. Pages

Create the main page, «Правила работы» in it, «Команда и встречи» inside that, then «Product board»
and «DEV Board» in the main page. Fill the text at the end (step 10).

| Page | Icon | Page | Icon |
|---|---|---|---|
| Main page | one that fits the project | Product board | 🎯 |
| Правила работы | 📘 | DEV Board | 🛠️ |
| Команда и встречи | 📦 | | |

### 2. Databases without relations to cards

«Команда» goes into «Команда и встречи», the other two into the main page.

```sql
-- Команда (lines with -- are labels: send only the statement)
CREATE TABLE ("Имя" TITLE, "Роль" RICH_TEXT, "Кто это" SELECT('Человек':green, 'ИИ':blue))

-- Milestones
CREATE TABLE ("Milestone" TITLE, "Описание" RICH_TEXT,
  "Готово, когда" RICH_TEXT COMMENT 'Проверяемое условие закрытия milestone',
  "Срок" DATE, "Порядок" NUMBER,
  "Версия" RICH_TEXT COMMENT 'Версия релиза, которым заканчивается milestone',
  "Статус" STATUS('Not started':gray:to_do, 'In progress':blue:in_progress, 'Done':green:complete))

-- Sprints
CREATE TABLE ("Спринт" TITLE, "Даты" DATE, "Цель" RICH_TEXT,
  "Статус" STATUS('Not started':gray:to_do, 'In progress':blue:in_progress, 'Done':green:complete))
```

What came out of a sprint is written into its `Цель`, after the review: «… Итог: …».

Give every database its `description` when you create it; it stands under the title:

| Database | Description |
|---|---|
| Команда | Кто работает над {{project}}. Открой страницу человека, и увидишь его задачи. |
| Milestones | Крупные цели проекта: куда идём. Это не рабочие задачи. |
| Sprints | Список спринтов. Спринт длится неделю. Номер это название, а не дедлайн. |
| BACKLOG | Общая база продуктовых и технических задач. Product board и DEV Board показывают эти же задачи. |
| Встречи | Записи встреч Scrum: планирование, daily, обзор и ретроспектива. Это память команды: сабагенты прошлых встреч не помнят. |
| Devlog | Дневник разработки: что сделано, кем, что решили, что дальше. Одна запись на заметный кусок работы. |

Every database gets an icon as soon as it exists, BACKLOG and the two of step 5 too: a list of
sections without icons is hard to read.

| Database | Icon | Database | Icon |
|---|---|---|---|
| Milestones | 🏁 | Команда | 👥 |
| Sprints | 🏃 | Встречи | 🤝 |
| BACKLOG | 🛠️ | Devlog | 📓 |

`CREATE TABLE` takes no icon. Set it in the text of the page that holds the database: fetch that page
and, with `update_content`, add `icon` to the tag of the database, keeping the rest of the tag as it was:

```
<database url="…" data-source-url="…" inline="false" icon="🏁">
```

Then fetch the page again and look for the icon. Setting `icon` on the database itself, as for a
page, answers «Page updated» and changes nothing.

### 3. BACKLOG

In the main page. The order of the options is the sorting order, so «Горит!» comes first.

```sql
CREATE TABLE ("Задача" TITLE, "ID" UNIQUE_ID PREFIX '<PREFIX>',
  "Тип аджайл" SELECT('Эпик':purple, 'Задача':blue, 'Подзадача':gray),
  "Тип задачи" SELECT('БФТ':purple, 'Вопросы к обсуждению':red, 'Разработка':green,
    'Дизайн':orange, 'Исследование':yellow, 'Тестирование':blue, 'Гипотеза':pink),
  "Статус Product" STATUS('Бэклог':gray:to_do, 'В работу':blue:to_do,
    'В процессе':purple:in_progress, 'Доработки':red:in_progress, 'Отложена':yellow:in_progress,
    'Принято':green:complete, 'Готово':green:complete, 'Архив':brown:complete),
  "Статус DEV" STATUS('Бэклог':gray:to_do, 'Тех. проработка':yellow:to_do, 'В работу':blue:to_do,
    'В процессе':purple:in_progress, 'Код ревью':orange:in_progress,
    'Тестирование':pink:in_progress, 'Доработка':red:in_progress,
    'Готово':green:complete, 'Архив':brown:complete),
  "Приоритет" SELECT('Горит!':red, 'Высокий':pink, 'Средний':yellow, 'Низкий':green),
  "Команда" SELECT('Продукт':purple, 'Разработка':green, 'Дизайн':orange, 'Маркетинг':pink,
    'Операции':blue),
  "Дедлайн" DATE COMMENT 'Срок указывают здесь, а не в названии спринта',
  "Результат" RICH_TEXT COMMENT 'После завершения: что сделано и ссылки на материалы',
  "Ответственный" RELATION('<Команда>', DUAL 'Задачи'),
  "Milestone" RELATION('<Milestones>', DUAL 'Все карточки'),
  "Спринт" RELATION('<Sprints>', DUAL 'Все карточки'))
```

Then the two relations of cards to cards, which need the id of BACKLOG itself, one call each:

```sql
ADD COLUMN "Основная задача" RELATION('<BACKLOG>', DUAL 'Подзадачи' 'subtasks')
ADD COLUMN "Эпик" RELATION('<BACKLOG>', DUAL 'Основные задачи' 'main_tasks')
```

Read the schema back: `defaultOption` of both statuses must be «Бэклог». There is no command for the
default, so if it is another one, ask the owner to set it in the app.

### 4. The two columns of Milestones and Sprints

Only after `Все карточки` exists: a formula cannot use a property made or renamed in the same call.

```sql
-- both databases
ADD COLUMN "Задачи" FORMULA('prop("Все карточки").filter(current.prop("Тип аджайл") != "Подзадача")')

-- Sprints
ADD COLUMN "Подзадачи" FORMULA('prop("Все карточки").filter(current.prop("Тип аджайл") == "Подзадача")')

-- Milestones: only subtasks whose main task is in another milestone
ADD COLUMN "Подзадачи" FORMULA('let(cards, prop("Все карточки"), cards.filter(current.prop("Тип аджайл") == "Подзадача" and not current.prop("Основная задача").some(cards.includes(current))))') COMMENT 'Только подзадачи, чья основная задача стоит в другом milestone. Остальные смотри внутри их задачи'
```

`let` is needed there: inside the nested `some`, `prop()` means a property of the inner card.

### 5. Meetings and diary

Both go into «Команда и встречи».

```sql
-- Встречи
CREATE TABLE ("Встреча" TITLE,
  "Тип" SELECT('Планирование':blue, 'Daily':yellow, 'Обзор':green, 'Ретроспектива':purple),
  "Дата" DATE, "Главное" RICH_TEXT COMMENT 'Что решили, одной-двумя фразами',
  "Что меняем" RICH_TEXT COMMENT 'Только для ретроспективы: что делаем иначе в следующем спринте',
  "Спринт" RELATION('<Sprints>', DUAL 'Встречи'))

-- Devlog: the options of "Кто" are the names of the people and helpers
CREATE TABLE ("Запись" TITLE, "Дата" DATE, "Кто" SELECT('<Owner>':green, 'Claude':blue,
    'Вместе':purple),
  "Вид" MULTI_SELECT('Функции':blue, 'Исправления':red, 'Тесты':orange, 'Решения':yellow,
    'Документы':brown, 'Планирование':purple),
  "Коммиты" RICH_TEXT,
  "Спринт" RELATION('<Sprints>', DUAL 'Devlog'),
  "Milestone" RELATION('<Milestones>', DUAL 'Devlog'))
```

Give «Встречи» four page templates (`as_template`), each with its icon and `Тип`: «Планирование: спринт N»,
«Daily», «Обзор: спринт N», «Ретроспектива: спринт N». Their text is in step 10.

### 6. Page layouts

`page_layout` of `update-data-source` replaces the whole layout. A new database has none to read, so
write it whole: `cover`, `title`, `properties`, `discussions`, `editor`. Later, start from the one
that `fetch` returns. Do not list the title property; a property left out stays visible. Put the
properties in this order, and give the hidden ones `"visibility": "hide"`:

| Database | Visible | Hidden |
|---|---|---|
| Milestones | Описание, Срок, Статус, Задачи, Подзадачи | Все карточки, Готово, когда, Версия, Порядок, Devlog |
| Sprints | Даты, Статус, Цель, Задачи, Подзадачи | Все карточки, Встречи, Devlog |
| Команда | Роль, Кто это | Задачи: the page shows them as a table instead (step 8) |
| BACKLOG | ID, Milestone, Дедлайн, Команда, Основная задача, Ответственный, Подзадачи, Приоритет, Результат, Спринт, Статус DEV, Статус Product, Тип аджайл, Тип задачи, Основные задачи, Эпик | |

«Готово, когда» is one property; its name has a comma. «Встречи» and «Devlog» need no layout of their own.

### 7. First pages

The boards filter by pages, so these come before them:

- **Команда**: a page for everyone who can be `Ответственный`. The texts are in step 10. A helper that never
  owns a card, such as a code reviewer, has no page.
- **Milestones**: titles «M0. …», «M1. …», `Порядок` the same number, `Срок` a range of dates, `Версия` only
  where it ends with a release. `Готово, когда` is hidden, so repeat it at the end of `Описание`:
  «… Готово, когда: …».
- **Sprints**: «Спринт 1» and «Спринт 2» with dates and a goal, both «Not started». Do not start a sprint
  yourself: the owner does that at the planning. In a project that has work behind it, «Спринт 0» with
  «Done» holds everything finished before.

Each milestone and sprint gets an icon that fits it.

### 8. Tabs and boards

Tabs stand in the order they were made, and the connector cannot move or delete one. So turn the
«Default view» that comes with a database into the first tab, and make the rest in order. If it is left
beside the tabs, it is an extra table that only the owner can delete, in the app.

`WIDTH` sets the widths of columns and `ICON` the icon of a tab. Widths that are not named are the default ones.

**BACKLOG**, all tables:

| Tab | Filter | Sort | Columns |
|---|---|---|---|
| Эпики | `"Тип аджайл" = "Эпик"` | | Задача, Основные задачи, Статус Product, Ответственный |
| Основные задачи | `"Подзадачи" IS NOT EMPTY AND "Тип аджайл" = "Задача"` | Статус Product | Эпик, Задача, Подзадачи, Статус Product, Статус DEV, Milestone |
| Гипотезы | `"Тип задачи" = "Гипотеза"` | | Задача, ID, Статус Product, Приоритет, Ответственный |
| Активные | `"Статус Product" IN ("Бэклог", "В работу", "В процессе", "Доработки", "Принято") AND "Статус DEV" != "Готово" AND "Тип задачи" != "Гипотеза" AND "Тип аджайл" != "Эпик"` | Приоритет | Задача, ID, Тип аджайл, Тип задачи, both statuses, Приоритет, Ответственный, Команда, Основная задача, Спринт, Дедлайн |
| Реализовано | `"Статус DEV" = "Готово" OR ("Статус Product" = "Готово" AND "Тип аджайл" != "Подзадача")` | | Задача, ID, Тип задачи, both statuses, Ответственный, Результат |
| Отложено | `"Статус Product" IN ("Отложена", "Архив")` | | Задача, ID, Тип аджайл, Статус Product, Приоритет, Ответственный |
| Default view | none; `QUICK FILTER` on both statuses and Команда | | all, Задача first |

```
Эпики             WIDTH "Задача" 320, "Основные задачи" 520
Основные задачи   WIDTH "Milestone" 220, "Задача" 320, "Подзадачи" 420, "Статус DEV" 200, "Статус Product" 200, "Эпик" 220
the other tabs    WIDTH "Задача" 420
```

**Boards.** Make the first view on the page with `parent_page_id` (`show_data_source_title: false`).
Its answer names a new linked database: make the other tabs with that `database_id`, or they become
separate windows one under another.

Product board, one board named «Product board»:

```
FILTER "Команда" = "Продукт"
GROUP BY "Статус Product" BY OPTION SHOW EMPTY ORDER "В работу", "В процессе", "Доработки", "Принято", "Готово", "Бэклог", "Отложена", "Архив", EMPTY HIDE GROUPS "Бэклог", "Отложена", "Архив", EMPTY
SUB GROUP BY "Ответственный" HIDE EMPTY
SHOW "Задача", "Тип задачи", "Приоритет", "Статус DEV"
```

DEV Board, board «Текущий спринт». It hides «Бэклог»: at planning every card gets a status.

```
FILTER "Спринт" = "<page of this sprint>"
GROUP BY "Статус DEV" BY OPTION SHOW EMPTY ORDER "Тех. проработка", "В работу", "В процессе", "Код ревью", "Тестирование", "Доработка", "Готово", "Бэклог", "Архив", EMPTY HIDE GROUPS "Бэклог", "Архив", EMPTY
SUB GROUP BY "Ответственный" HIDE EMPTY
SHOW "Задача", "ID", "Тип задачи", "Приоритет"
```

DEV Board, board «Следующий спринт». Here «Бэклог» is seen, and comes first:

```
FILTER "Спринт" = "<page of the next sprint>"
GROUP BY "Статус DEV" BY OPTION SHOW EMPTY ORDER "Бэклог", "Тех. проработка", "В работу", "В процессе", "Код ревью", "Тестирование", "Доработка", "Готово", "Архив", EMPTY HIDE GROUPS "Архив", EMPTY
SUB GROUP BY "Ответственный" HIDE EMPTY
SHOW "Задача", "ID", "Тип задачи", "Приоритет"
```

DEV Board, table «Бэклог DEV»:

```
FILTER "Статус DEV" = "Бэклог" AND "Статус Product" IN ("Принято", "Готово") AND "Эпик" IS EMPTY AND "Команда" != "Продукт"
SORT BY "Приоритет" ASC
SHOW "Задача", "ID", "Тип задачи", "Статус Product", "Приоритет", "Ответственный", "Спринт"
WIDTH "Задача" 420
```

One directive is one line, `ORDER` and `HIDE GROUPS` included.

The filter `"Эпик" IS EMPTY` keeps main tasks out of «Бэклог DEV»; developers take their subtasks. The
window of the DEV Board has the icon 📋, set in the text of the page as in step 2.

**The rest:**

| Database | Tab | Sort | Columns, width in brackets |
|---|---|---|---|
| Milestones | Default view | Порядок | Milestone (300), Задачи (320), Подзадачи (320), Описание (420), Срок (200), Статус (200) |
| Milestones | Дорожная карта, a timeline: `TIMELINE BY "Срок"` | Порядок | Milestone, Статус, Версия |
| Sprints | Default view | Даты | Спринт (280), Даты (325), Задачи (320), Подзадачи (320), Статус (200), Цель (454) |
| Встречи | Все встречи | Дата, newest first | Встреча, Тип, Дата, Спринт, Главное, Что меняем |
| Встречи | Что меняем: `"Тип" = "Ретроспектива"` | Дата, newest first | Встреча, Спринт, Что меняем |
| Devlog | 📓 Дневник | Дата, newest first | Запись (360), Дата, Кто, Вид, Milestone, Коммиты |
| Команда | 👥 Вся команда | | Имя (220), Роль (340), Кто это |

The timeline shows no table beside the bars (`showTable: false`). There is no directive for it: if the table
is there, the owner hides it in the app.

**Each page of «Команда»** has a table «Надо сделать» under its text:

```
FILTER "Ответственный" = "<this page>" AND "Статус DEV" != "Готово" AND "Статус DEV" != "Архив" AND "Статус Product" != "Отложена"
SORT BY "Приоритет" ASC
SHOW "Задача", "Приоритет", "Статус DEV", "Спринт", "Тип задачи"
WIDTH "Задача" 420
ICON "📋"
```

Two pages differ:

- Product Owner: also `AND "Статус Product" != "Готово" AND "Статус Product" != "Архив"`, and the column
  Статус Product before Статус DEV.
- The owner: also `AND "Тип задачи" != "Гипотеза" AND ("Тип задачи" IS NOT EMPTY OR "Тип аджайл" = "Подзадача")`,
  which leaves out ideas and main tasks.

### 9. Icons and the first cards

- Every card gets an icon by its kind: 📄 БФТ, 🐞 bug, ✨ new function, 🧹 tidying of code, 📱 check on
  a device, ⚖️ question or decision, 🚀 release, 📝 documents. Meetings: 🗓️ планирование, ☀️ daily,
  👀 обзор, 🔁 ретроспектива. A main task gets the icon of its area; the areas belong to the app, so
  agree on them with the owner and list them here. For a new kind, choose an icon and add it. An epic gets the
  icon of its area too, an entry of the Devlog one that fits. The icons of the pages are in step 1, of the
  databases in step 2.
- Then the epics, the main tasks under them, and their subtasks.

### 10. Texts to copy

The text of the pages. Put what you agreed on in place of `<…>`; leave out a line about something
it does not have. In Notion these are ordinary headings, lists and tables.

**Main page**, above the sections. The first line is a callout (icon 💡, `blue_bg`):

```markdown
<What the project is, in one sentence>. Здесь разделы, статусы и путь задачи. Код: <link>

## Разделы

| Раздел | Для чего |
| --- | --- |
| Правила работы | как заводить и вести задачи |
| Milestones | крупные цели: куда идём |
| BACKLOG | общая база всех задач |
| Product board | доска продукта: требования и приёмка |
| DEV Board | доска разработки по спринту |
| Sprints | список спринтов |

## Путь задачи

1. **Идея** попадает в BACKLOG (вкладка «Активные» или «Гипотезы»).
2. **Продукт** пишет требования (подзадача «БФТ») и ведёт их на Product board. Когда готово: Статус Product = «Готово» или «Принято».
3. **Разработка**: задача появляется в бэклоге DEV (Статус DEV = «Бэклог») и берётся в спринт.
4. **DEV Board**: Тех. проработка → В работу → В процессе → Код ревью → Тестирование → Готово. Если нашли замечания: «Доработка» и обратно в работу.
5. **После завершения** в задаче записывают результат: что сделано и ссылки на материалы.

## Уровни задач

Эпик → Задача → Подзадача. У одной задачи обычно подзадачи: БФТ, Вопросы к обсуждению, Разработка, Дизайн.
```

**Правила работы**. The last paragraph is a callout (icon ⚠️, `yellow_bg`), and the page «Команда и встречи»
stands below it:

```markdown
## Команды

- **Product Team**: продукт и разработка. <Owner>, Claude и ИИ-помощники из `.claude/agents`.
- **Marketing**: страницы приложения в магазинах.
- **Operations**: аккаунты, ключи, выпуск сборок.

## Уровни задач

| Уровень | Что это |
| --- | --- |
| Эпик | большая тема из нескольких основных задач |
| Задача | одна функция или одно дело |
| Подзадача | часть задачи: БФТ, вопросы, разработка, дизайн |

## Два статуса у каждой задачи

У задачи два отдельных поля: **Статус Product** и **Статус DEV**. Продукт ведёт первый, разработка второй.

| Статус Product | Что значит |
| --- | --- |
| Бэклог | записано, но не взято |
| В работу | готово к старту |
| В процессе | продукт пишет требования |
| Доработки | требования вернули на правку |
| Отложена | пока не делаем |
| Принято / Готово | продуктовая часть закончена |
| Архив | больше не актуально |

| Статус DEV | Что значит |
| --- | --- |
| Бэклог | в очереди, разработка не начата |
| Тех. проработка | разработчик читает требования, продумывает решение, собирает вопросы и оценивает время; код ещё не пишется |
| В работу | всё понятно, можно начинать |
| В процессе | идёт разработка |
| Код ревью | код написан, его проверяют |
| Тестирование | проверяют, что всё работает |
| Доработка | нашли замечания, вернули на исправление |
| Готово | сделано |

## Приоритеты

Горит! → Высокий → Средний → Низкий.

## Обязательное в задаче

- Понятное название
- Ответственный
- Приоритет
- Описание: что сделать, вводные, требования
- Срок в поле «Дедлайн» (название спринта сроком не считается)
- После завершения: поле «Результат» и ссылки на материалы

## Когда берёшь задачу

1. Проверь, что понятно: что делать, какие вводные, какие требования.
2. Если непонятно, спроси у ответственного за требования.
3. Переведи карточку в «Тех. проработка», разбей задачу на части и оцени время.
4. Двигай карточку по колонкам по мере работы.

ИИ-помощники двигают свои карточки сами, <Owner> свои. «Готово» ставят после слова <Owner>. Роли и путь задачи описаны в проекте, в файле `docs/team.md`.
```

**The first lines** of the other pages:

- Команда и встречи: «То, что нужно реже: люди и ИИ-помощники, встречи и дневник.»
- Product board: «Доска продукта: карточки команды «Продукт» по полю «Статус Product». Ведёт её Product Owner.
  Данные берутся из BACKLOG.»
- DEV Board: «Доска разработки: задачи по полю «Статус DEV», сгруппированы по ответственным. Данные берутся из
  BACKLOG. Ниже три вкладки: текущий спринт, следующий спринт и бэклог разработки.»

**Pages of «Команда»**. The text is two paragraphs, «**Что делает:** …» and «**Когда ставить ответственным:** …»,
and under them the table «Надо сделать». `Кто это` is «Человек» for the owner and «ИИ» for the rest.

| Имя | Роль | Что делает | Когда ставить ответственным |
|---|---|---|---|
| 🙋 `<Owner>` | Scrum Master и владелец приложения | ведёт встречи, говорит последнее слово, проверяет на настоящих телефонах, хранит ключи и аккаунты магазинов | то, что может только человек: проверка на телефоне, аккаунт или ключ |
| 🎯 Product Owner | Отвечает за продукт: что делаем и зачем | ведёт Product board. Пишет требования (БФТ), предлагает порядок задач и ответы на вопросы, принимает результат | карточка команды «Продукт»: основная задача, БФТ или вопрос к обсуждению. Если вопрос про деньги, лицензии или аккаунты, готовит ответ, а «да» или «нет» говорит `<Owner>` |
<!-- if developer -->
| 💻 Developer | Пишет код и тесты | оценивает задачи, пишет код и тесты, исправляет найденное на ревью и в тестировании | ошибка, функция, техдолг или сборка |
<!-- end -->
<!-- if designer -->
| 🎨 Designer | Рисует экраны | рисует, как должен выглядеть экран, и сверяет готовый экран с макетом | сначала нужен рисунок. Когда `<Owner>` выбрал вариант, ответственным становится Developer |
<!-- end -->
<!-- if tester -->
| 🧪 Tester | Ищет баги | проверяет приложение на эмуляторе и симуляторе, ищет баги и слабые места, пишет их в обсуждении карточки | большая проверка, которая сама по себе задача. В обычных задачах на тестировании ответственный не меняется |
<!-- end -->
| 🤖 Claude | Помощник Scrum Master | готовит встречи, раздаёт работу сабагентам, следит за досками, ведёт записи встреч и devlog | доски и документы. Если для дела нужны и `<Owner>`, и Claude, ставим обоих |

**Templates of «Встречи»**. The first line is the purpose, then «## Как вести» with a numbered list (Daily has
none), then the empty headings (`##`) to fill in:

| Template | Зачем | Как вести | Headings |
|---|---|---|---|
| 🗓️ Планирование: спринт N | Зачем: договориться, что делаем в этом спринте и ради чего. До часа. | 1. Спросить продакта: какая цель спринта и почему она сейчас важнее других? 2. Спросить разработчиков: какие задачи успеем, где риск, что от чего зависит? 3. Убрать лишнее, если не помещается 4. Проверить: у каждой задачи понятно, когда она готова? 5. Утвердить цель | Цель спринта, Что взяли, Что не взяли и почему, Риски |
| ☀️ Daily | Зачем: понять, идём ли к цели спринта. До 15 минут, в начале рабочей сессии. | | Что сделано с прошлого раза, Что делаем сейчас, Что мешает |
| 👀 Обзор: спринт N | Зачем: посмотреть на готовое и решить, что дальше. | 1. Вспомнить цель спринта 2. Показать готовое в самом приложении, а не на словах 3. Спросить продакта по каждой задаче: принято или возвращаем? 4. Решить, что меняется в backlog | Цель достигнута?, Принято, Возвращаем и почему, Что меняем в backlog |
| 🔁 Ретроспектива: спринт N | Зачем: улучшить не приложение, а то, как мы работаем. Сразу после обзора. | 1. Проверить: сделали ли то, что решили изменить в прошлый раз? 2. Спросить каждого: что помогло, что мешало? 3. Говорить о процессе, а не о том, кто виноват 4. Выбрать одно или два изменения, не больше | Что помогло, Что мешало, Что меняем в следующем спринте |

**An entry of the Devlog** has the headings «Что сделано», «Что решили», «Что дальше».

## Working with cards

**A new card** has a clear title, an icon, `Тип аджайл`, `Ответственный`, `Приоритет`, a
description, and the statuses from "Statuses". A main task also has its `Эпик`, a subtask its
`Основная задача`; a standalone task has neither, and with an epic it would vanish from «Бэклог DEV».
Look for the same card first. `Дедлайн` is only for a real date.

| `Тип задачи` | What the description holds | Who writes it |
|---|---|---|
| none: main task | What the user needs and why, how it is checked | Product |
| none: work without code (accounts, texts) | What to do, what must be there at the end | Who will do it |
| БФТ | Goal, scenario, rules and fields, what is not in this version. No code | Product |
| Вопросы к обсуждению | One question: what is now, the options, «Рекомендую», later «Решение» | Who asks |
| Разработка | Where it is in the code, what the user sees, «Готово, когда», parts, estimate | Developer |
| Дизайн | What to draw, link to the mockup | Product or designer |
| Исследование | What to find out or measure | Who needs it |
| Тестирование | What to check, under which conditions, where the result goes | Tester |
| Гипотеза | The idea, nobody has decided yet | Anybody |

**An idea** is a main task of the kind «Гипотеза» with an epic. The owner decides. If yes: empty
`Тип задачи`, `Статус Product` = «В работу», and write a БФТ and the questions under it. If no:
«Отложена» or «Архив».

**`Ответственный`** is who does the work: Product Owner for everything on the Product board, the owner
for accounts, keys and checks on a real phone. In review and testing it stays the same, as that person
fixes what is found. Two only when both are needed.

**Who changes a card.** The main session gives an agent the number of a card and its link, as an agent cannot ask for it. Each
agent works in that card: it reads the task there, writes into the discussion and
moves `Статус DEV` through its own stage. The main session checks that it happened,
moves a card that Product Owner returned to «Доработка», fills `Результат` and does the rest. If an
agent had no access to Notion, the main session writes the texts of its report into the card.

**A card in «Тестирование»** is never checked by the one who wrote the code. The test covers the task itself and what
stands beside it; the automated tests run for the whole project, and the whole path of a user is walked before a release.
What only a real phone shows is checked by a person, on a card of its own. The report names the tool of each check.

**A bug** found while its task is being tested is a comment in that card, and the card goes to
«Доработка». An older bug found on the way is a card of its own: `Тип аджайл` = Задача, `Тип задачи`
= Разработка, no epic. It does not hold up the task. A closed card is not opened again.

**Planning a sprint**, on the owner's word: set `Спринт` in the cards and move `Статус DEV` from
«Бэклог» to «Тех. проработка», or «В работу» when nothing is unclear. The current sprint hides
«Бэклог», so a card left there is not seen. Then point the filters of «Текущий спринт» and
«Следующий спринт» at the new pages. They do not move by themselves.

**Closing a sprint** takes two meetings, also when all its cards are done. Обзор: look at the app
itself, the owner accepts, the result goes into `Цель` of the sprint, and an unfinished card goes back
to «Бэклог» with `Спринт` emptied. Ретроспектива: choose one or two changes in how the work is done.
Then the sprint gets «Done». The owner leads the meetings, the main session prepares and writes them down.

**Finishing a card**: the tests pass, the test ended with «готово», Product Owner found every criterion met, the documents changed with the code, and
the owner said to merge. Fill `Результат` (what was done, the pull request, what was not checked), then
set `Статус DEV` = «Готово». In a subtask `Статус Product` may stay «Принято»; a main task and a
standalone task get «Готово» in both. The full list is in `docs/team.md`, "When a task is done".

**Comments**: talk about the task goes into the discussion of the card, where anybody may write; talk
about the code goes into the pull request, and its outcome into the card in one line. The tester
numbers the bugs («баг 1»), the developer answers under the same number. A question that changes the
requirements gets a subtask «Вопросы к обсуждению». The connector writes everything from one account, so begin with the role:
«Продакт:», «Дизайнер:», «Разработчик:», «Код-ревью:», «Тестер:».

Do not rewrite a closed card or another author's requirements: ask in the discussion, and the author
changes the text. The Devlog says what is already done, never what is planned.

## Traps of the connector

- **Schema**: `ALTER COLUMN` on a select or status removes every option not listed. List them all.
- **Views**: a new `FILTER` replaces the whole old one, and `SHOW` the whole list of columns. Send
  them complete. To "move" a tab, rewrite the name, filter, sort and columns of two tabs.
- **ID**: the property is `ID` in the settings of a view and `userDefined:ID` in queries and page
  properties. Dates are written as `date:Дедлайн:start`.
- **Relations** want the link or id of a page, not its title. A link may still point to a page in
  the trash, so open the page before saying it is there.
- **Formula columns** cannot be read or queried through the connector. Query `Все карточки`, and
  look at the columns in a browser.
- **SQL and rows queries** have a quota for the whole workspace and may stop working for a while. A query
  of a saved view (`mode: "view"`) went on working. One query over two databases needs a paid plan: ask each
  database on its own.
- **The page in a browser** may first show an old copy. Reload, and give formulas some 20 seconds.
- **Editing a comment** can be a paid feature. Read the text again before posting.

## Check

- Each database, tab and column of the sections above exists under exactly that name, with its description,
  comment, icon and place, and there is no «Default view» left over in «Встречи», «Devlog» and «Команда».
- Put in one epic, one main task, a finished БФТ, a subtask to build and a bug the owner wants, with
  the statuses, sprint and milestone described above. Then:
  - the epic lists the main task under «Основные задачи» and nothing under «Подзадачи»;
  - the main task lists both subtasks;
  - «Бэклог DEV» shows the subtask and the bug, and no main task;
  - the sprint shows the bug in «Задачи» and the subtask in «Подзадачи»;
  - the milestone shows the main task and the bug, and the subtask in neither column.
- Every main task has an epic, and no subtask has one.
- After changing a filter, compare the number of cards in the tab with a query.
- Ask the owner before removing the test cards, or use real ones.

## Keep this file true

- Changed in Notion: change it here, and on «Правила работы» in Notion if it says it too. Changed in how the work goes:
  change `docs/team.md`.
- A new trap goes into "Traps of the connector" with what to do instead. One that is gone goes out.
- Cards, dates, names of milestones and epics of a project do not belong here.
