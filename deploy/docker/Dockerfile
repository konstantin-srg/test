# syntax=docker/dockerfile:1
# Multi-stage build: Angular-фронтенд + Express/SQLite-бэкенд в одном контейнере.
# База — node:24-slim (Debian, glibc). better-sqlite3 v13 не поставляет prebuilt-бинарники,
# поэтому в deps-стадии ставим компилятор (python3/make/g++) и собираем модуль из исходников.
# Сборка: docker build -f deploy/docker/Dockerfile <корень проекта>
# Приложение слушает PORT (по умолчанию 3000).

ARG NODE_VERSION=24-slim

# ---------- Stage 1: deps — prod-зависимости бэкенда (native better-sqlite3) ----------
FROM node:${NODE_VERSION} AS deps
RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 make g++ \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /repo
COPY package.json package-lock.json ./
COPY app/backend/package.json app/backend/package.json
COPY app/frontend/package.json app/frontend/package.json
RUN npm ci --workspace backend --no-audit --no-fund \
 && node -e "require('better-sqlite3')(':memory:').exec('select 42')"
# без --omit=dev: tsx (в devDependencies) — реальный рантайм-инструмент запуска,
# а typescript/@types почти не добавляют веса. better-sqlite3 компилируется установочным скриптом.

# ---------- Stage 2: build — все зависимости + сборка Angular ----------
FROM node:${NODE_VERSION} AS build
WORKDIR /repo
ENV CI=true
COPY package.json package-lock.json ./
COPY app/backend/package.json app/backend/package.json
COPY app/frontend/package.json app/frontend/package.json
# --ignore-scripts: в этой стадии модули только ставятся для сборки Angular,
# нативный better-sqlite3 здесь не нужен (он уже собран в deps)
RUN npm ci --ignore-scripts --no-audit --no-fund
COPY tsconfig.json ./
COPY app/ ./app/
# Собираем только фронтенд; для бэкенда компиляция не нужна — запускаем через tsx.
RUN npm run build

# ---------- Stage 3: runtime — минимальный образ ----------
FROM node:${NODE_VERSION} AS runtime
ENV NODE_ENV=production \
    PORT=3000 \
    HOST=0.0.0.0
WORKDIR /srv/app
COPY --from=deps   /repo/node_modules ./node_modules
# В npm workspaces зависимости поднимаются в корневой node_modules — его достаточно
COPY app/backend/ ./app/backend/
COPY --from=build  /repo/app/frontend/dist ./app/frontend/dist
# Данные SQLite живут в volume, чтобы переживали пересоздание контейнера
RUN mkdir -p /srv/app/app/backend/data \
 && chown -R node:node /srv/app
VOLUME ["/srv/app/app/backend/data"]
USER node
EXPOSE 3000
WORKDIR /srv/app/app/backend
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+((process.env.PORT)||3000)+'/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["npm", "run", "server:prod"]
