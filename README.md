# Todo List — Angular + Express + SQLite

Список дел на Angular 20 с бэкендом на Express и хранением данных в SQLite.

## Возможности

- Добавление задач (кнопка «Добавить» или Enter)
- Отметка выполнения кликом по чекбоксу или по тексту задачи
- Удаление задачи кнопкой `×`
- Счётчик активных задач в футере
- Очистка выполненных задач
- Пустое состояние — «Задач пока нет»
- Сохранение состояния в SQLite (переживает перезагрузку и рестарт сервера)

## Стек

- Angular 20 (standalone components, signals)
- Express 5 (REST API, TypeScript, запуск через `tsx`)
- better-sqlite3 (синхронный SQLite-драйвер)
- TypeScript 5.8
- npm workspaces (монорепозиторий)

## Структура

```
app/
├── frontend/                        # Angular-приложение
│   ├── angular.json                 # конфигурация сборки и dev-сервера
│   ├── package.json
│   ├── proxy.conf.json              # прокси /api → :3000
│   ├── tsconfig.json                # базовый tsconfig
│   ├── tsconfig.app.json            # tsconfig для сборки
│   ├── tsconfig.spec.json           # tsconfig для тестов
│   ├── public/
│   │   └── favicon.ico
│   └── src/
│       ├── app/
│       │   ├── app.ts               # корневой компонент
│       │   ├── app.html             # шаблон списка
│       │   ├── app.css              # стили компонента
│       │   ├── app.config.ts        # провайдеры Angular
│       │   ├── models/
│       │   │   └── task.model.ts    # интерфейс Task
│       │   └── services/
│       │       └── todo.service.ts  # состояние (signals) + HTTP-клиент
│       ├── index.html
│       ├── main.ts
│       └── styles.css               # глобальные стили
│
└── backend/                         # Express API
    ├── package.json
    ├── tsconfig.json
    ├── index.ts                     # точка входа Express, раздача статики
    ├── db/
    │   └── database.ts              # подключение SQLite, схема, репозиторий
    ├── routes/
    │   └── tasks.routes.ts          # CRUD-маршруты /api/tasks
    └── data/
        └── todo.sqlite              # файл БД (создаётся автоматически)

package.json                 # корневой манифест workspaces + общие скрипты
```

## Установка

```bash
npm install
```

## Запуск

```bash
npm run dev        # бэкенд :3000 + фронтенд :4200 (одновременно)
```

Либо по отдельности:

```bash
npm run server     # API на http://localhost:3000 (с hot-reload через tsx watch)
npm start          # фронтенд на http://localhost:4200
```

В dev-режиме запросы `/api/*` проксируются с порта 4200 на 3000
(`app/frontend/proxy.conf.json`).

## Production

```bash
npm run build      # сборка фронтенда в app/frontend/dist/todo-app/browser
npm run server:prod
```

Бэкенд раздаёт собранный фронтенд статикой, поэтому приложение доступно
целиком на одном порту — http://localhost:3000.

## API

| Метод  | Путь                    | Описание                          | Ответ        |
| ------ | ----------------------- | --------------------------------- | ------------ |
| GET    | `/api/tasks`            | список задач                      | `Task[]`     |
| GET    | `/api/tasks/:id`        | задача по id                      | `Task`       |
| POST   | `/api/tasks`            | создать задачу `{ text }`         | `Task` (201) |
| PATCH  | `/api/tasks/:id`        | переключить/выставить `done`      | `Task`       |
| DELETE | `/api/tasks/:id`        | удалить задачу                    | `204`        |
| DELETE | `/api/tasks/completed`  | удалить все выполненные           | `{ removed }`|
| GET    | `/api/health`           | проверка живости                  | `{ status }` |

Формат задачи:

```json
{ "id": 1, "text": "Купить молоко", "done": false, "createdAt": "2025-01-01 10:00:00" }
```

## Переменные окружения

| Переменная | По умолчанию                  | Назначение                  |
| ---------- | ----------------------------- | --------------------------- |
| `PORT`     | `3000`                        | порт API-сервера            |
| `HOST`     | `localhost`                   | хост API-сервера            |
| `DB_PATH`  | `app/backend/data/todo.sqlite`| путь к файлу SQLite         |

## Архитектура

Клиент (`TodoService`, `providedIn: 'root'`) хранит список в `signal` и
обновляет его после каждого запроса к API. Производные значения (`remaining`,
`completed`, `isEmpty`) — вычисляемые `computed`-сигналы.

На сервере слой доступа к данным вынесен в `taskRepository`
(`app/backend/db/database.ts`): он готовит SQL-запросы один раз при старте и
выполняет их синхронно. Таблица `tasks` создаётся автоматически при первом
запуске, включён режим WAL-журналирования.
