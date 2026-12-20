"""Run the production updater against isolated, disposable Windows processes."""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path
from zipfile import ZipFile

import pytest

pytestmark = pytest.mark.skipif(
    sys.platform != "win32", reason="Windows process handoff"
)

APP = r"""
using System;
using System.IO;
using System.Threading;
[assembly: System.Reflection.AssemblyFileVersion("VERSION")]
internal static class App {
    static int Main(string[] args) {
        if (args.Length == 0) {
            // The original process: authorize replacement only after ready.
            for (int n = 0; n < 400; n++) {
                if (File.Exists("failed")) return 2;
                if (File.Exists("ready")) {
                    File.WriteAllText("commit", "");
                    return 0;
                }
                Thread.Sleep(50);
            }
            return 3;
        }
        var data = args[0].Substring("--flowtrace-data-dir=".Length);
        File.WriteAllText(Path.Combine(data, "VERSION"), "started");
        return EXIT_CODE;
    }
}
"""


def digest(path):
    with path.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


def build(app, helper, version, exit_code):
    app.mkdir()
    source = app.parent / (version + ".cs")
    source.write_text(
        APP.replace("VERSION", version).replace("EXIT_CODE", str(exit_code)),
        encoding="ascii",
    )
    compile_windows(app / "flowtrace.exe", source)
    shutil.copyfile(helper, app / helper.name)
    (app / "data").mkdir()
    for name in ("flutter_windows.dll", "data/app.so", "data/icudtl.dat"):
        (app / name).write_bytes(b"placeholder")
    files = [
        {
            "path": path.relative_to(app).as_posix(),
            "sha256": digest(path),
            "bytes": path.stat().st_size,
        }
        for path in app.rglob("*")
        if path.is_file()
    ]
    (app / "release-manifest.json").write_text(
        json.dumps(
            {
                "version": version,
                "product": "FlowTrace",
                "platform": "windows-x64",
                "build_profile": "production",
                "qa": False,
                "data_in_package": False,
                "files": files,
            }
        ),
        encoding="utf-8",
    )


def compile_windows(exe, source, *references):
    compiler = (
        Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    )
    subprocess.run(
        [
            compiler,
            "/nologo",
            "/target:winexe",
            "/platform:x64",
            "/optimize+",
            "/warnaserror+",
            "/out:" + str(exe),
            *references,
            source,
        ],
        check=True,
        timeout=30,
    )


@pytest.mark.parametrize("exit_code", [0, 23])
def test_early_launch_failure_restores_original_and_restarts_with_data(
    tmp_path, exit_code
):
    work = tmp_path / "FlowTrace-update-test"
    work.mkdir()
    data = tmp_path / "test data"
    data.mkdir()
    (data / "draft").write_bytes(b"keep")
    helper = work / "FlowTrace.Update.exe"
    compile_windows(
        helper,
        Path(__file__).resolve().parents[3] / "deployment/windows/FlowTrace.Update.cs",
        "/reference:System.IO.Compression.dll",
        "/reference:System.Web.Extensions.dll",
    )
    installed, candidate = tmp_path / "FlowTrace", tmp_path / "candidate"
    build(installed, helper, "0.1.3.4", 0)
    build(candidate, helper, "0.1.4.5", exit_code)
    package = work / "package.zip"
    with ZipFile(package, "x") as out:
        for path in candidate.rglob("*"):
            if path.is_file():
                out.write(path, "FlowTrace/" + path.relative_to(candidate).as_posix())
    before, after = (
        digest(installed / "flowtrace.exe"),
        digest(candidate / "flowtrace.exe"),
    )
    with subprocess.Popen([installed / "flowtrace.exe"], cwd=work) as parent:
        result = subprocess.run(
            [helper, str(parent.pid), "0.1.4.5", digest(package), data],
            cwd=work,
            check=False,
            timeout=40,
        )
        assert parent.wait(timeout=10) == 0
    assert (data / "0.1.4.5").is_file()
    assert (data / "draft").read_bytes() == b"keep"
    if exit_code:
        assert result.returncode == 1 and (work / "failed").is_file()
        assert digest(installed / "flowtrace.exe") == before
        assert digest(work / "rejected/flowtrace.exe") == after
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and not (data / "0.1.3.4").exists():
            time.sleep(0.05)
        assert (data / "0.1.3.4").is_file()
    else:
        assert result.returncode == 0 and (work / "installed").is_file()
        assert digest(installed / "flowtrace.exe") == after
        assert digest(work / "previous/flowtrace.exe") == before
        assert not (data / "0.1.3.4").exists()
