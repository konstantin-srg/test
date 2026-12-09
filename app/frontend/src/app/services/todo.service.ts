import { HttpClient } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { Observable, firstValueFrom } from 'rxjs';
import { Task } from '../models/task.model';

@Injectable({ providedIn: 'root' })
export class TodoService {
  private readonly http = inject(HttpClient);

  private readonly tasks = signal<Task[]>([]);
  private readonly loading = signal(true);
  private readonly error = signal<string | null>(null);

  readonly all = this.tasks.asReadonly();
  readonly isLoading = this.loading.asReadonly();
  readonly errorMessage = this.error.asReadonly();
  readonly remaining = computed(() => this.tasks().filter((task) => !task.done).length);
  readonly completed = computed(() => this.tasks().filter((task) => task.done).length);
  readonly isEmpty = computed(() => this.tasks().length === 0);

  constructor() {
    void this.refresh();
  }

  async refresh(): Promise<void> {
    this.loading.set(true);
    this.error.set(null);

    try {
      const tasks = await firstValueFrom(this.http.get<Task[]>('/api/tasks'));
      this.tasks.set(tasks);
    } catch {
      this.error.set('Не удалось загрузить задачи. Проверьте, запущен ли сервер.');
    } finally {
      this.loading.set(false);
    }
  }

  async add(text: string): Promise<void> {
    const trimmed = text.trim();
    if (!trimmed) {
      return;
    }

    await this.request(() => this.http.post<Task>('/api/tasks', { text: trimmed }), (task) =>
      this.tasks.update((tasks) => [...tasks, task]),
    );
  }

  async toggle(id: number): Promise<void> {
    await this.request(() => this.http.patch<Task>(`/api/tasks/${id}`, {}), (task) =>
      this.tasks.update((tasks) => tasks.map((item) => (item.id === task.id ? task : item))),
    );
  }

  async remove(id: number): Promise<void> {
    await this.request(
      () => this.http.delete<void>(`/api/tasks/${id}`),
      () => this.tasks.update((tasks) => tasks.filter((task) => task.id !== id)),
    );
  }

  async clearCompleted(): Promise<void> {
    await this.request(() => this.http.delete<{ removed: number }>('/api/tasks/completed'), () =>
      this.tasks.update((tasks) => tasks.filter((task) => !task.done)),
    );
  }

  private async request<T>(call: () => Observable<T>, apply: (result: T) => void): Promise<void> {
    this.error.set(null);

    try {
      const result = await firstValueFrom(call());
      apply(result);
    } catch {
      this.error.set('Не удалось выполнить запрос. Проверьте подключение к серверу.');
    }
  }
}
