using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

internal static class UpdateHelper
{
    private delegate bool EnumWindowCallback(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowCallback callback, IntPtr parameter);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr window, uint message, UIntPtr wparam, IntPtr lparam);

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length != 8) return 64;
        var target = Path.GetFullPath(args[0]);
        var source = Path.GetFullPath(args[4]);
        var handshake = Path.GetFullPath(args[7]);
        var stage = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        var candidate = target + ".update-" + Guid.NewGuid().ToString("N") + ".exe";
        var backup = target + ".previous-" + Guid.NewGuid().ToString("N");
        var ready = Path.Combine(stage, "startup-ready.txt");
        var closed = false;
        var replaced = false;
        Process replacement = null;
        Mutex gate = null;
        var ownsGate = false;
        try
        {
            if (!SamePath(Path.GetDirectoryName(source), stage) ||
                !SamePath(Path.GetDirectoryName(handshake), stage) ||
                SamePath(target, source) || !target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ||
                !System.Text.RegularExpressions.Regex.IsMatch(args[5], "^[0-9a-fA-F]{64}$"))
                throw new InvalidOperationException("更新文件位置或校验信息无效。");
            gate = new Mutex(false, "Local\\PortPilotUpdate-" + Hash(Encoding.UTF8.GetBytes(target.ToUpperInvariant())));
            ownsGate = gate.WaitOne(0);
            if (!ownsGate) throw new InvalidOperationException("已有一个更新正在进行。");
            TryDelete(ready);
            TryDelete(ready + ".child");
            var expected = new Version(args[6]);
            using (var launcher = Process.GetProcessById(int.Parse(args[1])))
            using (var application = Process.GetProcessById(int.Parse(args[2])))
            {
                if (!SamePath(launcher.MainModule.FileName, target) ||
                    !SamePath(application.MainModule.FileName, args[3]))
                    throw new InvalidOperationException("原程序路径已变化，请重新启动软件后更新。");
                File.Copy(source, candidate, false);
                if (!string.Equals(HashFile(candidate), args[5], StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("更新包 SHA-256 校验失败。");
                var actual = new Version(FileVersionInfo.GetVersionInfo(candidate).FileVersion);
                if (actual.Major != expected.Major || actual.Minor != expected.Minor || actual.Build != expected.Build)
                    throw new InvalidOperationException("更新包版本与发布信息不一致。");
                File.WriteAllText(handshake, "ready");
                Close(application);
                if (!application.WaitForExit(30000))
                    throw new InvalidOperationException("旧程序尚未退出，请关闭后重试。");
                closed = true;
                if (!launcher.WaitForExit(30000))
                    throw new InvalidOperationException("旧程序尚未退出，请关闭后重试。");
                File.Replace(candidate, target, backup);
                replaced = true;
                var start = new ProcessStartInfo(target)
                {
                    UseShellExecute = false,
                    WorkingDirectory = Path.GetDirectoryName(target),
                };
                start.EnvironmentVariables["PORTPILOT_UPDATE_READY_FILE"] = ready;
                replacement = Process.Start(start);
                if (replacement == null) throw new InvalidOperationException("新版未能启动。");
                var clock = Stopwatch.StartNew();
                var healthy = false;
                while (clock.Elapsed.TotalSeconds < 30)
                {
                    try
                    {
                        healthy = File.Exists(ready) && File.ReadAllText(ready).Trim() == args[6];
                    }
                    catch (IOException) { }
                    if (healthy) break;
                    if (replacement.HasExited) break;
                    Thread.Sleep(100);
                }
                if (!healthy) throw new InvalidOperationException("新版未能完成启动，正在恢复旧版。");
                TryDelete(backup);
                TryDelete(source);
                try { File.WriteAllText(Path.Combine(stage, "result.txt"), "success:" + args[6]); } catch (Exception) { }
                return 0;
            }
        }
        catch (Exception error)
        {
            var message = error.Message;
            if (replaced)
            {
                try
                {
                    StopReplacement(replacement, ready);
                    File.Replace(backup, target, null);
                    StartOriginal(target);
                    message += " 旧版已恢复。";
                }
                catch (Exception recovery)
                {
                    message += " 恢复未完成，旧版备份位于：" + backup + "。" + recovery.Message;
                }
            }
            else if (closed && File.Exists(target))
            {
                try { StartOriginal(target); } catch { }
            }
            try { File.WriteAllText(handshake, "error:" + message); } catch { }
            try { File.WriteAllText(Path.Combine(stage, "result.txt"), "error:" + message); } catch { }
            if (closed && Environment.GetEnvironmentVariable("PORTPILOT_UPDATE_TEST_NO_UI") != "1")
                MessageBox.Show(message, "PortPilot 更新失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            TryDelete(candidate);
            if (replacement != null) replacement.Dispose();
            if (ownsGate) gate.ReleaseMutex();
            if (gate != null) gate.Dispose();
        }
    }

    private static void StartOriginal(string target)
    {
        var start = new ProcessStartInfo(target) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(target) };
        start.EnvironmentVariables.Remove("PORTPILOT_UPDATE_READY_FILE");
        using (var process = Process.Start(start)) { }
    }

    private static void StopReplacement(Process replacement, string ready)
    {
        if (replacement == null) return;
        if (File.Exists(ready + ".child"))
        {
            var values = File.ReadAllText(ready + ".child").Split('|');
            try
            {
                using (var child = Process.GetProcessById(int.Parse(values[0])))
                {
                    if (values.Length == 2 && SamePath(child.MainModule.FileName, values[1]) &&
                        child.StartTime >= replacement.StartTime)
                    {
                        Close(child);
                        if (!child.WaitForExit(5000)) { child.Kill(); child.WaitForExit(5000); }
                    }
                }
            }
            catch (ArgumentException) { }
        }
        if (!replacement.HasExited)
        {
            Close(replacement);
            if (!replacement.WaitForExit(5000)) { replacement.Kill(); replacement.WaitForExit(5000); }
        }
    }

    private static void Close(Process process)
    {
        if (process.HasExited) return;
        var sent = false;
        EnumWindows((window, parameter) =>
        {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner != process.Id) return true;
            sent = PostMessage(window, 0x0010, UIntPtr.Zero, IntPtr.Zero);
            return !sent;
        }, IntPtr.Zero);
        if (!sent && !process.HasExited) throw new InvalidOperationException("无法正常关闭旧程序。");
    }

    private static bool SamePath(string first, string second)
    {
        return string.Equals(Path.GetFullPath(first), Path.GetFullPath(second), StringComparison.OrdinalIgnoreCase);
    }
    private static string HashFile(string file)
    {
        using (var stream = File.OpenRead(file))
        using (var algorithm = SHA256.Create())
            return BitConverter.ToString(algorithm.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
    }
    private static string Hash(byte[] bytes)
    {
        using (var algorithm = SHA256.Create())
            return BitConverter.ToString(algorithm.ComputeHash(bytes)).Replace("-", "");
    }
    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }
}
