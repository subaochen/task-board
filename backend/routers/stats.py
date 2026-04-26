from typing import Annotated

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from backend.database import get_db
from backend.models import Priority, Project, Task

router = APIRouter(prefix="/stats", tags=["stats"])

DB = Annotated[Session, Depends(get_db)]


class ProjectStats(BaseModel):
    project_id: int
    project_name: str
    total_tasks: int
    by_status: dict[str, int]
    by_priority: dict[str, int]


class GlobalStats(BaseModel):
    total_tasks: int
    by_status: dict[str, int]
    by_priority: dict[str, int]


class StatsResponse(BaseModel):
    projects: list[ProjectStats]
    global_stats: GlobalStats


@router.get("/projects", response_model=StatsResponse)
def get_project_stats(db: DB) -> StatsResponse:
    all_projects = db.scalars(select(Project)).all()

    project_stats = []
    global_by_status: dict[str, int] = {}
    global_by_priority: dict[str, int] = {}
    global_total = 0

    for project in all_projects:
        total = db.scalar(
            select(func.count(Task.id)).where(Task.project_id == project.id)
        ) or 0

        status_rows = db.execute(
            select(Task.status, func.count(Task.id))
            .where(Task.project_id == project.id)
            .group_by(Task.status)
        ).all()
        by_status = {status: count for status, count in status_rows}

        priority_rows = db.execute(
            select(Task.priority, func.count(Task.id))
            .where(Task.project_id == project.id)
            .group_by(Task.priority)
        ).all()
        by_priority = {p.value if isinstance(p, Priority) else p: count for p, count in priority_rows}

        project_stats.append(
            ProjectStats(
                project_id=project.id,
                project_name=project.name,
                total_tasks=total,
                by_status=by_status,
                by_priority=by_priority,
            )
        )

        global_total += total
        for status, count in by_status.items():
            global_by_status[status] = global_by_status.get(status, 0) + count
        for priority, count in by_priority.items():
            global_by_priority[priority] = global_by_priority.get(priority, 0) + count

    return StatsResponse(
        projects=project_stats,
        global_stats=GlobalStats(
            total_tasks=global_total,
            by_status=global_by_status,
            by_priority=global_by_priority,
        ),
    )
