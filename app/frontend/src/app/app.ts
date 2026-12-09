import { Component, ElementRef, inject, viewChild } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { TodoService } from './services/todo.service';

@Component({
  selector: 'app-root',
  imports: [FormsModule],
  templateUrl: './app.html',
  styleUrl: './app.css',
})
export class App {
  protected readonly todo = inject(TodoService);
  private readonly input = viewChild<ElementRef<HTMLInputElement>>('taskInput');

  protected newTask = '';
  protected busy = false;

  protected async addTask(): Promise<void> {
    if (!this.newTask.trim()) {
      return;
    }

    this.busy = true;
    await this.todo.add(this.newTask);
    this.newTask = '';
    this.busy = false;
    this.input()?.nativeElement.focus();
  }

  protected async toggleTask(id: number): Promise<void> {
    await this.todo.toggle(id);
  }

  protected async removeTask(id: number): Promise<void> {
    await this.todo.remove(id);
  }

  protected async clearCompleted(): Promise<void> {
    await this.todo.clearCompleted();
  }
}
