"""FlowTrace release signing. The private key never leaves the publishing PC."""

import base64
import json
import os
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

PUBLIC_KEY = (
    Path(__file__).resolve().parents[2] / "apps/flowtrace/assets/updates/ed25519.pub"
)


def key_path() -> Path:
    return Path(os.environ["LOCALAPPDATA"]) / "FlowTraceRelease" / "updates-v1.dpapi"


def initialize() -> None:
    """One-time bootstrap only. Never rotate a deployed trust anchor implicitly."""
    import win32crypt

    path = key_path()
    if path.exists() or PUBLIC_KEY.exists():
        raise FileExistsError("A signing identity already exists. Do not replace it.")
    key = Ed25519PrivateKey.generate()
    protected = win32crypt.CryptProtectData(
        key.private_bytes_raw(), "FlowTrace updates v1", None, None, None, 1
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as output:
        output.write(protected)
    PUBLIC_KEY.parent.mkdir(parents=True, exist_ok=True)
    with PUBLIC_KEY.open("x", encoding="ascii", newline="\n") as output:
        output.write(
            base64.b64encode(key.public_key().public_bytes_raw()).decode() + "\n"
        )


def load_key() -> Ed25519PrivateKey:
    import win32crypt

    _, secret = win32crypt.CryptUnprotectData(
        key_path().read_bytes(), None, None, None, 1
    )
    key = Ed25519PrivateKey.from_private_bytes(secret)
    if key.public_key().public_bytes_raw() != base64.b64decode(
        PUBLIC_KEY.read_bytes().strip(), validate=True
    ):
        raise ValueError("The signing identity does not match this client.")
    return key


def envelope(release: dict, key: Ed25519PrivateKey) -> bytes:
    # Sign exact UTF-8 bytes. Clients do not have to recreate JSON serialization.
    payload = json.dumps(
        release, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    )
    signature = base64.b64encode(key.sign(payload.encode("utf-8"))).decode()
    return (
        json.dumps({"payload": payload, "signature": signature}, ensure_ascii=False)
        + "\n"
    ).encode()


if __name__ == "__main__":
    initialize()
    load_key()
    print("New update verification key:", PUBLIC_KEY)
