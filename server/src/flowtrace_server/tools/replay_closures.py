"""Close accounts again after an older backup brought them back."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import lock_admin_control, protect_management_identity
from flowtrace_server.auth.models import User
from flowtrace_server.books.departures import queue_departure
from flowtrace_server.config import Settings
from flowtrace_server.jobs.models import BackgroundJob
from flowtrace_server.people.closing import (
    begin_close,
    cancelled_register,
    closed_register,
    queue_grace,
    withdraw_request,
)
from flowtrace_server.people.models import BookDeparture
from flowtrace_server.persistence.database import build_engine, check_database
from flowtrace_server.persistence.models import ServerState
from flowtrace_server.sync.common import lock_scopes


def replay_closures(engine, data_directory) -> int:
    """Queue every listed account that is open again, and any that stopped halfway."""
    listed = set(closed_register(data_directory))
    cancelled = set(cancelled_register(data_directory))
    with Session(engine) as session, session.begin():
        epoch = session.scalar(select(ServerState.sync_epoch).with_for_update(read=True))
        lock_admin_control(session)
        users = session.scalars(
            select(User)
            .where(User.closed_at.is_(None), User.id.in_(listed) | User.closing_at.is_not(None))
            .order_by(User.id)
            .with_for_update()
        ).all()
        queued = []
        waiting = 0
        for user in users:
            if user.id not in listed and user.close_request_id in cancelled:
                withdraw_request(session, user)
                continue
            if session.scalar(
                select(BackgroundJob.id)
                .where(
                    BackgroundJob.owner_user_id == user.id,
                    BackgroundJob.kind == "account_close",
                    BackgroundJob.sync_epoch == epoch,
                    BackgroundJob.status.in_(("pending", "running", "retry_wait")),
                )
                .limit(1)
            ):
                continue
            if user.id not in listed and user.close_request_id is not None:
                queue_grace(session, user)
                waiting += 1
                continue
            protect_management_identity(session, user.id, frozenset(), False)
            # Queued work of a disabled account would be cancelled.
            user.enabled = True
            begin_close(session, user)
            queued.append(user.id)
        # A dump can capture the hand-off between closing and leaving. Recreate only
        # the outstanding departure for these users, never run an old job directly.
        if queued:
            departures = session.scalars(
                select(BookDeparture).where(
                    BookDeparture.user_id.in_(queued),
                    BookDeparture.state == "running",
                )
            ).all()
            if departures:
                lock_scopes(session, {row.book_id for row in departures})
                for row in departures:
                    if not session.scalar(
                        select(BackgroundJob.id)
                        .where(
                            BackgroundJob.kind == "book_leave",
                            BackgroundJob.sync_epoch == epoch,
                            BackgroundJob.scope_id == row.book_id,
                            BackgroundJob.payload["departure_id"].astext == str(row.id),
                        )
                        .limit(1)
                    ):
                        queue_departure(session, row, restored_epoch=epoch)
        return len(queued) + waiting


def main() -> None:
    settings = Settings()
    engine = build_engine(settings)
    try:
        check_database(engine)
        count = replay_closures(engine, settings.data_directory)
        print(f"closures_queued={count}")
    except Exception:
        raise SystemExit("closure_replay_failed") from None
    finally:
        if engine is not None:
            engine.dispose()


if __name__ == "__main__":
    main()
