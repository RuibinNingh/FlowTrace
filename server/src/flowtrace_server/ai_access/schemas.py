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
]


class AiKeyInput(StrictModel):
    name: str = Field(min_length=1, max_length=60)
    permissions: list[Permission] = Field(min_length=1, max_length=9)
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
