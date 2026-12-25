// One-file installer, compiled together with FlowTrace.Update.cs. The verified
// Windows ZIP is embedded unchanged. It installs to a fixed folder of the
// current user, so labels on desktops and other folders cannot affect the app.
// Nothing is downloaded and an existing folder is moved aside, never deleted.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class Setup
{
    const string Title = "安装流迹";

    // A message the user can act on.
    sealed class Problem : Exception { public Problem(string text) : base(text) {} }

    [STAThread]
    static int Main(string[] args)
    {
        bool quiet = args.Contains("/quiet");
        string dir = args.Where(a => a.StartsWith("/dir=")).Select(a => a.Substring(5)).FirstOrDefault();
        if (args.Length != (quiet ? 1 : 0) + (dir == null ? 0 : 1)) return 1;
        Application.EnableVisualStyles();
        if (RunsBelowNormalIntegrity())
        {
            if (!quiet) RepairSelf();
            return 2;
        }
        // An explicit folder, used by tests, adds no shortcuts and opens nothing.
        bool standard = dir == null;
        string target = Path.GetFullPath(standard ? Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), @"Programs\FlowTrace") : dir);
        if (!quiet)
        {
            Application.Run(new Window(target, standard));
            return 0;
        }
        try { Install(target, standard); return 0; }
        catch (Exception error) { Console.Error.WriteLine(error); return 1; }
    }

    static Stream Package()
    {
        return typeof(Setup).Assembly.GetManifestResourceStream("package.zip");
    }

    static string PackageVersion()
    {
        using (var archive = new ZipArchive(Package(), ZipArchiveMode.Read))
        using (var text = new StreamReader(archive.Entries.Single(
            e => e.FullName.Replace('\\', '/') == "FlowTrace/release-manifest.json").Open()))
            return (string)new JavaScriptSerializer()
                .Deserialize<Dictionary<string, object>>(text.ReadToEnd())["version"];
    }

    // Returns other folders FlowTrace was running from.
    static string[] Install(string target, bool standard)
    {
        string version = PackageVersion(), exe = Path.Combine(target, "flowtrace.exe");
        if (File.Exists(exe))
        {
            Version installed;
            var text = FileVersionInfo.GetVersionInfo(exe).FileVersion ?? "";
            if (Version.TryParse(text.Replace('+', '.'), out installed) &&
                installed > new Version(version.Replace('+', '.')))
                throw new Problem("已经装有更新的版本 " + text + "，不需要安装这一版。");
        }
        string root = Path.GetDirectoryName(target);
        Directory.CreateDirectory(root);
        string work = Path.Combine(root, "FlowTrace-update-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        string next = Path.Combine(work, "FlowTrace"), previous = Path.Combine(work, "previous");
        Directory.CreateDirectory(work);
        try
        {
            using (var package = Package()) Update.Unpack(package, next);
            Update.Verify(next, version);
            var others = CloseRunning(target, standard);
            bool moved = Directory.Exists(target);
            if (moved) Update.MoveBundle(target, previous);
            try { Update.MoveBundle(next, target); }
            catch
            {
                if (moved) Update.MoveBundle(previous, target);
                throw;
            }
            if (standard)
            {
                Shortcut(Environment.GetFolderPath(Environment.SpecialFolder.Programs), exe);
                Shortcut(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), exe);
            }
            return others;
        }
        finally
        {
            // Only our own staging copy. A replaced folder stays recoverable.
            if (!Directory.Exists(previous))
                try { Directory.Delete(work, true); }
                catch (IOException) {}
                catch (UnauthorizedAccessException) {}
        }
    }

    static string[] CloseRunning(string target, bool all)
    {
        var folders = new List<string>();
        int session = Process.GetCurrentProcess().SessionId;
        foreach (var process in Process.GetProcessesByName("flowtrace"))
            using (process)
            {
                if (process.SessionId != session) continue;
                string folder;
                try { folder = Path.GetDirectoryName(process.MainModule.FileName); }
                catch (Win32Exception) { folder = null; }
                catch (InvalidOperationException) { continue; }
                bool own = String.Equals(folder, target, StringComparison.OrdinalIgnoreCase);
                if (!own && !all) continue;
                // An ordinary close request. Never end the process by force.
                if (!process.HasExited && (!process.CloseMainWindow() || !process.WaitForExit(20000)) &&
                    !process.HasExited)
                    throw new Problem("流迹还开着。请保存并关闭它，然后重试。");
                if (!own && folder != null) folders.Add(folder);
            }
        return folders.Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
    }

    static void Open(string exe)
    {
        // Explorer opens the app with ordinary rights even if setup is elevated.
        using (Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
            "explorer.exe"), "\"" + exe + "\"")) {}
    }

    // Windows starts a program from a restricted folder without the rights to
    // write anywhere useful. Elevating that same program does not lift this, so
    // ask Windows' own icacls to restore the level of this one file.
    static void RepairSelf()
    {
        if (MessageBox.Show("安装程序所在的文件夹被 Windows 限制了权限。\n\n" +
            "点“确定”解除对这个安装程序的限制，Windows 会请你确认。",
            Title, MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK) return;
        bool repaired = false;
        try
        {
            using (var tool = Process.Start(new ProcessStartInfo {
                FileName = Path.Combine(Environment.SystemDirectory, "icacls.exe"), Verb = "runas",
                Arguments = "\"" + Application.ExecutablePath + "\" /setintegritylevel M",
                UseShellExecute = true, WindowStyle = ProcessWindowStyle.Hidden }))
            {
                tool.WaitForExit();
                repaired = tool.ExitCode == 0;
            }
        }
        catch (Win32Exception) {}
        MessageBox.Show(repaired ? "已经解除。请再次打开安装程序。"
            : "没有解除限制。请把安装程序重新下载到“下载”文件夹再打开。", Title);
    }

    static bool RunsBelowNormalIntegrity()
    {
        using (var identity = WindowsIdentity.GetCurrent())
        {
            int size;
            GetTokenInformation(identity.Token, 25, IntPtr.Zero, 0, out size);
            IntPtr label = Marshal.AllocHGlobal(size);
            try
            {
                if (!GetTokenInformation(identity.Token, 25, label, size, out size)) return false;
                IntPtr sid = Marshal.ReadIntPtr(label);
                int count = Marshal.ReadByte(sid, 1);
                return Marshal.ReadInt32(sid, 8 + 4 * (count - 1)) < 0x2000;
            }
            finally { Marshal.FreeHGlobal(label); }
        }
    }

    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool GetTokenInformation(IntPtr token, int kind, IntPtr data, int size, out int used);

    static void Shortcut(string folder, string exe)
    {
        var link = (IShellLinkW)new ShellLink();
        link.SetPath(exe);
        link.SetWorkingDirectory(Path.GetDirectoryName(exe));
        ((IPersistFile)link).Save(Path.Combine(folder, "流迹.lnk"), true);
    }

    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink {}

    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellLinkW
    {
        void GetPath([MarshalAs(UnmanagedType.LPWStr)] StringBuilder file, int size, IntPtr data, uint flags);
        void GetIDList(out IntPtr list);
        void SetIDList(IntPtr list);
        void GetDescription([MarshalAs(UnmanagedType.LPWStr)] StringBuilder text, int size);
        void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string text);
        void GetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] StringBuilder dir, int size);
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string dir);
        void GetArguments([MarshalAs(UnmanagedType.LPWStr)] StringBuilder args, int size);
        void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string args);
        void GetHotkey(out short key);
        void SetHotkey(short key);
        void GetShowCmd(out int command);
        void SetShowCmd(int command);
        void GetIconLocation([MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int size, out int icon);
        void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string path, int icon);
        void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string path, uint reserved);
        void Resolve(IntPtr window, uint flags);
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string file);
    }

    [ComImport, Guid("0000010b-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPersistFile
    {
        void GetClassID(out Guid id);
        [PreserveSig] int IsDirty();
        void Load([MarshalAs(UnmanagedType.LPWStr)] string file, uint mode);
        void Save([MarshalAs(UnmanagedType.LPWStr)] string file, [MarshalAs(UnmanagedType.Bool)] bool remember);
        void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string file);
        void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string file);
    }

    sealed class Window : Form
    {
        readonly Label text = new Label { AutoSize = false, Bounds = new Rectangle(32, 78, 396, 92) };
        readonly ProgressBar bar = new ProgressBar {
            Style = ProgressBarStyle.Marquee, Bounds = new Rectangle(32, 178, 396, 6), Visible = false };
        readonly Button action = new Button {
            Text = "安装", FlatStyle = FlatStyle.Flat, Bounds = new Rectangle(308, 204, 120, 38) };
        readonly string target;
        readonly bool standard;
        bool busy, done;

        internal Window(string target, bool standard)
        {
            this.target = target;
            this.standard = standard;
            AutoScaleDimensions = new SizeF(96, 96);
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = new Font("Microsoft YaHei UI", 9.75f);
            Text = Title;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            ClientSize = new Size(460, 266);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(251, 250, 247);
            ForeColor = Color.FromArgb(38, 37, 34);
            action.BackColor = Color.FromArgb(47, 107, 235);
            action.ForeColor = Color.White;
            action.FlatAppearance.BorderSize = 0;
            action.Click += Act;
            text.Text = "账本会原样保留。安装时会关闭正在运行的流迹，请先保存正在编辑的内容。";
            Controls.Add(new Label { Text = "流迹 " + PackageVersion().Split('+')[0], AutoSize = true,
                Location = new Point(29, 30), Font = new Font("Microsoft YaHei UI", 16f, FontStyle.Bold) });
            Controls.AddRange(new Control[] { text, bar, action });
            AcceptButton = action;
            FormClosing += (s, e) => e.Cancel = busy;
        }

        async void Act(object sender, EventArgs e)
        {
            if (done) { Close(); return; }
            busy = bar.Visible = true;
            action.Enabled = false;
            text.Text = "正在安装…";
            try
            {
                var others = await Task.Run(() => Install(target, standard));
                if (standard) Open(Path.Combine(target, "flowtrace.exe"));
                done = true;
                action.Text = "完成";
                text.Text = "安装好了，以后从桌面或开始菜单的“流迹”打开，会自动更新。" + (others.Length == 0 ? ""
                    : "\n\n旧文件夹不再需要，可以删除：\n" + String.Join("\n", others));
            }
            catch (Exception error)
            {
                action.Text = "重试";
                text.Text = error is Problem ? error.Message
                    : "没有安装成功，原来的版本没有改动。\n\n" + error.Message;
            }
            busy = bar.Visible = false;
            action.Enabled = true;
        }
    }
}
