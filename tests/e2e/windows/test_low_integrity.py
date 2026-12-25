"""Update an installation whose parent folder passes on a low integrity label."""

import shutil
import subprocess
import sys
from pathlib import Path
from zipfile import ZipFile

import pytest

if sys.platform != "win32":
    pytest.skip("Windows integrity labels", allow_module_level=True)

from test_native_directory import msvc
from test_update_rollback import build, compile_windows, digest

ROOT = Path(__file__).resolve().parents[3]
RUNNER = ROOT / "apps/flowtrace/windows/runner"


def label(path, level):
    subprocess.run(
        ["icacls", path, "/setintegritylevel", "(OI)(CI)" + level],
        check=True,
        capture_output=True,
    )


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    out = tmp_path_factory.mktemp("integrity-probe")
    compiler, environment = msvc()
    subprocess.run(
        [
            compiler,
            *("/nologo", "/std:c++17", "/EHsc", "/W4", "/WX", "/utf-8"),
            *("/DUNICODE", "/D_UNICODE", "/DNOMINMAX", f"/I{RUNNER}"),
            str(ROOT / "tests/e2e/windows/integrity_probe.cpp"),
            str(RUNNER / "integrity.cpp"),
            f"/Fe:{out / 'probe.exe'}",
            *("/link", "advapi32.lib", "shell32.lib", "ole32.lib"),
        ],
        check=True,
        cwd=out,
        env=environment,
        timeout=60,
    )
    return out / "probe.exe"


def level(probe, directory):
    """Report the level Windows gives to a program stored in this folder."""
    program = directory / "level.exe"
    shutil.copyfile(probe, program)
    try:
        return subprocess.check_output([program], text=True, timeout=10).strip()
    finally:
        program.unlink()


@pytest.mark.parametrize("prepared", [False, True])
def test_update_below_a_low_integrity_folder(tmp_path, probe, prepared):
    parent = tmp_path / "desktop"
    parent.mkdir()
    label(parent, "L")
    installed, work = parent / "FlowTrace", parent / "FlowTrace-update-test"
    source = tmp_path / "source"
    source.mkdir()
    helper = source / "FlowTrace.Update.exe"
    compile_windows(
        helper,
        ROOT / "deployment/windows/FlowTrace.Update.cs",
        "/reference:System.IO.Compression.dll",
        "/reference:System.Web.Extensions.dll",
    )
    build(source / "old", helper, "0.1.3.4", 0)
    build(source / "new", helper, "0.1.4.5", 0)
    # The existing installation opens normally; only new siblings become low.
    installed.mkdir()
    label(installed, "M")
    shutil.copytree(
        source / "old", installed, dirs_exist_ok=True, copy_function=shutil.copyfile
    )
    data = tmp_path / "data"
    data.mkdir()
    work.mkdir()
    assert level(probe, work) == "low"
    if prepared:
        tool = installed / "prepare.exe"
        shutil.copyfile(probe, tool)
        # Never relabel folders which this installation did not stage.
        for other in (parent, installed, tmp_path / "FlowTrace-update-other"):
            other.mkdir(exist_ok=True)
            assert subprocess.run([tool, other], check=False).returncode == 1
        assert subprocess.run([tool, work], check=False).returncode == 0
        tool.unlink()
        assert level(probe, work) == "normal"
        assert level(probe, parent) == "low"

    shutil.copyfile(helper, work / helper.name)
    package = work / "package.zip"
    with ZipFile(package, "x") as out:
        for path in (source / "new").rglob("*"):
            if path.is_file():
                name = path.relative_to(source / "new").as_posix()
                out.write(path, "FlowTrace/" + name)
    before = digest(installed / "flowtrace.exe")
    with subprocess.Popen([installed / "flowtrace.exe"], cwd=work) as process:
        result = subprocess.run(
            [
                work / helper.name,
                str(process.pid),
                "0.1.4.5",
                digest(package),
                data,
            ],
            cwd=work,
            check=False,
            timeout=40,
        )
        code = process.wait(timeout=10)
    if prepared:
        assert (result.returncode, code) == (0, 0)
        assert (data / "0.1.4.5").is_file()
        assert level(probe, installed) == "normal"
    else:
        # What 0.1.4 to 0.2.0 do here: the helper cannot see its parent.
        assert (result.returncode, code) == (1, 2)
        failure = (work / "failed").read_text(encoding="utf-8")
        assert "System.ArgumentException" in failure and "GetProcessById" in failure
        assert digest(installed / "flowtrace.exe") == before
