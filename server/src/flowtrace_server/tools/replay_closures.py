"""Close accounts again after an older backup brought them back."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.admin.service import lock_admin_control
from flowtrace_server.auth.models import User
from flowtrace_server.config import Settings
from flowtrace_server.people.closing import begin_close, closed_register
from flowtrace_server.persistence.database import build_engine, check_database


def replay_closures(engine, data_directory) -> int:
    """Queue every listed account that is open again, and any that stopped halfway."""
    listed = closed_register(data_directory)
    with Session(engine) as session, session.begin():
        lock_admin_control(session)
        users = session.scalars(
            select(User)
            .where(User.closed_at.is_(None), User.id.in_(listed) | User.closing_at.is_not(None))
            .order_by(User.id)
            .with_for_update()
        ).all()
        for user in users:
            # Queued work of a disabled account would be cancelled.
            user.enabled = True
            begin_close(session, user)
        return len(users)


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
