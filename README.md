# Task Board

Kanban-style task board for team development flow control. Backend runs on `localhost:33333`, data persisted in SQLite.

## Quick Start

```bash
# Install dependencies
uv sync  # or: pip install -e ".[dev]"

# Run the server
python -m uvicorn backend.main:app --host 127.0.0.1 --port 33333

# Open http://127.0.0.1:33333 in your browser
# API docs at http://127.0.0.1:33333/api/docs
```

## Systemd Service (User Level)

```bash
# Copy and configure service
TASK_BOARD_PATH="/home/subaochen/git/task-board"
sed "s|TASK_BOARD_PATH|$TASK_BOARD_PATH|g" task-board.service > task-board.service.local
cp task-board.service.local ~/.config/systemd/user/task-board.service
chmod +x "$TASK_BOARD_PATH/task-board-serve"

# Reload and start
systemctl --user daemon-reload
systemctl --user enable --now task-board.service

# Check status
systemctl --user status task-board.service
journalctl --user -u task-board.service -f
```

## API Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET    | `/api/v1/projects` | List projects (`?search=name`) |
| POST   | `/api/v1/projects` | Create project (auto-creates default statuses) |
| GET    | `/api/v1/projects/:id` | Get project |
| PATCH  | `/api/v1/projects/:id` | Update project |
| DELETE | `/api/v1/projects/:id` | Delete project (CASCADE statuses + tasks) |
| GET    | `/api/v1/projects/:id/statuses` | List statuses for project |
| POST   | `/api/v1/projects/:id/statuses` | Add status definition |
| PATCH  | `/api/v1/projects/:id/statuses/:sid` | Update status |
| DELETE | `/api/v1/projects/:id/statuses/:sid` | Delete status |
| GET    | `/api/v1/tasks` | List tasks (`?project_id=&status=&priority=&assignee=`) |
| POST   | `/api/v1/tasks` | Create task |
| GET    | `/api/v1/tasks/:id` | Get task |
| PATCH  | `/api/v1/tasks/:id` | Update task |
| PUT    | `/api/v1/tasks/:id/status` | Change status |
| DELETE | `/api/v1/tasks/:id` | Delete task |
| GET    | `/api/health` | Health check |

## Status Definitions

Each project has its own status definitions stored in `status_definitions` table. Creating a project automatically generates four default statuses:

1. **待开发** (To Do)
2. **开发中** (In Progress)
3. **待审核** (In Review)
4. **已完成** (Done)

Use the `/api/v1/projects/:id/statuses` endpoints to customize (add, rename, reorder, delete) statuses per project. Kanban columns are rendered dynamically based on these definitions.

## Testing

```bash
pytest tests/
```
