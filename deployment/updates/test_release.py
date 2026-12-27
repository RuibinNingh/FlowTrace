"""Small synthetic packages, local temporary paths and no real signing identity."""

import base64
import hashlib
import json
import zipfile
from pathlib import Path

import install_release as install
import pytest
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from release_format import (
    KEY_NAME,
    check_folder,
    check_web,
    check_windows,
    metadata,
    names,
    setup_name,
    require_newer,
    verified,
)
from signing import envelope

VERSION = "0.1.4+5"
WEB_ID = "a" * 64


def describe(data):
    return {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def write_zip(path, files):
    with zipfile.ZipFile(path, "w") as archive:
        for name, value in files.items():
            archive.writestr(name, value)


def windows_files(public, separator="\\"):
    files = dict.fromkeys(
        (
            "flowtrace.exe",
            "FlowTrace.Update.exe",
            "flutter_windows.dll",
            "data/app.so",
            "data/icudtl.dat",
        ),
        b"test",
    )
    files["data/flutter_assets/" + KEY_NAME] = public
    manifest = {
        "version": VERSION,
        "product": "FlowTrace",
        "platform": "windows-x64",
        "build_profile": "production",
        "qa": False,
        "data_in_package": False,
        "files": [{"path": path, **describe(data)} for path, data in files.items()],
    }
    files["release-manifest.json"] = json.dumps(manifest).encode("utf-8-sig")
    return {
        ("FlowTrace/" + name).replace("/", separator): data
        for name, data in files.items()
    }


def web_files(public):
    files = {
        "index.html": b"index",
        "main.dart.js": b"main",
        "sqlite3.wasm": b"wasm",
        "drift_worker.js": b"worker",
        "flutter_bootstrap.js": b"bootstrap",
        "flowtrace_shell.js": VERSION.encode(),
        "assets/" + KEY_NAME: public,
        "version.json": b'{"version":"0.1.4","build_number":"5"}',
    }
    manifest = {
        "release_id": WEB_ID,
        "resources": {p: describe(v) for p, v in files.items()},
    }
    files["flowtrace-release.json"] = json.dumps(manifest)
    files["flutter_service_worker.js"] = WEB_ID
    return files


@pytest.fixture
def candidate(tmp_path):
    key = Ed25519PrivateKey.generate()
    public = base64.b64encode(key.public_key().public_bytes_raw())
    files = names(VERSION)
    write_zip(tmp_path / files["windows"], windows_files(public))
    write_zip(
        tmp_path / files["android"], {"assets/flutter_assets/" + KEY_NAME: public}
    )
    write_zip(tmp_path / files["web"], web_files(public))
    files["windows_setup"] = setup_name(VERSION)
    (tmp_path / files["windows_setup"]).write_bytes(
        b"MZ" + (tmp_path / files["windows"]).read_bytes() + b"end"
    )
    release = {
        "schema": 1,
        "product": "FlowTrace",
        "version": VERSION,
        "source": "b" * 40,
        "web_id": WEB_ID,
        "notes": "安装更新",
        **{p: metadata(tmp_path / path) for p, path in files.items()},
    }
    (tmp_path / "latest.json").write_bytes(envelope(release, key))
    return release, public


def test_signed_inventory_and_immutable_public_copy(candidate, tmp_path, monkeypatch):
    release, public = candidate
    assert check_folder(tmp_path, public) == release
    root = tmp_path / "www"
    (root / "downloads").mkdir(parents=True)
    monkeypatch.setattr(install, "ROOT", root)
    monkeypatch.setattr(install, "CONTROL", tmp_path)
    dest = install.public_files(tmp_path, release)
    assert verified((dest / "latest.json").read_bytes(), public) == release
    assert {path.name for path in dest.iterdir()} == {
        "latest.json",
        "SHA256SUMS.txt",
        "release-manifest.json",
        names(VERSION)["windows"],
        names(VERSION)["android"],
        setup_name(VERSION),
    }
    assert not (dest.parent / "latest.json").exists()
    with pytest.raises(ValueError, match="already exist"):
        install.public_files(tmp_path, release)


def test_tampered_envelope_is_not_trusted(candidate, tmp_path):
    _, public = candidate
    data = (tmp_path / "latest.json").read_bytes()
    with pytest.raises(InvalidSignature):
        verified(data.replace(b"0.1.4+5", b"0.1.4+6"), public)
    with pytest.raises(ValueError, match="too large"):
        verified(data + b" " * 16384, public)


def test_installer_must_contain_the_same_windows_package(tmp_path):
    key = Ed25519PrivateKey.generate()
    public = base64.b64encode(key.public_key().public_bytes_raw())
    files = {**names(VERSION), "windows_setup": setup_name(VERSION)}
    write_zip(tmp_path / files["windows"], windows_files(public))
    write_zip(
        tmp_path / files["android"], {"assets/flutter_assets/" + KEY_NAME: public}
    )
    write_zip(tmp_path / files["web"], web_files(public))
    (tmp_path / files["windows_setup"]).write_bytes(b"MZ another build")
    release = {
        "schema": 1,
        "product": "FlowTrace",
        "version": VERSION,
        "source": "b" * 40,
        "web_id": WEB_ID,
        "notes": "安装更新",
        **{p: metadata(tmp_path / path) for p, path in files.items()},
    }
    (tmp_path / "latest.json").write_bytes(envelope(release, key))
    with pytest.raises(ValueError, match="does not contain"):
        check_folder(tmp_path, public)
    # A release published before the installer existed remains valid.
    del release["windows_setup"]
    (tmp_path / "latest.json").write_bytes(envelope(release, key))
    assert check_folder(tmp_path, public) == release


@pytest.mark.parametrize("target", ["web", "windows", "android"])
def test_changed_package_rejected(candidate, tmp_path, target):
    _, public = candidate
    with (tmp_path / names(VERSION)[target]).open("ab") as package:
        package.write(b"extra")
    with pytest.raises(ValueError, match=target):
        check_folder(tmp_path, public)


@pytest.mark.parametrize(
    "bad", ["0.1.4+5", "0.1.5+4", "0.1.3+6", "../1.0.0+7", "1.0.0+07"]
)
def test_build_and_version_must_advance(bad):
    with pytest.raises(ValueError):
        require_newer(bad, VERSION)
    require_newer("0.1.4+6", VERSION)
    require_newer("0.1.5+6", VERSION)


@pytest.mark.parametrize(
    "name",
    [
        "FlowTrace/../escape",
        "FlowTrace/data/./test",
        "FlowTrace/foo:stream",
        "FlowTrace/FLOWTRACE.EXE",
        "FlowTrace/unlisted",
        "outside/path",
    ],
)
def test_bad_inventory_in_windows_zip(tmp_path, name):
    package = tmp_path / "client.zip"
    write_zip(package, {**windows_files(b"key"), name: b"extra"})
    with pytest.raises(ValueError):
        check_windows(package, VERSION, b"key")


@pytest.mark.parametrize("sep", ["\\", "/"])
def test_both_windows_path_styles_still_check_every_file(tmp_path, sep):
    package = tmp_path / "client.zip"
    files = windows_files(b"key", sep)
    write_zip(package, files)
    check_windows(package, VERSION, b"key")
    files["FlowTrace" + sep + "flowtrace.exe"] = b"oops"
    write_zip(package, files)
    with pytest.raises(ValueError, match="Invalid Windows file"):
        check_windows(package, VERSION, b"key")


@pytest.mark.parametrize(
    "name", ["../escape", "downloads/latest.json", "admin/login", "main.dart.js"]
)
def test_web_path_or_content_mismatch(tmp_path, name):
    package = tmp_path / "web.zip"
    write_zip(package, {**web_files(b"key"), name: b"unexpected"})
    with pytest.raises(ValueError):
        check_web(package, {"version": VERSION, "web_id": WEB_ID}, b"key")


@pytest.fixture
def transition(tmp_path, monkeypatch):
    delivery = {
        "version": "0.1.3+4",
        "backend_current": "admin",
        "database_head": "0018",
        "verification": {"admin_paper_production": {"passed": True}},
    }
    old = install.encode(delivery)
    manifest = tmp_path / "delivery-manifest.json"
    manifest.write_bytes(old)
    latest = tmp_path / "latest.json"
    monkeypatch.setattr(install, "CONTROL", tmp_path)
    monkeypatch.setattr(install, "LATEST", latest)
    monkeypatch.setattr(install, "DELIVERY", manifest)
    points = ["old"]

    def point(at, expected):
        assert points[-1] == expected
        points.append(at)

    monkeypatch.setattr(install, "point", point)
    args = {
        "old_web": "old",
        "new_web": "new",
        "previous": old,
        "latest": b"signed",
        "delivery": {**delivery, "version": VERSION},
    }
    return args, manifest, latest, points


def test_feed_last_and_admin_preserved(transition, monkeypatch):
    args, manifest, latest, points = transition

    def verify_web():
        assert points[-1] == "new"
        assert not latest.exists()
        return {"signed_feed": True}

    def verify_feed(path, content):
        assert path == "/downloads/latest.json"
        assert content == latest.read_bytes() == b"signed"
        assert manifest.read_bytes() == args["previous"]

    monkeypatch.setattr(install, "check_live", verify_feed)
    install.switch_release(**args, verify_live=verify_web)
    stored = json.loads(manifest.read_bytes())
    assert stored["version"] == VERSION
    assert stored["database_head"] == "0018" and stored["backend_current"] == "admin"
    assert stored["verification"] == {
        "admin_paper_production": {"passed": True},
        "signed_feed": True,
    }


@pytest.mark.parametrize("old", [None, b"prior"])
@pytest.mark.parametrize("failure", ["web", "feed"])
def test_failed_verification_reverts_only_this_cutover(
    transition, monkeypatch, old, failure
):
    args, manifest, latest, points = transition
    if old:
        latest.write_bytes(old)

    def fail(*args):
        raise ValueError("test failure")

    monkeypatch.setattr(install, "check_live", fail)
    with pytest.raises(ValueError, match="test failure"):
        install.switch_release(**args, verify_live=fail if failure == "web" else dict)
    assert points == ["old", "new", "old"]
    assert (latest.read_bytes() if latest.exists() else None) == old
    assert manifest.read_bytes() == args["previous"]


def test_concurrent_release_does_not_get_overwritten(transition):
    args, manifest, latest, points = transition
    manifest.write_bytes(b"changed")
    with pytest.raises(ValueError, match="metadata changed"):
        install.switch_release(**args, verify_live=dict)
    assert points == ["old"] and not latest.exists()
    assert manifest.read_bytes() == b"changed"


@pytest.mark.parametrize("status", ["verified", "failed", "unchanged", "ambiguous"])
def test_backup_must_belong_to_a_fresh_verified_invocation(monkeypatch, status):
    before = "b" * 32
    after = before if status == "unchanged" else "a" * 32
    invocations = iter([before, after])
    monkeypatch.setattr(install, "backup_invocation", lambda: next(invocations))
    monkeypatch.setattr(install.subprocess, "run", lambda *args, **kwargs: None)

    def journal(args, **kwargs):
        assert "_SYSTEMD_INVOCATION_ID=" + after in args
        line = json.dumps(
            {
                "status": "failed" if status == "failed" else "verified",
                "backup_id": "fresh",
            }
        )
        return (line + "\n") * (2 if status == "ambiguous" else 1)

    monkeypatch.setattr(install.subprocess, "check_output", journal)
    if status == "verified":
        assert install.backup_database() == "fresh"
    else:
        with pytest.raises(ValueError):
            install.backup_database()


def test_a_broken_transfer_is_read_again_but_wrong_bytes_are_not(monkeypatch):
    import ssl

    monkeypatch.syspath_prepend(str(Path(__file__).resolve().parents[1] / "linux"))
    from verify_client_release import steady

    answers = [ssl.SSLError("record layer failure"), ConnectionResetError(), "digest"]

    def read():
        answer = answers.pop(0)
        if isinstance(answer, Exception):
            raise answer
        return answer

    assert steady(read) == "digest" and not answers

    def broken():
        answers.append(1)
        raise ssl.SSLError("record layer failure")

    with pytest.raises(ssl.SSLError):
        steady(broken, attempts=3)
    assert len(answers) == 3

    def wrong():
        answers.append(1)
        raise ValueError("checksum mismatch")

    answers.clear()
    with pytest.raises(ValueError):
        steady(wrong)
    assert len(answers) == 1
