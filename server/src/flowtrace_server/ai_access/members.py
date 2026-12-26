"""Who belongs to a book: read and changed by a key, recorded, never undone."""

from collections.abc import Callable
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from flowtrace_server.ai_access.drafting import DraftError
from flowtrace_server.ai_access.reading import _book, _snapshot
from flowtrace_server.ai_access.writing import Request, writer
from flowtrace_server.auth.dependencies import Principal
from flowtrace_server.auth.models import User
from flowtrace_server.auth.service import assert_active_principal
from flowtrace_server.books.membership import create_invite, request_removal, update_membership
from flowtrace_server.books.models import BookMembership
from flowtrace_server.sync.common import run_transaction


def _members(session: Session, book_id: UUID) -> list[tuple[BookMembership, str, str | None]]:
    return list(
        session.execute(
            select(BookMembership, User.username, User.display_name)
            .join(User, User.id == BookMembership.user_id)
            .where(BookMembership.book_id == book_id, BookMembership.active.is_(True))
            .order_by(User.username)
        )
    )


def list_members(session: Session, principal: Principal, book_id: UUID) -> dict:
    def read():
        _book(session, principal, book_id)
        return {
            "book_id": str(book_id),
            "members": [
                {
                    "user_id": str(member.user_id),
                    "username": username,
                    "display_name": display_name,
                    "role": member.role,
                    "is_current_user": member.user_id == principal.user_id,
                }
                for member, username, display_name in _members(session, book_id)
            ],
        }

    return _snapshot(session, principal, read)


def _change(session, principal, tool, request_id, arguments, book_id, run: Callable) -> dict:
    """Run once in one transaction with its log. ``run`` returns the log item and extras."""
    request = Request(session, principal, tool, request_id, arguments)

    def work():
        assert_active_principal(session, principal)
        request.load()
        if request.done:
            return {}
        _book(session, principal, book_id)
        item, extra = run()
        request.log(position=0, scope_id=book_id, revision=0, after_hash=None, before=None, **item)
        request.done = {0: {"index": 0, "status": "applied", "id": str(item["entity_id"])}}
        return extra

    extra = run_transaction(session, work)
    return request.answer(request.done) | extra


def invite_member(
    session, principal, *, request_id, book_id, role: str, days: int, arguments
) -> dict:
    def run():
        token, record, waiting = create_invite(session, writer(principal), book_id, role, days)
        item = {
            "entity_type": "invite",
            "entity_id": record.id,
            "action": "create",
            "label": {"name": "", "type": role},
        }
        return item, {
            "invite_code": token,
            "role": role,
            "waiting": waiting,
            "expires_at": record.expires_at.isoformat(),
        }

    return _change(session, principal, "invite_member", request_id, arguments, book_id, run)


def _update(session, principal, tool, request_id, book_id, user_id, role, arguments) -> dict:
    def run():
        found = {
            member.user_id: (member.role, name) for member, name, _ in _members(session, book_id)
        }
        if user_id not in found:
            raise DraftError("member_not_found", 404)
        previous, username = found[user_id]
        if role is None:
            record = request_removal(session, writer(principal), book_id, user_id)
            return {
                "entity_type": "member",
                "entity_id": user_id,
                "action": "update",
                "label": {"name": username, "type": "remove_requested"},
            }, {"request_id": str(record.id), "waiting": True}
        update_membership(session, writer(principal), book_id, user_id, role)
        if previous == role:
            raise DraftError("nothing_to_change")
        return {
            "entity_type": "member",
            "entity_id": user_id,
            "action": "update" if role else "delete",
            "label": {"name": username, "type": role or previous},
        }, {}

    return _change(session, principal, tool, request_id, arguments, book_id, run)


def change_member_role(session, principal, *, request_id, book_id, user_id, role, arguments):
    return _update(
        session, principal, "change_member_role", request_id, book_id, user_id, role, arguments
    )


def remove_member(session, principal, *, request_id, book_id, user_id, arguments):
    return _update(
        session, principal, "remove_member", request_id, book_id, user_id, None, arguments
    )
