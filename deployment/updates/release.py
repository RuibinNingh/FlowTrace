"""One release entry point. Build only by default; 'publish' performs the upload."""

import argparse
import hashlib
import json
import re
import subprocess
import sys
import uuid
from pathlib import Path
from urllib.request import ProxyHandler, build_opener

from build_clients import build_clients, inspect_apk
from release_format import (
    ORIGIN,
    artifacts,
    check_folder,
    names,
    require,
    require_newer,
    verified,
)
from signing import PUBLIC_KEY

HERE = Path(__file__).resolve().parent
PROJECT = "/root/workspace/apps/flowtrace"
HOST = "root@192.168.0.145"
OPTIONS = [
    "-o",
    "BatchMode=yes",
    "-o",
    "StrictHostKeyChecking=yes",
    "-o",
    "ConnectTimeout=12",
]


def verify_live(folder, release, public):
    sys.path.insert(0, str(HERE.parent / "linux"))
    from verify_client_release import steady, verify_release

    files = names(release["version"])
    result = verify_release(
        ORIGIN,
        folder / files["web"],
        folder / files["windows"],
        folder / files["android"],
        files["windows"],
        files["android"],
        [],
    )
    url = ORIGIN + "/downloads/latest.json"
    with build_opener(ProxyHandler({})).open(url, timeout=30) as response:
        data = response.read(16385)
        require(
            response.status == 200
            and response.geturl() == url
            and data == (folder / "latest.json").read_bytes()
            and verified(data, public) == release,
            "Incorrect live update feed",
        )
    if "windows_setup" in release:
        name = artifacts(release)["windows_setup"]
        url = f"{ORIGIN}/downloads/{release['version'].replace('+', '-')}/{name}"

        def read():
            with build_opener(ProxyHandler({})).open(url, timeout=30) as response:
                return hashlib.file_digest(response, "sha256").hexdigest()

        require(
            steady(read) == release["windows_setup"]["sha256"],
            "Incorrect live Windows installer",
        )
        result["downloads"].append(name)
    result["update_manifest_sha256"] = hashlib.sha256(data).hexdigest()
    return result


def publish(folder, release, public):
    require(re.fullmatch(rb"[A-Za-z0-9+/]{43}=", public), "Invalid public key")
    files = artifacts(release)
    ssh = ["ssh", *OPTIONS, HOST]
    baseline = subprocess.check_output(
        [*ssh, "cat " + PROJECT + "/delivery-manifest.json"]
    )
    require_newer(release["version"], json.loads(baseline)["version"])
    identifier = f"clients-{release['version'].replace('+', '-')}-{release['source'][:8]}-{uuid.uuid4().hex[:8]}"
    remote = PROJECT + "/updates/" + identifier
    print("Uploading to", identifier, flush=True)
    subprocess.run([*ssh, "umask 077 && mkdir " + remote], check=True)
    # No wildcard upload: a private key, old release, DB or QA file must never
    # be published just because it happens to be beside a release artifact.
    upload = [folder / name for name in (*files.values(), "latest.json")]
    upload.extend(
        [
            HERE / "install_release.py",
            HERE / "release_format.py",
            HERE.parent / "linux/verify_client_release.py",
        ]
    )
    subprocess.run(["scp", *OPTIONS, *upload, HOST + ":" + remote + "/"], check=True)
    subprocess.run(
        [
            *ssh,
            "cd "
            + remote
            + " && python3 install_release.py "
            + hashlib.sha256(baseline).hexdigest()
            + " "
            + public.decode("ascii"),
        ],
        check=True,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("build", "publish", "verify", "check"))
    parser.add_argument(
        "--ref",
        default="HEAD",
        help="Local commit to build. No Git push or tag creation.",
    )
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument(
        "--notes", help="Release notes shown to users. Builds a new, signed candidate."
    )
    group.add_argument(
        "--folder",
        type=Path,
        help="Use already frozen bytes. Does not sign new content.",
    )
    args = parser.parse_args()
    if args.command in ("verify", "check") and not args.folder:
        parser.error("verify/check require --folder")
    if args.command == "build" and not args.notes:
        parser.error("build requires --notes")
    folder = (
        args.folder.resolve(strict=True)
        if args.folder
        else build_clients(args.ref, args.notes)
    )
    public = PUBLIC_KEY.read_bytes().strip()
    release = check_folder(folder, public)
    inspect_apk(folder / names(release["version"])["android"], release["version"])
    if args.command == "publish":
        publish(folder, release, public)
    if args.command in ("publish", "verify"):
        print(json.dumps(verify_live(folder, release, public), ensure_ascii=False))
    else:
        print(json.dumps(release, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
