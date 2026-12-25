"""Build a signed, immutable set of Windows, Android Alpha and Web clients."""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from release_format import (
    check_folder,
    checksums,
    metadata,
    names,
    setup_name,
    require,
    version_tuple,
)
from signing import PUBLIC_KEY, envelope, load_key

ROOT = Path(__file__).resolve().parents[2]
CLIENT = Path("apps/flowtrace")
CERT = "2f185c936ad71ad0908b1e885ac02543e7d0ff2451abbd6e4bf564034af7b74f"


def flutter(app, *args, alpha=False):
    env = dict(os.environ)
    if alpha:
        env["FLOWTRACE_ALPHA_UPGRADE"] = "true"
    subprocess.run(
        ["flutter.bat", "--no-version-check", *args], check=True, cwd=app, env=env
    )


def inspect_apk(apk, version):
    sdk = Path(
        os.environ.get("ANDROID_HOME")
        or Path(os.environ["LOCALAPPDATA"]) / "Android/Sdk"
    )
    tools = max(
        (
            t
            for t in (sdk / "build-tools").iterdir()
            if re.fullmatch(r"\d+(\.\d+){2}", t.name)
        ),
        key=lambda t: tuple(map(int, t.name.split("."))),
    )
    badging = subprocess.check_output(
        [tools / "aapt.exe", "dump", "badging", apk]
    ).decode(errors="replace")
    certs = subprocess.check_output(
        [tools / "apksigner.bat", "verify", "--print-certs", apk]
    ).decode(errors="replace")
    name, code = version.split("+")
    require(
        f"package: name='com.flowtrace.flowtrace.dev' versionCode='{code}' versionName='{name}'"
        in badging,
        "Android identity/version mismatch",
    )
    require(
        "android.permission.REQUEST_INSTALL_PACKAGES" in badging
        and "application-debuggable" not in badging,
        "Invalid Android release profile",
    )
    require(
        all(f"'{abi}'" in badging for abi in ("arm64-v8a", "armeabi-v7a", "x86_64")),
        "Incomplete Android ABIs",
    )
    require(
        re.findall(r"certificate SHA-256 digest: ([0-9a-f]+)", certs) == [CERT],
        "Android signing key changed",
    )


def seed_sqlite_cache(app):
    """Copy only native artifacts already matching sqlite3's locked checksums."""
    cache = Path(".dart_tool/hooks_runner/shared/sqlite3/build")
    config = json.loads(
        (app / ".dart_tool/package_config.json").read_text(encoding="utf-8")
    )
    package = next(item for item in config["packages"] if item["name"] == "sqlite3")
    from urllib.parse import urlsplit
    from urllib.request import url2pathname

    location = Path(url2pathname(urlsplit(package["rootUri"]).path))
    hashes = location / "lib/src/hook/asset_hashes.dart"
    if not hashes.exists():
        return
    known = hashes.read_text(encoding="utf-8")
    for source in (ROOT / CLIENT / cache).glob("download-*/*"):
        if source.name not in {"sqlite3.dll", "libsqlite3.so"}:
            continue
        digest = metadata(source)["sha256"]
        if digest in known and source.parent.name == "download-" + digest[:8]:
            target = app / cache / source.parent.name / source.name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)


def build_clients(ref: str, notes: str) -> Path:
    key = load_key()
    commit = subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", ref + "^{commit}"],
        cwd=ROOT,
        text=True,
    ).strip()
    require(re.fullmatch("[0-9a-f]{40}", commit), "Invalid source revision")
    (ROOT / "work").mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(dir=ROOT / "work", prefix="ft-"))
    archive = work / "source.zip"
    subprocess.run(
        [
            "git",
            "archive",
            "--format=zip",
            "-o",
            archive,
            commit,
            "apps/flowtrace",
            "deployment/windows",
        ],
        cwd=ROOT,
        check=True,
    )
    with zipfile.ZipFile(archive) as source:
        source.extractall(work)
    app = work / CLIENT
    print("Isolated build:", work, "revision:", commit, flush=True)
    version = re.search(
        r"(?m)^version:\s*(\S+)", (app / "pubspec.yaml").read_text(encoding="utf-8")
    )[1]
    version_tuple(version)
    files = {**names(version), "windows_setup": setup_name(version)}
    destination = ROOT / "outputs/releases" / ("FlowTrace-" + version)
    require(not destination.exists(), "Preserve the existing frozen release")
    require(
        0 < len(notes.strip().encode("utf-16-le")) <= 1200,
        "Release notes must be 1–600 characters",
    )
    lock = metadata(app / "pubspec.lock")
    # Flutter restores ignored Gradle wrapper files from its own SDK.
    flutter(app, "pub", "get", "--enforce-lockfile")
    seed_sqlite_cache(app)
    flutter(
        app, "build", "windows", "--release", "--no-pub", "--target", "lib/main.dart"
    )
    windows = work / "windows"
    script = work / "deployment/windows"
    powershell = ["powershell.exe", "-NoProfile", "-NonInteractive", "-File"]
    subprocess.run(
        [
            *powershell,
            script / "Package-FlowTrace.ps1",
            "-BuildDirectory",
            app / "build/windows/x64/runner/Release",
            "-OutputDirectory",
            windows,
            "-Version",
            version,
            "-BuildProfile",
            "production",
        ],
        check=True,
    )
    win_zip = windows / f"FlowTrace-{version}-windows-x64.zip"
    subprocess.run(
        [
            *powershell,
            script / "Expand-FlowTrace.ps1",
            "-Package",
            win_zip,
            "-Sha256",
            metadata(win_zip)["sha256"],
            "-InstallDirectory",
            work / "verified",
        ],
        check=True,
    )
    # Let the release build regenerate the Android plugin list without dev plugins.
    flutter(app, "build", "apk", "--release", "--target", "lib/main.dart", alpha=True)
    apk = app / "build/app/outputs/flutter-apk/app-release.apk"
    inspect_apk(apk, version)
    web = app / "build/web"
    flutter(
        app,
        "build",
        "web",
        "--release",
        "--no-pub",
        "--target",
        "lib/main.dart",
        "--pwa-strategy=none",
        "--no-web-resources-cdn",
        "--no-wasm-dry-run",
    )
    subprocess.run(
        [sys.executable, app / "tool/web_release/seal_release.py", web], check=True
    )
    require(metadata(app / "pubspec.lock") == lock, "Flutter dependency lock changed")
    result = work / "signed"
    result.mkdir()
    shutil.copyfile(win_zip, result / files["windows"])
    shutil.copyfile(
        windows / f"FlowTrace-{version}-windows-x64-setup.exe",
        result / files["windows_setup"],
    )
    shutil.copyfile(apk, result / files["android"])
    manifest = json.loads((web / "flowtrace-release.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(
        result / files["web"], "x", compression=zipfile.ZIP_DEFLATED
    ) as output:
        for name in [
            *manifest["resources"],
            "flowtrace-release.json",
            "flutter_service_worker.js",
        ]:
            output.write(web / name, name)
    release = {
        "schema": 1,
        "product": "FlowTrace",
        "version": version,
        "source": commit,
        "notes": notes.strip(),
        "web_id": manifest["release_id"],
        **{p: metadata(result / name) for p, name in files.items()},
    }
    (result / "latest.json").write_bytes(envelope(release, key))
    check_folder(result, PUBLIC_KEY.read_bytes())
    (result / "SHA256SUMS.txt").write_text(
        checksums(release, files), encoding="ascii", newline="\n"
    )
    (result / "release-manifest.json").write_text(
        json.dumps(release, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    destination.parent.mkdir(parents=True, exist_ok=True)
    result.rename(destination)
    print("Verified frozen release:", destination, flush=True)
    return destination
