// Runs from a new sibling of the installation. No elevation, shell command,
// updater download, recursive deletion, process killing or data-directory copy.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

internal static class Update
{
    static readonly StringComparer Paths = StringComparer.OrdinalIgnoreCase;
    static readonly string Work = Path.GetDirectoryName(typeof(Update).Assembly.Location);
    static string Local(string name) { return Path.Combine(Work, name); }

    static void Require(bool condition)
    {
        if (!condition) throw new InvalidDataException();
    }

    static string Hash(Stream input)
    {
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "").ToLowerInvariant();
    }

    static string SafePath(string root, string relative)
    {
        var parts = relative.Replace('\\', '/').Split('/');
        foreach (var part in parts)
        {
            Require(!String.IsNullOrWhiteSpace(part) && !part.EndsWith(".") && !part.EndsWith(" "));
            Require(part.IndexOfAny(Path.GetInvalidFileNameChars()) == -1);
            Require(!Regex.IsMatch(part, @"^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\.|$)", RegexOptions.IgnoreCase));
        }
        var path = Path.GetFullPath(Path.Combine(root, relative));
        Require(path.StartsWith(root + "\\", StringComparison.OrdinalIgnoreCase));
        return path;
    }

    static void Unpack(string dest, string expectedHash)
    {
        Require(!Directory.Exists(dest));
        using (var file = File.OpenRead(Local("package.zip")))
        {
            Require(Hash(file) == expectedHash);
            file.Position = 0;
            using (var archive = new ZipArchive(file, ZipArchiveMode.Read))
            {
                var seen = new HashSet<string>(Paths);
                long remaining = 1024L * 1024 * 1024;
                Require(archive.Entries.Count <= 4096);
                foreach (var entry in archive.Entries)
                {
                    string path = entry.FullName.Replace('\\', '/');
                    Require(path.StartsWith("FlowTrace/", StringComparison.Ordinal));
                    Require(((entry.ExternalAttributes >> 16) & 0xf000) != 0xa000);
                    if (path == "FlowTrace/") continue;
                    var destination = SafePath(dest, path.Substring("FlowTrace/".Length).TrimEnd('/'));
                    Require(seen.Add(destination));
                    if (path.EndsWith("/")) continue;
                    Require(entry.Length <= remaining);
                    remaining -= entry.Length;
                    Directory.CreateDirectory(Path.GetDirectoryName(destination));
                    using (var input = entry.Open())
                    using (var output = File.Open(destination, FileMode.CreateNew, FileAccess.Write))
                    {
                        var buffer = new byte[65536];
                        int n;
                        while ((n = input.Read(buffer, 0, buffer.Length)) != 0)
                        {
                            Require(output.Length + n <= entry.Length);
                            output.Write(buffer, 0, n);
                        }
                        Require(output.Length == entry.Length);
                    }
                }
            }
        }
    }

    static void Scan(string dir, HashSet<string> expected)
    {
        foreach (var path in Directory.EnumerateFileSystemEntries(dir))
        {
            var attributes = File.GetAttributes(path);
            Require((attributes & FileAttributes.ReparsePoint) == 0);
            if ((attributes & FileAttributes.Directory) != 0)
            {
                Require(expected.Any(f => f.StartsWith(path + "\\", StringComparison.OrdinalIgnoreCase)));
                Scan(path, expected);
            }
            else Require(expected.Remove(path));
        }
    }

    static void Verify(string dir, string version)
    {
        Require((File.GetAttributes(dir) & FileAttributes.ReparsePoint) == 0);
        var manifest = Path.Combine(dir, "release-manifest.json");
        var data = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(manifest));
        Require((string)data["product"] == "FlowTrace" && (string)data["platform"] == "windows-x64");
        Require((string)data["version"] == version && !(bool)data["qa"] && !(bool)data["data_in_package"]);
        Require((string)data["build_profile"] == "production");
        var expected = new HashSet<string>(Paths) {manifest};
        foreach (Dictionary<string,object> item in (System.Collections.IEnumerable)data["files"])
        {
            string path = SafePath(dir, (string)item["path"]);
            Require(expected.Add(path));
            using (var file = File.OpenRead(path))
                Require(file.Length == Convert.ToInt64(item["bytes"]) && Hash(file) == (string)item["sha256"]);
        }
        foreach (var name in new [] {"flowtrace.exe", "FlowTrace.Update.exe", "flutter_windows.dll",
                                     @"data\app.so", @"data\icudtl.dat"})
            Require(expected.Contains(Path.Combine(dir, name)));
        Require(FileVersionInfo.GetVersionInfo(Path.Combine(dir, "flowtrace.exe")).FileVersion == version);
        // An installation merged into a desktop or a folder with personal
        // files is not a replaceable bundle. Do not move any part of it.
        Scan(dir, expected);
        Require(expected.Count == 0);
    }

    static Process Launch(string install, string data)
    {
        return Process.Start(new ProcessStartInfo {
            FileName = Path.Combine(install, "flowtrace.exe"), WorkingDirectory = install,
            UseShellExecute = false,
            Arguments = data == null ? "" : "\"--flowtrace-data-dir=" + data + "\""
        });
    }

    static void MoveBundle(string from, string to)
    {
        for (int i = 0; ; i++)
        {
            try { Directory.Move(from, to); return; }
            catch (IOException) { if (i >= 15) throw; Thread.Sleep(200); }
            catch (UnauthorizedAccessException) { if (i >= 15) throw; Thread.Sleep(200); }
        }
    }

    static void Run(string[] args)
    {
        Require(args.Length == 3 || args.Length == 4);
        string next = Local("FlowTrace"), previous = Local("previous");
        string install;
        string data = args.Length == 4 ? Path.GetFullPath(args[3]) : null;
        if (data != null) Require(Directory.Exists(data) && !data.EndsWith("\\"));
        using (var parent = Process.GetProcessById(int.Parse(args[0])))
        {
            // GetProcessById does not keep a process handle open. Pin this
            // exact process before the handoff so ExitCode remains available
            // after WaitForExit, even when its final thread is already gone.
            Require(parent.Handle != IntPtr.Zero);
            string oldExe = parent.MainModule.FileName;
            install = Path.GetDirectoryName(oldExe);
            Require(Paths.Equals(Path.GetFileName(oldExe), "flowtrace.exe"));
            Require(Paths.Equals(Path.GetDirectoryName(install), Path.GetDirectoryName(Work)));
            Require(!Paths.Equals(install, Work) && Path.GetFileName(Work).StartsWith("FlowTrace-update-"));
            Require(!Directory.Exists(previous) && !File.Exists(Local("commit")));
            var current = FileVersionInfo.GetVersionInfo(oldExe).FileVersion;
            var version = new Version(args[1].Replace('+', '.'));
            var installed = new Version(current.Replace('+', '.'));
            Require(version > installed && version.Revision > installed.Revision);
            Verify(install, current);
            Unpack(next, args[2]);
            Verify(next, args[1]);
            File.WriteAllText(Local("ready"), "");
            if (!parent.WaitForExit(60000) || !File.Exists(Local("commit")) ||
                !parent.HasExited || parent.ExitCode != 0) return;
        }
        bool moved = false, replaced = false;
        try
        {
            MoveBundle(install, previous);
            moved = true;
            MoveBundle(next, install);
            replaced = true;
            using (var child = Launch(install, data))
            {
                if (child.WaitForExit(8000) && child.ExitCode != 0)
                    throw new InvalidOperationException();
            }
        }
        catch
        {
            if (replaced) MoveBundle(install, Local("rejected"));
            if (moved) MoveBundle(previous, install);
            using (Launch(install, data)) {}
            throw;
        }
        File.WriteAllText(Local("installed"), args[1]);
        File.Delete(Local("package.zip"));
    }

    static int Main(string[] args)
    {
        try { Run(args); return 0; }
        catch (Exception error)
        {
            try { File.WriteAllText(Local("failed"), error.GetType().Name); } catch (IOException) {}
            return 1;
        }
    }
}
