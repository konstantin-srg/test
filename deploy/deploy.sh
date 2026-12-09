#!/usr/bin/env bash
# =============================================================================
# deploy/deploy.sh — деплой приложения на удалённый сервер.
#
# Запускается ЛОКАЛЬНО из любой точки проекта:
#   bash deploy/deploy.sh              # полный деплой: упаковать -> залить -> собрать -> перезапустить
#   bash deploy/deploy.sh --status     # статус сервиса и последних деплоев
#   bash deploy/deploy.sh --restart    # перезапуск сервиса (без загрузки исходников)
#   bash deploy/deploy.sh --rollback   # откат к предыдущему релизу
#   bash deploy/deploy.sh --help
#
# Файлы деплоя:
#   deploy/docker/Dockerfile             — multi-stage сборка образа
#   deploy/docker/Dockerfile.dockerignore — исключения из контекста сборки
#   deploy/docker/run.sh                 — серверный запуск контейнера (вызывает systemd)
#   deploy/systemd/todo-app.service      — systemd-юнит (автостарт при загрузке сервера)
#
# Полный деплой:
#   1. Пакует исходники (исключения — те же, что в deploy/docker/Dockerfile.dockerignore)
#   2. Заливает tarball на сервер, распаковывает в /srv/todo-app/releases/<ts>
#   3. Собирает Docker-образ, атомарно переключает симлинк current,
#      обновляет systemd-юнит и run.sh на сервере
#   5. Ждёт /api/health на порту 3000, сверяет SHA-256 исходников с label образа
#   6. Удаляет старые релизы (хранятся последние 5)
# =============================================================================

set -Eeuo pipefail
IFS=$'\n\t'

# ---- Настройки -------------------------------------------------------------
# Все настройки берутся из deploy/.env:
#   SSH_HOST, SSH_PORT, SSH_USER, SSH_PASS, SSH_KEY — параметры SSH
#   PROJECT_NAME — слаг проекта (влияет на пути и имена на сервере)

ENV_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.env"
[ -f "$ENV_FILE" ] || die "не найден deploy/.env"
set -a
. "$ENV_FILE"
set +a

HOST="${SSH_HOST:?deploy/.env: SSH_HOST не задан}"
PORT="${SSH_PORT:-22}"
USER="${SSH_USER:?deploy/.env: SSH_USER не задан}"
KEY="${SSH_KEY:?deploy/.env: SSH_KEY не задан}"
APP_PORT="${APP_PORT:-3000}"

SSH_OPTS=(-o ConnectTimeout=20 -o StrictHostKeyChecking=accept-new -o BatchMode=yes)

if [ -n "${SSH_PASS:-}" ]; then
  command -v sshpass >/dev/null 2>&1 || die "задан SSH_PASS, но не установлен sshpass"
  SSH_OPTS+=(-o PreferredAuthentications=password -o PubkeyAuthentication=no)
  SSH_CMD() { sshpass -p "$SSH_PASS" ssh -p "$PORT" "${SSH_OPTS[@]}" "$USER@$HOST" "$@"; }
  SCP_CMD() { sshpass -p "$SSH_PASS" scp -P "$PORT" "${SSH_OPTS[@]}" "$@"; }
else
  SSH_CMD() { ssh ${KEY:+-i "$KEY"} -p "$PORT" "${SSH_OPTS[@]}" "$USER@$HOST" "$@"; }
  SCP_CMD() { scp ${KEY:+-i "$KEY"} -P "$PORT" "${SSH_OPTS[@]}" "$@"; }
fi

REMOTE_ROOT="/srv/${PROJECT_NAME:?deploy/.env: PROJECT_NAME не задан}"
RELEASES_DIR="$REMOTE_ROOT/releases"
CURRENT_LINK="$REMOTE_ROOT/current"
SERVICE_NAME="$PROJECT_NAME"
CONTAINER_NAME="$PROJECT_NAME"
IMAGE_NAME="$PROJECT_NAME:local"
KEEP_RELEASES=5

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # deploy/ лежит в корне проекта
cd "$ROOT"

# ---- Проверка зависимостей -------------------------------------------------
need ssh
need scp
if [ -z "${SSH_PASS:-}" ]; then need tar; need sha256sum; else need sshpass; fi

# ---- Разбор аргументов -----------------------------------------------------
MODE=deploy
for arg in "$@"; do
  case "$arg" in
    --status)   MODE=status ;;
    --restart)  MODE=restart ;;
    --rollback) MODE=rollback ;;
    --help|-h)  sed -n '2,27p' "$0"; exit 0 ;;
    *)          die "неизвестный аргумент: $arg (см. bash deploy/deploy.sh --help)" ;;
  esac
done

# ---- Режимы --status / --restart / --rollback ------------------------------
if [ "$MODE" = status ]; then
  SSH_CMD "set -e
    systemctl status $SERVICE_NAME --no-pager -l | head -15 || true
    echo '--- контейнер ---'
    docker ps -a --filter name=$CONTAINER_NAME --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'
    echo '--- health ---'
    curl -fsS -m 5 http://127.0.0.1:$APP_PORT/api/health || echo 'health: НЕ ОТВЕЧАЕТ'
    echo
    echo '--- релизы ---'
    ls -1t $RELEASES_DIR 2>/dev/null | head -5 || true
    echo '--- текущий релиз ---'
    readlink -f $CURRENT_LINK 2>/dev/null || echo 'симлинк current ещё не создан'
  "
  exit 0
fi

if [ "$MODE" = restart ]; then
  log "Перезапуск $SERVICE_NAME на $HOST..."
  SSH_CMD "systemctl restart $SERVICE_NAME && sleep 2 && curl -fsS -m 5 http://127.0.0.1:$APP_PORT/api/health && echo && systemctl is-active $SERVICE_NAME"
  log "Готово."
  exit 0
fi

if [ "$MODE" = rollback ]; then
  log "Откат к предыдущему релизу..."
  SSH_CMD "set -e
    cd $RELEASES_DIR
    CURRENT=\$(basename \$(readlink -f $CURRENT_LINK))
    PREV=\$(ls -1t | grep -v \"^\$CURRENT\$\" | head -1)
    [ -n \"\$PREV\" ] || { echo 'нет предыдущего релиза'; exit 1; }
    ln -sfn $RELEASES_DIR/\$PREV $CURRENT_LINK
    systemctl restart $SERVICE_NAME
    sleep 2
    curl -fsS -m 5 http://127.0.0.1:$APP_PORT/api/health && echo
    echo \"Откатился на \$PREV\"
  "
  exit 0
fi

# ---- Полный деплой ---------------------------------------------------------
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # deploy/ лежит в корне проекта
cd "$ROOT"
[ -f package.json ] || die "не найден package.json — запустите скрипт внутри проекта"
[ -f deploy/docker/Dockerfile ] || die "deploy/docker/Dockerfile не найден"
[ -f deploy/docker/Dockerfile.dockerignore ] || die "deploy/docker/Dockerfile.dockerignore не найден"

TS=$(date +%Y%m%d-%H%M%S)
LOCAL_TMP=$(mktemp -d)
TARBALL="$LOCAL_TMP/sources-$TS.tar.gz"
trap 'rm -rf "$LOCAL_TMP"' EXIT

log "1/6 Пакую исходники..."
# Исключения — те же, что в deploy/docker/Dockerfile.dockerignore
tar -czf "$TARBALL" \
  --exclude='./node_modules' \
  --exclude='./app/frontend/dist' \
  --exclude='./app/frontend/.angular' \
  --exclude='./app/backend/data' \
  --exclude='./app/backend/out-tsc' \
  --exclude='./.git' \
  --exclude='./.idea' \
  --exclude='./.vscode' \
  --exclude='./.angular' \
  --exclude='./coverage' \
  --exclude='./*.log' \
  --exclude='./.DS_Store' \
  --exclude='./Thumbs.db' \
  -C "$(pwd)" .
SRC_SHA=$(sha256sum "$TARBALL" | cut -d' ' -f1)
log "   исходники: $(du -h "$TARBALL" | cut -f1), sha256=$SRC_SHA"

log "2/6 Заливаю на $HOST..."
SSH_CMD "mkdir -p $RELEASES_DIR/$TS"
SCP_CMD "$TARBALL" "$USER@$HOST:$RELEASES_DIR/$TS/sources.tar.gz"
SSH_CMD "sha256sum $RELEASES_DIR/$TS/sources.tar.gz"
log "   загружено."

log "3/6 Распаковка + сборка образа на сервере (это займёт несколько минут)..."
SSH_CMD "set -e
  cd $RELEASES_DIR/$TS
  tar -xzf sources.tar.gz && rm -f sources.tar.gz
  cd /srv/todo-app/releases/$TS
  docker build -f deploy/docker/Dockerfile -t $IMAGE_NAME --label sources.sha256=$SRC_SHA --label release=$TS .
"

log "4/6 Обновляю systemd-юнит и run.sh, активирую релиз, перезапускаю сервис..."
SCP_CMD "deploy/systemd/todo-app.service" "$USER@$HOST:/etc/systemd/system/todo-app.service"
SCP_CMD "deploy/docker/run.sh"           "$USER@$HOST:/srv/todo-app/run.sh"
SSH_CMD "set -e
  chmod +x /srv/todo-app/run.sh
  systemctl daemon-reload
  ln -sfn $RELEASES_DIR/$TS $CURRENT_LINK
  systemctl restart $SERVICE_NAME
  sleep 2
"

log "5/6 Жду health-check на порту $APP_PORT..."
for i in $(seq 1 30); do
  if SSH_CMD "curl -fsS -m 3 http://127.0.0.1:$APP_PORT/api/health" >/dev/null 2>&1; then
    log "   приложение отвечает (попытка $i)"
    break
  fi
  [ "$i" = 30 ] && { SSH_CMD "systemctl status $SERVICE_NAME --no-pager | head -20; docker logs --tail 30 $CONTAINER_NAME"; die "приложение не отвечает после 30 попыток"; }
  sleep 2
done

log "6/6 Проверяю, что на сервере та версия, которую мы загрузили..."
SSH_CMD "set -e
  LABEL_SHA=\$(docker inspect $IMAGE_NAME --format '{{ index .Config.Labels \"sources.sha256\" }}')
  if [ \"\$LABEL_SHA\" != '$SRC_SHA' ]; then
    echo \"sha256 не совпал: образ=\$LABEL_SHA, локально=$SRC_SHA\"
    exit 1
  fi
  echo 'sha256 совпадает — на сервере именно эта версия'
  docker image prune -f >/dev/null
  ls -1t $RELEASES_DIR | tail -n +$((KEEP_RELEASES + 1)) | xargs -r -I{} rm -rf $RELEASES_DIR/{}
"

log "Деплой завершён: $TS (sha256=$SRC_SHA)"
log "Приложение: http://$HOST:$APP_PORT"
