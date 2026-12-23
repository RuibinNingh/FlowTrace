"""What an AI key may be allowed to do. Rules: contracts/ai-keys-v1.md."""

BILLS_READ = "bills.read"
ASSETS_READ = "assets.read"
BILLS_WRITE = "bills.write"
CATALOG_WRITE = "catalog.write"
DELETE = "delete"
ASSETS_WRITE = "assets.write"
BOOKS_MANAGE = "books.manage"
MEMBERS_MANAGE = "members.manage"
DATA_TRANSFER = "data.transfer"

# In display order.
ALL_PERMISSIONS = (
    BILLS_READ,
    ASSETS_READ,
    BILLS_WRITE,
    CATALOG_WRITE,
    DELETE,
    ASSETS_WRITE,
    BOOKS_MANAGE,
    MEMBERS_MANAGE,
    DATA_TRANSFER,
)

# The rest stay closed until their tools and permission matrix are complete.
AVAILABLE_PERMISSIONS = (
    BILLS_READ,
    ASSETS_READ,
    BILLS_WRITE,
    CATALOG_WRITE,
    DELETE,
    ASSETS_WRITE,
    BOOKS_MANAGE,
)


def is_coherent(permissions: frozenset[str]) -> bool:
    """Reject combinations whose tools could not work at all."""
    return (
        BILLS_READ in permissions
        and (ASSETS_WRITE not in permissions or ASSETS_READ in permissions)
        and (
            DELETE not in permissions
            or not permissions.isdisjoint({BILLS_WRITE, CATALOG_WRITE, ASSETS_WRITE})
        )
    )


def is_full_access(permissions: frozenset[str], all_books: bool) -> bool:
    return all_books and permissions == frozenset(ALL_PERMISSIONS)
