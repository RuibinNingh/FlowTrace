"""Content identity and replay checks for revisioned private configuration."""

from copy import deepcopy

from flowtrace_server.auth.errors import ApiError
from flowtrace_server.sync.canonical import content_hash


def mutation_hash(action, identifier, command):
    return content_hash(
        {
            "action": action,
            "id": str(identifier) if identifier else None,
            "command": command.model_dump(mode="json", exclude_unset=True),
        }
    )


def replay_mutation(receipt, digest, **binding):
    if receipt.content_hash != digest or any(
        getattr(receipt, key) != value for key, value in binding.items()
    ):
        raise ApiError("idempotency_conflict", 409)
    return deepcopy(receipt.result)
