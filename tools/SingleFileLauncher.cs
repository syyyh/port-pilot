using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("PortPilot")]
[assembly: AssemblyProduct("PortPilot")]
[assembly: AssemblyVersion("2.4.0.0")]
[assembly: AssemblyFileVersion("2.4.0.0")]

internal static class SingleFileLauncher
{
    private const string PayloadResource = "PortPilot.Payload.zip";

    [STAThread]
    private static int Main(string[] args)
    {
        var destination = Path.Combine(Path.GetTempPath(), "PortPilot-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(destination);
            ExtractPayload(destination);
            var executable = Path.Combine(destination, "port_pilot.exe");
            var startInfo = new ProcessStartInfo
            {
                FileName = executable,
                WorkingDirectory = destination,
                UseShellExecute = false,
                Arguments = JoinArguments(args),
            };
            startInfo.EnvironmentVariables["PORTPILOT_LAUNCHER_PATH"] = Assembly.GetExecutingAssembly().Location;
            startInfo.EnvironmentVariables["PORTPILOT_LAUNCHER_PID"] = Process.GetCurrentProcess().Id.ToString();
            startInfo.EnvironmentVariables["PORTPILOT_UPDATE_HELPER"] = Path.Combine(destination, "PortPilot.UpdateHelper.exe");
            using (var process = Process.Start(startInfo))
            {
                if (process == null) throw new InvalidOperationException("PortPilot process did not start.");
                var ready = Environment.GetEnvironmentVariable("PORTPILOT_UPDATE_READY_FILE");
                if (!string.IsNullOrEmpty(ready)) File.WriteAllText(ready + ".child", process.Id + "|" + executable);
                process.WaitForExit();
                return process.ExitCode;
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(
                "PortPilot could not start.\r\n\r\n" + error.Message,
                "PortPilot",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            DeleteWithRetries(destination);
        }
    }

    private static void ExtractPayload(string destination)
    {
        var assembly = Assembly.GetExecutingAssembly();
        using (var stream = assembly.GetManifestResourceStream(PayloadResource))
        {
            if (stream == null) throw new InvalidOperationException("Embedded application payload is missing.");
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                var root = Path.GetFullPath(destination + Path.DirectorySeparatorChar);
                foreach (var entry in archive.Entries)
                {
                    var outputPath = Path.GetFullPath(Path.Combine(destination, entry.FullName));
                    if (!outputPath.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                    {
                        throw new InvalidDataException("The application payload contains an invalid path.");
                    }
                    if (string.IsNullOrEmpty(entry.Name))
                    {
                        Directory.CreateDirectory(outputPath);
                        continue;
                    }
                    var directory = Path.GetDirectoryName(outputPath);
                    if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);
                    using (var input = entry.Open())
                    using (var output = File.Create(outputPath))
                    {
                        input.CopyTo(output);
                    }
                }
            }
        }
    }

    private static string JoinArguments(string[] args)
    {
        if (args == null || args.Length == 0) return string.Empty;
        var quoted = new string[args.Length];
        for (var index = 0; index < args.Length; index++) quoted[index] = QuoteArgument(args[index]);
        return string.Join(" ", quoted);
    }

    private static string QuoteArgument(string value)
    {
        if (string.IsNullOrEmpty(value)) return "\"\"";
        return "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    }

    private static void DeleteWithRetries(string path)
    {
        if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return;
        for (var attempt = 0; attempt < 5; attempt++)
        {
            try
            {
                Directory.Delete(path, true);
                return;
            }
            catch
            {
                Thread.Sleep(200);
            }
        }
    }
}
