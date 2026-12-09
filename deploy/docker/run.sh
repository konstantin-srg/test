#!/bin/sh
# Запуск приложения на сервере (вызывается systemd-юнитом todo-app.service).
# Контейнер собирается из образа todo-app:local, БД хранится в /srv/todo-app/data
# (вне каталогов релизов — не теряется при деплое).
set -e
mkdir -p /srv/todo-app/data
docker rm -f todo-app 2>/dev/null || true
exec docker run -d --name todo-app \
  --restart unless-stopped \
  -p 3000:3000 \
  -v /srv/todo-app/data:/srv/app/app/backend/data \
  todo-app:local
