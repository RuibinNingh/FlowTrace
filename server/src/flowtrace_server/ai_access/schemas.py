from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import Field, field_validator

from flowtrace_server.api.schemas import StrictModel

Permission = Literal[
    "bills.read",
    "assets.read",
    "bills.write",
    "catalog.write",
    "delete",
    "assets.write",
    "books.manage",
    "members.manage",
    "data.transfer",
    "favors.read",
]


class AiKeyInput(StrictModel):
    name: str = Field(min_length=1, max_length=60)
    permissions: list[Permission] = Field(min_length=1, max_length=10)
    all_books: bool = False
    book_ids: list[UUID] = Field(default=[], max_length=100)
    days: Literal[30, 90, 365] = 90
    # Required only for a key that can do everything in every book.
    password: str | None = Field(default=None, min_length=1, max_length=256)

    @field_validator("name")
    @classmethod
    def valid_name(cls, value: str) -> str:
        value = value.strip()
        if not value or any(ord(char) < 32 or ord(char) == 127 for char in value):
            raise ValueError("text_invalid")
        return value


class AiKeyInfo(StrictModel):
    id: UUID
    name: str
    hint: str = Field(description="密钥的最后四位，用来辨认是哪一把")
    permissions: list[Permission]
    all_books: bool
    book_ids: list[UUID]
    status: Literal["active", "expired", "revoked"]
    created_at: datetime
    expires_at: datetime
    last_used_at: datetime | None


class AiKeyList(StrictModel):
    items: list[AiKeyInfo]
    available_permissions: list[Permission]


class AiKeyCreated(StrictModel):
    key: str = Field(description="只在这次返回，服务器不保存明文")
    item: AiKeyInfo


class AiChangeLabel(StrictModel):
    name: str = Field(description="名称；账单为备注的第一行，导入为来源，可能为空")
    date: str | None = None
    type: str | None = Field(default=None, description="账单为类型，成员和邀请为角色")
    count: int | None = Field(default=None, description="导入或导出的账单数")
    amount: str | None = None
    currency: str | None = None


class AiChangeItemInfo(StrictModel):
    index: int
    type: Literal[
        "bill",
        "category",
        "tag",
        "budget",
        "account",
        "book",
        "rate",
        "import",
        "export",
        "member",
        "invite",
    ]
    action: Literal["create", "update", "delete"]
    id: UUID
    book_id: UUID | None = Field(description="私人账户和汇率不属于任何账本，为空")
    label: AiChangeLabel
    undone: bool


class AiChangeInfo(StrictModel):
    id: UUID
    key_id: UUID
    key_name: str
    tool: str
    created_at: datetime
    undo_until: datetime
    can_undo: bool = Field(description="成员变更、邀请和导出始终不能撤销")
    item_count: int
    undone_count: int
    items: list[AiChangeItemInfo]


class AiChangeList(StrictModel):
    changes: list[AiChangeInfo] = Field(description="每条最多带前 5 项，全部内容见详情")
    next_offset: int | None


class AiUndoError(StrictModel):
    code: str
    message: str


class AiUndoItem(StrictModel):
    index: int
    status: Literal["undone", "skipped"]
    error: AiUndoError | None = None
    lost_images: int = Field(default=0, description="已被清理、无法找回的图片数量")


class AiUndoResult(StrictModel):
    change_id: UUID
    undone: bool = Field(description="全部撤销时为 true")
    results: list[AiUndoItem]
