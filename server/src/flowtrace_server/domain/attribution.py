"""Permission and attribution rules shared by the app's write and read services."""

from dataclasses import dataclass
from datetime import datetime
from uuid import UUID

NOTE_FIELDS = frozenset({"note", "category_id", "tag_ids", "attachment_ids"})
PAYER_BILL_TYPES = frozenset({"expense", "income", "refund", "reimbursement"})


@dataclass(frozen=True)
class BillRights:
    money: set[UUID] | None
    notes: set[UUID] | None

    def permits(self, user_id: UUID, part: str) -> bool:
        eligible = self.money if part == "money" else self.notes
        return eligible is None or user_id in eligible


def allowed(
    *,
    private_owners: set[UUID],
    payer: UUID | None,
    payer_confirmed: bool,
    recorded_by: UUID | None,
    members: dict[UUID, bool],
    single_member: bool = False,
) -> BillRights:
    if private_owners:
        return BillRights(
            private_owners.intersection(members),
            (private_owners | {recorded_by}).intersection(members),
        )
    if single_member:
        return BillRights(None, None)
    notes = {payer, recorded_by}.intersection(members)
    money = {payer}.intersection(members) if payer is not None and payer_confirmed else notes
    if any(members[identifier] for identifier in money):
        return BillRights(None, None)
    return BillRights(money or None, notes or None)


def counts_for_payer(
    confirmed: bool,
    consent: str,
    cutoff: datetime | None,
    payer_set_at: datetime | None,
) -> bool:
    return (
        confirmed
        or consent == "on"
        or (
            consent == "off"
            and cutoff is not None
            and payer_set_at is not None
            and payer_set_at <= cutoff
        )
    )
