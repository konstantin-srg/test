import Database from 'better-sqlite3';
import { existsSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';

export interface TaskRow {
  id: number;
  text: string;
  done: number;
  created_at: string;
}

const DB_PATH = resolve(process.env['DB_PATH'] ?? join(__dirname, '..', 'data', 'todo.sqlite'));

function ensureDirectory(filePath: string): void {
  const dir = dirname(filePath);
  if (!existsSync(dir)) {
    mkdirSync(dir, { recursive: true });
  }
}

ensureDirectory(DB_PATH);

export const db = new Database(DB_PATH);

db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');

db.exec(`
  CREATE TABLE IF NOT EXISTS tasks (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    text       TEXT    NOT NULL,
    done       INTEGER NOT NULL DEFAULT 0 CHECK (done IN (0, 1)),
    created_at TEXT    NOT NULL DEFAULT (datetime('now'))
  )
`);

db.exec(`
  CREATE INDEX IF NOT EXISTS idx_tasks_done ON tasks (done)
`);

const statements = {
  list: db.prepare<[], TaskRow>('SELECT id, text, done, created_at FROM tasks ORDER BY id'),
  get: db.prepare<[number], TaskRow>('SELECT id, text, done, created_at FROM tasks WHERE id = ?'),
  insert: db.prepare<[string]>('INSERT INTO tasks (text) VALUES (?)'),
  toggle: db.prepare<[number]>('UPDATE tasks SET done = CASE done WHEN 1 THEN 0 ELSE 1 END WHERE id = ?'),
  setDone: db.prepare<[number, number]>('UPDATE tasks SET done = ? WHERE id = ?'),
  remove: db.prepare<[number]>('DELETE FROM tasks WHERE id = ?'),
  clearCompleted: db.prepare<[]>('DELETE FROM tasks WHERE done = 1'),
  count: db.prepare<[], { count: number }>('SELECT COUNT(*) AS count FROM tasks'),
};

export function toTask(row: TaskRow) {
  return {
    id: row.id,
    text: row.text,
    done: row.done === 1,
    createdAt: row.created_at,
  };
}

export function closeDatabase(): void {
  if (db.open) {
    db.close();
  }
}

export const taskRepository = {
  list() {
    return statements.list.all().map(toTask);
  },

  get(id: number) {
    const row = statements.get.get(id);
    return row ? toTask(row) : undefined;
  },

  create(text: string) {
    const info = statements.insert.run(text);
    return this.get(Number(info.lastInsertRowid))!;
  },

  toggle(id: number) {
    statements.toggle.run(id);
    return this.get(id);
  },

  setDone(id: number, done: boolean) {
    statements.setDone.run(done ? 1 : 0, id);
    return this.get(id);
  },

  remove(id: number) {
    const info = statements.remove.run(id);
    return info.changes > 0;
  },

  clearCompleted() {
    const info = statements.clearCompleted.run();
    return info.changes;
  },

  count() {
    const row = statements.count.get();
    return row?.count ?? 0;
  },
};
