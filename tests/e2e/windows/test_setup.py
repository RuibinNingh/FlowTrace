"""Compile the production installer around synthetic builds and run it quietly."""

import subprocess
import sys
from pathlib import Path
from zipfile import ZipFile

import pytest

if sys.platform != "win32":
    pytest.skip("Windows installer", allow_module_level=True)

from test_low_integrity import label
from test_update_rollback import build, compile_windows, digest

SOURCE = Path(__file__).resolve().parents[3] / "deployment/windows"
REFERENCES = [
    "/reference:System.IO.Compression.dll",
    "/reference:System.Web.Extensions.dll",
]


@pytest.fixture(scope="module")
def installers(tmp_path_factory):
    root = tmp_path_factory.mktemp("setup")
    helper = root / "FlowTrace.Update.exe"
    compile_windows(helper, SOURCE / "FlowTrace.Update.cs", *REFERENCES)
    result = {}
    for version in ("0.1.3.4", "0.1.4.5"):
        app = root / version
        build(app, helper, version, 0)
        package = root / (version + ".zip")
        with ZipFile(package, "x") as out:
            for path in app.rglob("*"):
                if path.is_file():
                    out.write(path, "FlowTrace/" + path.relative_to(app).as_posix())
        setup = root / (version + "-setup.exe")
        compile_windows(
            setup,
            SOURCE / "FlowTrace.Setup.cs",
            *REFERENCES,
            "/codepage:65001",
            "/main:Setup",
            f"/resource:{package},package.zip",
            f"/win32manifest:{SOURCE / 'FlowTrace.Setup.manifest'}",
            "/reference:System.Windows.Forms.dll",
            "/reference:System.Drawing.dll",
            str(SOURCE / "FlowTrace.Update.cs"),
        )
        result[version] = (setup, digest(app / "flowtrace.exe"))
    return result


def install(setup, target):
    # An explicit folder adds no shortcuts and ignores FlowTrace elsewhere.
    return subprocess.run(
        [setup, "/quiet", f"/dir={target}"], check=False, timeout=60
    ).returncode


def test_install_upgrade_and_refuse_downgrade(tmp_path, installers):
    target = tmp_path / "Programs" / "FlowTrace"
    old, old_hash = installers["0.1.3.4"]
    new, new_hash = installers["0.1.4.5"]
    assert install(old, target) == 0
    assert digest(target / "flowtrace.exe") == old_hash
    assert [p.name for p in target.parent.iterdir()] == ["FlowTrace"]

    (target / "my notes.txt").write_text("keep", encoding="ascii")
    assert install(new, target) == 0
    assert digest(target / "flowtrace.exe") == new_hash
    assert not (target / "my notes.txt").exists()
    (kept,) = target.parent.glob("FlowTrace-update-*/previous")
    assert (kept / "my notes.txt").read_text(encoding="ascii") == "keep"

    assert install(old, target) == 1
    assert digest(target / "flowtrace.exe") == new_hash


def test_running_app_is_never_killed_or_replaced(tmp_path, installers):
    target = tmp_path / "FlowTrace"
    old, old_hash = installers["0.1.3.4"]
    assert install(old, target) == 0
    # The synthetic app has no window to close and waits for an update.
    with subprocess.Popen([target / "flowtrace.exe"], cwd=tmp_path) as app:
        assert install(installers["0.1.4.5"][0], target) == 1
        assert app.poll() is None
        assert digest(target / "flowtrace.exe") == old_hash
        assert [p.name for p in tmp_path.iterdir()] == ["FlowTrace"]
        app.kill()


def test_restricted_folder(tmp_path, installers):
    setup = tmp_path / "low" / "setup.exe"
    setup.parent.mkdir()
    label(setup.parent, "L")
    setup.write_bytes(installers["0.1.4.5"][0].read_bytes())
    target = tmp_path / "FlowTrace"
    # Quiet mode never asks for administrator approval.
    assert install(setup, target) == 2
    assert not target.exists()
    # What the approved repair does to this one file.
    subprocess.run(
        ["icacls", setup, "/setintegritylevel", "M"], check=True, capture_output=True
    )
    assert install(setup, target) == 0
