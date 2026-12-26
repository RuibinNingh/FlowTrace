from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import Field, model_validator

from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.sync.responses import Attribution


class PersonMutation(StrictModel):
    operation_id: UUID


class PersonCreate(PersonMutation):
    id: UUID
    name: str = Field(max_length=160)
    linked_user_id: UUID | None = None


class PersonPatch(PersonMutation):
    name: str | None = Field(default=None, max_length=160)
    archived: bool | None = None
    linked_user_id: UUID | None = None

    @model_validator(mode="after")
    def has_changes(self):
        changed = self.model_fields_set - {"operation_id"}
        if (
            not changed
            or ("name" in changed and self.name is None)
            or ("archived" in changed and self.archived is None)
        ):
            raise ValueError("person_update_invalid")
        return self


class PersonInfo(StrictModel):
    id: UUID
    name: str
    linked_user_id: UUID | None
    archived_at: datetime | None
    created_at: datetime
    revision: str


class PersonList(StrictModel):
    revision: str
    persons: list[PersonInfo]
    operation_id: UUID | None = Field(default=None, exclude_if=lambda value: value is None)


class BookMemberInfo(StrictModel):
    user_id: UUID
    name: str | None
    username: str | None = None
    avatar_version: str | None = None
    state: Literal["in", "left", "closed"]
    can_edit: bool
    open_edits: bool
    proxy_consent: Literal["none", "on", "off"]
    proxy_until: datetime | None


class BookPerson(StrictModel):
    id: UUID
    name: str
    of_user_id: UUID


class BookRequestInfo(StrictModel):
    id: UUID
    kind: Literal["invite", "remove"]
    invite_id: UUID | None = None
    subject_user_id: UUID | None = None
    created_by: UUID
    expires_at: datetime


class DepartureInfo(StrictModel):
    id: UUID
    user_id: UUID
    state: Literal["running", "done"]
    bill_count: int
    finished_at: datetime | None


class BookPeople(StrictModel):
    book_id: UUID
    members: list[BookMemberInfo]
    persons: list[BookPerson]
    requests: list[BookRequestInfo]
    departures: list[DepartureInfo]


class PeopleResult(StrictModel):
    version: str
    changed: bool
    persons_revision: str | None = Field(default=None, exclude_if=lambda value: value is None)
    books: list[BookPeople] | None = Field(default=None, exclude_if=lambda value: value is None)


class AttributionItem(StrictModel):
    bill_id: UUID
    revision: str
    attribution: Attribution


class AttributionPage(StrictModel):
    items: list[AttributionItem]
    next: UUID | None


class BookSettings(StrictModel):
    open_edits: bool | None = None
    proxy: bool | None = None

    @model_validator(mode="after")
    def settings_present(self):
        if not self.model_fields_set or any(
            getattr(self, field) is None for field in self.model_fields_set
        ):
            raise ValueError("settings_required")
        return self
