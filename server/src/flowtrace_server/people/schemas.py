from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import AfterValidator, Field, model_validator

from flowtrace_server.api.schemas import StrictModel
from flowtrace_server.sync.responses import Attribution
from flowtrace_server.sync.schemas import PositiveMoney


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
    # Who it is, and until when an unused link stays open. Only the owner sees either.
    linked_name: str | None = None
    link_expires_at: datetime | None = None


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


Direction = Literal["they_helped", "i_helped"]


def _said(value):
    if value is None or not value.strip() or any(ord(char) < 32 for char in value):
        raise ValueError("text_invalid")
    return value.strip()


What = Annotated[str, Field(max_length=200), AfterValidator(_said)]


class FavorCreate(PersonMutation):
    id: UUID
    person_id: UUID
    direction: Direction
    what: What
    day: date
    amount: PositiveMoney | None = None
    bill_id: UUID | None = None


class FavorPatch(PersonMutation):
    direction: Direction | None = None
    what: What | None = None
    day: date | None = None
    amount: PositiveMoney | None = None
    bill_id: UUID | None = None

    @model_validator(mode="after")
    def has_changes(self):
        changed = self.model_fields_set - {"operation_id"}
        if not changed or any(
            getattr(self, field) is None for field in changed & {"direction", "what", "day"}
        ):
            raise ValueError("favor_update_invalid")
        return self


class FavorInfo(StrictModel):
    """A deleted one keeps only its identity, so other devices can drop theirs."""

    id: UUID
    revision: str
    deleted: bool
    person_id: UUID
    direction: Direction | None = None
    what: str | None = None
    day: date | None = None
    amount: PositiveMoney | None = None
    bill_id: UUID | None = None


class FavorResult(StrictModel):
    operation_id: UUID
    revision: str
    favor: FavorInfo


class FavorPage(StrictModel):
    revision: str
    items: list[FavorInfo]
    next: str | None


class PersonLinkIssued(StrictModel):
    token: str
    expires_at: datetime


class PersonLinkToken(StrictModel):
    token: str = Field(min_length=20, max_length=128)


class PersonLinkPreview(StrictModel):
    name: str
    avatar: str | None
    expires_at: datetime


class KnownBy(StrictModel):
    id: UUID
    name: str
    since: datetime


class KnownByList(StrictModel):
    items: list[KnownBy]
