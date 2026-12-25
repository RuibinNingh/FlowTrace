"""On-disk and signed wire format shared by the publishing PC and Linux host."""

import base64
import hashlib
import json
import re
import stat
import zipfile
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

ORIGIN = "https://home.ruibin-ningh.top:18473"
KEY_NAME = "assets/updates/ed25519.pub"
VERSION = re.compile(
    r"(?:0|[1-9][0-9]{0,4})(?:\.(?:0|[1-9][0-9]{0,4})){2}\+[1-9][0-9]{0,8}"
)
DIGEST = re.compile("[0-9a-f]{64}")


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def version_tuple(version):
    require(VERSION.fullmatch(version), "Invalid version")
    return tuple(map(int, version.replace("+", ".").split(".")))


def require_newer(version, previous):
    new, old = version_tuple(version), version_tuple(previous)
    require(
        new[3] > old[3] and new[:3] >= old[:3],
        "Version must advance the build without a downgrade",
    )


def names(version):
    version_tuple(version)
    base = "FlowTrace-" + version.replace("+", "-")
    return {
        "windows": base + "-windows-x64.zip",
        "android": base + "-android.apk",
        "web": base + "-web.zip",
    }


def artifacts(release):
    """Every signed file. Releases before 0.2.1 have no Windows installer."""
    files = names(release["version"])
    if "windows_setup" in release:
        files["windows_setup"] = setup_name(release["version"])
    return files


def setup_name(version):
    return names(version)["windows"].removesuffix(".zip") + "-setup.exe"


def metadata(path: Path):
    with path.open("rb") as source:
        return {
            "bytes": path.stat().st_size,
            "sha256": hashlib.file_digest(source, "sha256").hexdigest(),
        }


def verified(data, public):
    require(len(data) <= 16384, "Manifest too large")
    envelope = json.loads(data)
    payload = envelope["payload"].encode("utf-8")
    Ed25519PublicKey.from_public_bytes(
        base64.b64decode(public.strip(), validate=True)
    ).verify(base64.b64decode(envelope["signature"], validate=True), payload)
    release = json.loads(payload)
    require(
        release["schema"] == 1 and release["product"] == "FlowTrace", "Unknown release"
    )
    require(re.fullmatch("[0-9a-f]{40}", release["source"]), "Missing source revision")
    require(
        0 < len(release["notes"].strip().encode("utf-16-le")) <= 1200,
        "Missing or oversized release notes",
    )
    require(DIGEST.fullmatch(release["web_id"]), "Missing Web identity")
    for platform in artifacts(release):
        item = release[platform]
        require(
            type(item["bytes"]) is int and 0 < item["bytes"] <= 512 * 1024 * 1024,
            "Invalid size",
        )
        require(DIGEST.fullmatch(item["sha256"]), "Invalid digest")
    return release


def check_web(package, release, public):
    """Validate exact sealed file inventory before extracting to a new directory."""
    with zipfile.ZipFile(package) as archive:
        entries = archive.infolist()
        require(
            len(entries) <= 4096 and sum(i.file_size for i in entries) <= 1024**3,
            "Unexpected Web size",
        )
        for entry in entries:
            name = entry.filename
            require(
                not entry.is_dir() and not stat.S_ISLNK(entry.external_attr >> 16),
                "Invalid Web entry",
            )
            require(
                not any(c in name for c in "\\:%?#")
                and all(p and not p.startswith(".") for p in name.split("/")),
                "Unsafe Web path",
            )
            require(
                name.split("/")[0] not in {"api", "admin", "downloads", "health"},
                "Reserved Web path",
            )
        manifest = json.loads(archive.read("flowtrace-release.json"))
        require(manifest["release_id"] == release["web_id"], "Web release mismatch")
        require(
            {
                "index.html",
                "main.dart.js",
                "flutter_bootstrap.js",
                "flowtrace_shell.js",
                "sqlite3.wasm",
                "drift_worker.js",
                "version.json",
                "assets/" + KEY_NAME,
            }
            <= manifest["resources"].keys(),
            "Incomplete Web runtime",
        )
        expected = set(manifest["resources"]) | {
            "flowtrace-release.json",
            "flutter_service_worker.js",
        }
        require(
            len(entries) == len(expected) and set(archive.namelist()) == expected,
            "Unexpected Web files",
        )
        for name, meta in manifest["resources"].items():
            content = archive.read(name)
            require(
                len(content) == meta["bytes"]
                and hashlib.sha256(content).hexdigest() == meta["sha256"],
                f"Invalid Web resource {name}",
            )
        version = json.loads(archive.read("version.json"))
        require(
            f"{version['version']}+{version['build_number']}" == release["version"],
            "Web version mismatch",
        )
        require(
            release["web_id"].encode() in archive.read("flutter_service_worker.js"),
            "Incorrect worker",
        )
        require(
            release["version"].encode() in archive.read("flowtrace_shell.js"),
            "Incorrect shell",
        )
        require(
            archive.read("assets/" + KEY_NAME).strip() == public.strip(),
            "Web key mismatch",
        )
        return manifest


def check_windows(path, version, public):
    # Windows PowerShell Compress-Archive stores backslashes. zipfile normalizes
    # them only on Windows. Always read via the original, unambiguous ZipInfo.
    with zipfile.ZipFile(path) as package:
        entries = {}
        seen = set()
        remaining = 1024**3
        require(len(package.infolist()) <= 4096, "Too many Windows entries")
        for item in package.infolist():
            name = item.orig_filename.replace("\\", "/")
            parts = name.removesuffix("/").split("/")
            require(
                parts[0] == "FlowTrace"
                and len(parts) >= 2
                and all(
                    p
                    and p not in {".", ".."}
                    and not p.endswith((".", " "))
                    and not re.search(r'[<>:"|?*\x00-\x1f]', p)
                    for p in parts
                )
                and not stat.S_ISLNK(item.external_attr >> 16),
                "Unsafe Windows path",
            )
            key = name.rstrip("/").casefold()
            require(key not in seen, "Duplicate Windows path")
            seen.add(key)
            remaining -= item.file_size
            require(remaining >= 0, "Windows bundle too large")
            if not name.endswith("/"):
                entries[name[len("FlowTrace/") :]] = item
            else:
                require(item.file_size == 0, "Invalid Windows directory")
        require("release-manifest.json" in entries, "Missing Windows inventory")
        manifest = json.loads(
            package.read(entries.pop("release-manifest.json")).decode("utf-8-sig")
        )
        require(
            manifest["version"] == version
            and manifest["product"] == "FlowTrace"
            and manifest["platform"] == "windows-x64"
            and manifest["build_profile"] == "production"
            and manifest["qa"] is False
            and manifest["data_in_package"] is False,
            "Invalid Windows build",
        )
        require(
            package.read(entries["data/flutter_assets/" + KEY_NAME]).strip()
            == public.strip(),
            "Windows key mismatch",
        )
        require(
            {
                "flowtrace.exe",
                "FlowTrace.Update.exe",
                "flutter_windows.dll",
                "data/app.so",
                "data/icudtl.dat",
            }
            <= entries.keys(),
            "Missing Windows runtime or updater",
        )
        for meta in manifest["files"]:
            relative = meta["path"].replace("\\", "/")
            require(relative in entries, "Missing or duplicate Windows file")
            info = entries.pop(relative)
            with package.open(info) as stream:
                require(
                    info.file_size == meta["bytes"]
                    and hashlib.file_digest(stream, "sha256").hexdigest()
                    == meta["sha256"],
                    f"Invalid Windows file: {relative}",
                )
        require(not entries, "Unexpected Windows files")


def check_folder(folder: Path, public: bytes):
    release = verified((folder / "latest.json").read_bytes(), public)
    files = artifacts(release)
    for platform, name in files.items():
        require(
            metadata(folder / name) == release[platform], f"Invalid {platform} artifact"
        )
    check_windows(folder / files["windows"], release["version"], public)
    if "windows_setup" in files:
        setup = (folder / files["windows_setup"]).read_bytes()
        require(
            setup[:2] == b"MZ" and (folder / files["windows"]).read_bytes() in setup,
            "Installer does not contain this Windows package",
        )
    with zipfile.ZipFile(folder / files["android"]) as package:
        require(
            package.read("assets/flutter_assets/" + KEY_NAME).strip() == public.strip(),
            "Android key mismatch",
        )
        require(package.testzip() is None, "Damaged APK")
    check_web(folder / files["web"], release, public)
    return release


def downloads(release):
    """The files offered to people, without the Web package."""
    return {p: name for p, name in artifacts(release).items() if p != "web"}


def checksums(release, files):
    return "".join(f"{release[p]['sha256']}  {name}\n" for p, name in files.items())
