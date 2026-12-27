from uuid import UUID

from fastapi import Request
from fastapi.responses import RedirectResponse

from flowtrace_server.api.errors import error_response


class ApiError(Exception):
    def __init__(self, code: str, status: int = 403):
        self.code = code
        self.status = status


class ClosePending(ApiError):
    """Disclosed only after successful password verification."""

    def __init__(self, user):
        super().__init__("account_close_pending", 409)
        self.details = {
            "close_request_id": str(user.close_request_id),
            "due_at": user.close_due_at.isoformat(),
        }


class CategoryConflict(ApiError):
    """Only raised for an existing category in an authorized, writable book."""

    def __init__(self, category_id: UUID):
        super().__init__("import_category_conflict", 409)
        self.category_id = category_id


PEOPLE_ERRORS = {
    "account_close_pending": "账号正在等待注销，可在到期前撤销申请",
    "close_request_invalid": "这次注销申请已失效",
    "avatar_too_large": "头像太大，请裁剪后再试",
    "book_approval_required": "需要另一位成员同意",
    "book_has_members": "还有其他成员在这本账里",
    "book_invite_waiting": "邀请还在等另一位成员同意",
    "book_last_member": "账本只剩你一个人，可以清空后删除",
    "book_leaving": "正在处理退出，请稍后再试",
    "book_removal_impossible": "没有第三位成员可以审批移出",
    "leave_target_invalid": "请选择币种相同的个人账本",
    "password_incorrect": "当前密码不正确",
    "password_rate_limited": "密码尝试次数过多，请稍后再试",
    "password_unchanged": "新密码需要和当前密码不同",
    "request_closed": "申请已处理或已过期",
    "role_not_offered": "新的邀请只支持可记账成员",
}


async def api_error_handler(request: Request, exc: ApiError):
    if request.url.path.startswith("/admin") and exc.status == 401:
        return RedirectResponse("/admin/login", status_code=303)
    messages = {
        401: "登录已失效或凭据不正确",
        403: "没有执行此操作的权限",
        409: "记录状态已变化",
        422: "输入不符合业务规则",
    }
    return error_response(
        exc.status,
        exc.code,
        PEOPLE_ERRORS.get(exc.code) or messages.get(exc.status, "请求无法完成"),
        category_id=str(exc.category_id) if isinstance(exc, CategoryConflict) else None,
        close_details=exc.details if isinstance(exc, ClosePending) else None,
    )
