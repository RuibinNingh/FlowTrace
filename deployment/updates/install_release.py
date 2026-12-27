"""Run from the private incoming directory on the FlowTrace Linux server."""

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile
from datetime import datetime
from pathlib import Path
from urllib.request import ProxyHandler, build_opener

from release_format import (
    ORIGIN,
    check_folder,
    checksums,
    downloads as public_downloads,
    metadata,
    names,
    require,
    require_newer,
    verified,
)

PROJECT = Path("/root/workspace/apps/flowtrace")
ROOT = Path("/www/wwwroot/flowtrace")
CONTROL = Path(__file__).resolve().parent
DELIVERY = PROJECT / "delivery-manifest.json"
LINK = ROOT / "current"
BACKEND = Path("/opt/flowtrace/current")
LATEST = ROOT / "downloads/latest.json"
BACKUPS = Path("/root/workspace/backups")


def encode(value):
    return (json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode()


def atomic(path, data, mode):
    tmp = path.with_name("." + path.name + "-" + CONTROL.name)
    with tmp.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    tmp.chmod(mode)
    os.replace(tmp, path)


def point(at, expected):
    require(
        LINK.is_symlink() and LINK.resolve(strict=True) == expected,
        "Web baseline moved",
    )
    next_link = ROOT / (".next-" + CONTROL.name)
    next_link.symlink_to(at)
    os.replace(next_link, LINK)


def backup_invocation():
    return subprocess.check_output(
        [
            "systemctl",
            "show",
            "flowtrace-backup.service",
            "-p",
            "InvocationID",
            "--value",
        ],
        text=True,
        timeout=15,
    ).strip()


def check_backend(expected_head):
    subprocess.run(
        ["systemctl", "is-active", "--quiet", "flowtrace-api.service"],
        check=True,
        timeout=15,
    )
    subprocess.run(
        ["systemctl", "is-active", "--quiet", "flowtrace-worker.service"],
        check=True,
        timeout=15,
    )
    head = subprocess.check_output(
        [
            "runuser",
            "-u",
            "postgres",
            "--",
            "psql",
            "-XAtq",
            "-d",
            "flowtrace_prod",
            "-c",
            "SELECT version_num FROM alembic_version",
        ],
        text=True,
        cwd="/",
        timeout=15,
    ).strip()
    require(
        head and head == expected_head, "Database head differs from production metadata"
    )


def backup_database():
    prior = backup_invocation()
    subprocess.run(
        ["systemctl", "start", "flowtrace-backup.service"], timeout=360, check=True
    )
    run = backup_invocation()
    require(run != prior and re.fullmatch(r"[0-9a-f]{32}", run), "No fresh backup run")
    journal = subprocess.check_output(
        [
            "journalctl",
            "_SYSTEMD_INVOCATION_ID=" + run,
            "--no-pager",
            "-o",
            "cat",
        ],
        text=True,
        timeout=15,
    )
    receipts = [
        json.loads(line) for line in journal.splitlines() if line.startswith("{")
    ]
    require(len(receipts) == 1, "Expected a single fresh database backup receipt")
    receipt = receipts[0]
    require(
        receipt["status"] == "verified" and receipt["backup_id"],
        "Database backup not verified",
    )
    return receipt["backup_id"]


def public_files(folder, release):
    files = public_downloads(release)
    dest = ROOT / "downloads" / release["version"].replace("+", "-")
    temp = dest.with_name(".incoming-" + CONTROL.name)
    temp.mkdir(mode=0o700)
    for platform, name in files.items():
        shutil.copyfile(folder / name, temp / name)
        require(metadata(temp / name) == release[platform], "Download copy failed")
    (temp / "SHA256SUMS.txt").write_text(
        checksums(release, files), encoding="ascii"
    )
    (temp / "release-manifest.json").write_bytes(encode(release))
    shutil.copyfile(folder / "latest.json", temp / "latest.json")
    for path in temp.iterdir():
        path.chmod(0o644)
    temp.chmod(0o755)
    require(
        not dest.exists() and not dest.is_symlink(), "Release downloads already exist"
    )
    temp.rename(dest)
    return dest


def check_live(path, expected):
    from verify_client_release import steady

    url = ORIGIN + path

    def read():
        with build_opener(ProxyHandler({})).open(url, timeout=30) as response:
            return (
                response.status == 200
                and response.geturl() == url
                and response.read(len(expected) + 1) == expected
            )

    require(steady(read), "Published bytes differ: " + path)


def switch_release(*, old_web, new_web, previous, latest, delivery, verify_live):
    """Make the feed visible last. Only roll back our own writes."""
    previous_latest = LATEST.read_bytes() if LATEST.exists() else None
    require(DELIVERY.read_bytes() == previous, "Deployment metadata changed")
    require(not LATEST.is_symlink(), "Unexpected feed link")
    published = False
    point(new_web, old_web)
    try:
        evidence = verify_live()
        require(DELIVERY.read_bytes() == previous, "Deployment metadata changed")
        delivery["verification"] = {**delivery.get("verification", {}), **evidence}
        delivery["completed_at"] = (
            datetime.now().astimezone().isoformat(timespec="seconds")
        )
        require(
            (LATEST.read_bytes() if LATEST.exists() else None) == previous_latest,
            "Update feed changed",
        )
        atomic(LATEST, latest, 0o644)
        published = True
        check_live("/downloads/latest.json", latest)
        require(DELIVERY.read_bytes() == previous, "Deployment metadata changed")
        atomic(DELIVERY, encode(delivery), 0o600)
    except BaseException:
        try:
            if published and LATEST.is_file() and LATEST.read_bytes() == latest:
                if previous_latest is None:
                    LATEST.unlink()
                else:
                    atomic(LATEST, previous_latest, 0o644)
        finally:
            point(old_web, new_web)
        raise


def install(expected_delivery, public):
    from verify_client_release import verify_release

    require(CONTROL.parent == PROJECT / "updates", "Wrong incoming directory")
    release = check_folder(CONTROL, public)
    version = release["version"]
    files = names(version)
    previous = DELIVERY.read_bytes()
    require(
        hashlib.sha256(previous).hexdigest() == expected_delivery,
        "Baseline changed during upload",
    )
    prior = json.loads(previous)
    require_newer(version, prior["version"])
    old_web = LINK.resolve(strict=True)
    backend = BACKEND.resolve(strict=True)
    require(
        old_web.parent == ROOT / "releases" and str(old_web) == prior["web_current"],
        "Wrong Web baseline",
    )
    require(str(backend) == prior["backend_current"], "Wrong backend baseline")
    check_backend(prior["database_head"])
    current = json.loads((old_web / "version.json").read_bytes())
    require(
        f"{current['version']}+{current['build_number']}" == prior["version"],
        "Incorrect current version",
    )
    require(
        json.loads((old_web / "flowtrace-release.json").read_bytes())["release_id"]
        == prior["web_release_id"],
        "Incorrect active Web manifest",
    )
    require(not LATEST.is_symlink(), "Unexpected feed link")
    if "update_manifest_sha256" in prior:
        require(
            LATEST.is_file()
            and metadata(LATEST)["sha256"] == prior["update_manifest_sha256"],
            "Active update feed missing or changed",
        )
    if LATEST.exists():
        active = verified(LATEST.read_bytes(), public)
        require(
            active["version"] == prior["version"]
            and active["web_id"] == prior["web_release_id"],
            "Unexpected active feed",
        )
    require(
        not (ROOT / "downloads" / version.replace("+", "-")).exists(),
        "Release downloads already exist",
    )
    require(shutil.disk_usage(ROOT).free > 1024**3, "Insufficient space")
    backup = BACKUPS / ("flowtrace-" + CONTROL.name)
    backup.mkdir(mode=0o700)
    (backup / "delivery-manifest.json").write_bytes(previous)
    (backup / "web-before.txt").write_text(str(old_web))
    if LATEST.exists():
        shutil.copyfile(LATEST, backup / "latest.json")
    backup_id = backup_database()
    (backup / "database-backup.txt").write_text(backup_id)
    print("Verified backup", backup_id, flush=True)
    new_web = ROOT / "releases" / CONTROL.name
    new_web.mkdir(mode=0o700)
    with zipfile.ZipFile(CONTROL / files["web"]) as package:
        package.extractall(new_web)  # exact safe inventory validated by check_folder
    for path in new_web.rglob("*"):
        path.chmod(0o755 if path.is_dir() else 0o644)
    new_web.chmod(0o755)
    downloads = public_files(CONTROL, release)
    try:
        for path in (
            new_web / "index.html",
            new_web / "flutter_service_worker.js",
            *downloads.iterdir(),
        ):
            subprocess.run(
                ["runuser", "-u", "www", "--", "test", "-r", path], check=True
            )
        latest = (CONTROL / "latest.json").read_bytes()
        require(verified(latest, public) == release, "Staged feed changed")
        delivery = {
            **prior,
            "release": CONTROL.name,
            "version": version,
            "client_source_commit": release["source"],
            "web_current": str(new_web),
            "web_release_id": release["web_id"],
            "web_file_count": len(
                json.loads((new_web / "flowtrace-release.json").read_bytes())[
                    "resources"
                ]
            ),
            "native_downloads": {
                name: release[p]["sha256"]
                for p, name in public_downloads(release).items()
            },
            "update_manifest": "/downloads/latest.json",
            "update_manifest_sha256": hashlib.sha256(latest).hexdigest(),
            "schema_changed": False,
            "previous_delivery_backup": str(backup),
            "database_backup": backup_id,
        }

        def verify_live():
            check_live("/downloads/" + downloads.name + "/latest.json", latest)
            check_live(
                "/downloads/" + downloads.name + "/release-manifest.json",
                encode(release),
            )
            for platform, name in public_downloads(release).items():
                if platform == "windows_setup":
                    check_live(
                        f"/downloads/{downloads.name}/{name}",
                        (CONTROL / name).read_bytes(),
                    )
            result = verify_release(
                ORIGIN,
                CONTROL / files["web"],
                CONTROL / files["windows"],
                CONTROL / files["android"],
                files["windows"],
                files["android"],
                [],
            )
            require(
                result["version"] == version
                and result["release_id"] == release["web_id"],
                "Wrong live release",
            )
            require(
                BACKEND.resolve() == backend and LINK.resolve() == new_web,
                "Release pointers changed",
            )
            check_backend(prior["database_head"])
            return {
                "web_https_resources": result["web_resources"],
                "downloads_https_sha256": True,
                "ready_https": True,
                "signed_feed": True,
                "client_database_head": prior["database_head"],
            }

        require(
            BACKEND.resolve(strict=True) == backend, "Backend changed before switch"
        )
        switch_release(
            old_web=old_web,
            new_web=new_web,
            previous=previous,
            latest=latest,
            delivery=delivery,
            verify_live=verify_live,
        )
    except BaseException:
        if LINK.resolve() == old_web and DELIVERY.read_bytes() == previous:
            # Keep the exact failed artifacts for diagnosis, off the public URL.
            downloads.chmod(0o700)
            downloads.rename(downloads.with_name(".failed-" + CONTROL.name))
        raise
    receipt = {
        "release": CONTROL.name,
        "version": version,
        "backup": str(backup),
        "previous": str(old_web),
        "completed_at": delivery["completed_at"],
        "client_source_commit": release["source"],
        "web_release_id": release["web_id"],
        "native_downloads": delivery["native_downloads"],
        "database_head": prior["database_head"],
        "database_backup": backup_id,
        "update_manifest_sha256": delivery["update_manifest_sha256"],
        "backend_current": str(backend),
        "verification": delivery["verification"],
    }
    atomic(CONTROL / "production-update.json", encode(delivery), 0o600)
    atomic(CONTROL / "production-receipt.json", encode(receipt), 0o600)
    print(json.dumps(receipt))


if __name__ == "__main__":
    import fcntl

    os.umask(0o077)
    with open("/run/lock/flowtrace-release.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        install(sys.argv[1], sys.argv[2].encode("ascii"))
