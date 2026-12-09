import cors from 'cors';
import express, { type NextFunction, type Request, type Response } from 'express';
import { existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { closeDatabase } from './db/database';
import { registerTaskRoutes } from './routes/tasks.routes';

const PORT = Number(process.env['PORT'] ?? 3000);
const HOST = process.env['HOST'] ?? 'localhost';

const app = express();

app.use(cors());
app.use(express.json());

registerTaskRoutes(app);

app.get('/api/health', (_req, res) => {
  res.json({ status: 'ok', uptime: process.uptime() });
});

app.use('/api', (_req, res) => {
  res.status(404).json({ error: 'Эндпоинт не найден' });
});

const browserDist = resolve(__dirname, '..', 'frontend', 'dist', 'todo-app', 'browser');

if (existsSync(browserDist)) {
  app.use(express.static(browserDist));
  app.get(/.*/, (_req, res) => {
    res.sendFile(join(browserDist, 'index.html'));
  });
}

app.use((err: Error, _req: Request, res: Response, _next: NextFunction) => {
  console.error('[server] Необработанная ошибка:', err);
  res.status(500).json({ error: 'Внутренняя ошибка сервера' });
});

const server = app.listen(PORT, HOST, () => {
  console.log(`[server] API готов: http://${HOST}:${PORT}/api/tasks`);
});

function shutdown(signal: string): void {
  console.log(`[server] Получен ${signal}, останавливаюсь...`);
  server.close(() => {
    closeDatabase();
    process.exit(0);
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
