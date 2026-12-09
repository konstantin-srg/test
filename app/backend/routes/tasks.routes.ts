import { Router } from 'express';
import { taskRepository } from '../db/database';

export function registerTaskRoutes(router: Router): void {
  router.get('/api/tasks', (_req, res) => {
    res.json(taskRepository.list());
  });

  router.get('/api/tasks/:id', (req, res) => {
    const id = Number(req.params.id);

    if (!Number.isInteger(id) || id <= 0) {
      res.status(400).json({ error: 'Некорректный идентификатор задачи' });
      return;
    }

    const task = taskRepository.get(id);

    if (!task) {
      res.status(404).json({ error: 'Задача не найдена' });
      return;
    }

    res.json(task);
  });

  router.post('/api/tasks', (req, res) => {
    const body = req.body as { text?: unknown };
    const text = typeof body?.text === 'string' ? body.text.trim() : '';

    if (!text) {
      res.status(400).json({ error: 'Поле text обязательно и не может быть пустым' });
      return;
    }

    if (text.length > 500) {
      res.status(400).json({ error: 'Текст задачи не должен превышать 500 символов' });
      return;
    }

    res.status(201).json(taskRepository.create(text));
  });

  router.patch('/api/tasks/:id', (req, res) => {
    const id = Number(req.params.id);

    if (!Number.isInteger(id) || id <= 0) {
      res.status(400).json({ error: 'Некорректный идентификатор задачи' });
      return;
    }

    if (!taskRepository.get(id)) {
      res.status(404).json({ error: 'Задача не найдена' });
      return;
    }

    const body = req.body as { done?: unknown };

    if (typeof body?.done === 'boolean') {
      res.json(taskRepository.setDone(id, body.done));
      return;
    }

    res.json(taskRepository.toggle(id));
  });

  router.delete('/api/tasks/completed', (_req, res) => {
    const removed = taskRepository.clearCompleted();
    res.json({ removed });
  });

  router.delete('/api/tasks/:id', (req, res) => {
    const id = Number(req.params.id);

    if (!Number.isInteger(id) || id <= 0) {
      res.status(400).json({ error: 'Некорректный идентификатор задачи' });
      return;
    }

    if (!taskRepository.remove(id)) {
      res.status(404).json({ error: 'Задача не найдена' });
      return;
    }

    res.status(204).send();
  });
}
