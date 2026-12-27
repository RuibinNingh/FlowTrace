"""Verify one frozen FlowTrace client release at the production HTTPS entry."""

import argparse
from hashlib import file_digest
from http.client import IncompleteRead
import json
from pathlib import Path
from ssl import SSLError
import sys
from urllib.parse import quote
from urllib.request import ProxyHandler, build_opener
from zipfile import BadZipFile, ZipFile


PRODUCTION_ORIGIN = "https://home.ruibin-ningh.top:18473"
MANIFEST = "flowtrace-release.json"
WORKER = "flutter_service_worker.js"


def steady(read, attempts=5):
    """Read again after a broken transfer. Wrong content is never read twice.

    The server reaches its own public name through the router, and that path now
    and then breaks a long download in the middle.
    """
    for left in reversed(range(attempts)):
        try:
            return read()
        except (SSLError, ConnectionError, IncompleteRead) as error:
            if not left:
                raise
            print(f"Transfer broke off, reading again: {error}", file=sys.stderr, flush=True)


def verify_release(origin, web_zip, windows_zip, android_apk, windows_name, android_name, capabilities):
    opener = build_opener(ProxyHandler({}))

    def fetch(path):
        url = f"{origin}/{quote(path)}"
        response = opener.open(url, timeout=30)
        if response.status != 200 or response.geturl() != url:
            response.close()
            raise ValueError(f"{path or '/'}: unexpected HTTP response")
        return response

    def remote_digest(path):
        def read():
            with fetch(path) as response:
                return file_digest(response, "sha256").hexdigest()

        return steady(read)

    with fetch("health/ready") as response:
        if json.load(response).get("status") != "ok":
            raise ValueError("Production backend is not ready")
    with fetch("api/v1/server-info") as response:
        missing = set(capabilities) - set(json.load(response)["capabilities"])
        if missing:
            raise ValueError(f"Production backend is missing capabilities: {', '.join(sorted(missing))}")

    with ZipFile(web_zip) as package:
        manifest = json.loads(package.read(MANIFEST))
        version = json.loads(package.read("version.json"))
        build = f'{version["version"]}+{version["build_number"]}'
        download_dir = f'downloads/{version["version"]}-{version["build_number"]}'
        for path, packaged_name in (("", "index.html"), (MANIFEST, MANIFEST), (WORKER, WORKER)):
            expected = package.read(packaged_name)
            with fetch(path) as response:
                if response.read(len(expected) + 1) != expected:
                    raise ValueError(f"{path or '/'}: does not match frozen Web package")
        for path, expected in manifest["resources"].items():
            if remote_digest(path) != expected["sha256"]:
                raise ValueError(f"{path}: Web resource checksum mismatch")

    with fetch(f"{download_dir}/SHA256SUMS.txt") as response:
        checksums = {}
        for line in response.read().decode("utf-8").splitlines():
            if line.strip():
                digest, name = line.split(maxsplit=1)
                checksums[name] = digest
    for package, name in ((windows_zip, windows_name), (android_apk, android_name)):
        with package.open("rb") as local_file:
            expected = file_digest(local_file, "sha256").hexdigest()
        if checksums.get(name) != expected:
            raise ValueError(f"{name}: published checksum does not match frozen package")
        if remote_digest(f"{download_dir}/{name}") != expected:
            raise ValueError(f"{name}: downloaded file checksum mismatch")

    return {
        "version": build,
        "release_id": manifest["release_id"],
        "web_resources": len(manifest["resources"]),
        "downloads": [windows_name, android_name],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("web_zip", type=Path)
    parser.add_argument("windows_zip", type=Path)
    parser.add_argument("android_apk", type=Path)
    parser.add_argument("--windows-name", help="Published ZIP filename if renamed")
    parser.add_argument("--android-name", help="Published APK filename if renamed")
    parser.add_argument("--require-capability", action="append", default=[])
    args = parser.parse_args()
    try:
        result = verify_release(
            PRODUCTION_ORIGIN, args.web_zip, args.windows_zip, args.android_apk,
            args.windows_name or args.windows_zip.name, args.android_name or args.android_apk.name,
            args.require_capability,
        )
    except (KeyError, OSError, ValueError, BadZipFile) as error:
        parser.exit(1, f"Production release verification failed: {error}\n")
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
