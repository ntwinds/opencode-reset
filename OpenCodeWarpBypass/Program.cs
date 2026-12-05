using System.Diagnostics;
using System.Text;

namespace OpenCodeWarpBypass;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        var showConsole = args.Any(a =>
            a.Equals("--console", StringComparison.OrdinalIgnoreCase) ||
            a.Equals("-c", StringComparison.OrdinalIgnoreCase));

        var resetOnly = args.Any(a =>
            a.Equals("--reset", StringComparison.OrdinalIgnoreCase) ||
            a.Equals("-reset", StringComparison.OrdinalIgnoreCase));

        if (showConsole)
            AttachConsole();

        var log = new StringBuilder();
        try
        {
            var root = ResolveRepoRoot();
            if (resetOnly)
                RunScript(log, Path.Combine(root, "reset-free-limit.ps1"), "-InApp");
            else
                RunScript(log, Path.Combine(root, "install-opencode-desktop-ui.ps1"));

            log.AppendLine();
            if (resetOnly)
            {
                log.AppendLine("Same chat: tap Continue, then send your next message.");
            }
            else
            {
                log.AppendLine("Fully quit and reopen OpenCode Desktop.");
                log.AppendLine("Buttons: bottom bar + session panel (refresh + wallpaper).");
            }

            var summary = log.ToString();
            if (showConsole)
            {
                Console.WriteLine(summary);
                Console.WriteLine("Press Enter to exit.");
                Console.ReadLine();
            }
            else
            {
                MessageBox.Show(
                    TrimForDialog(summary),
                    resetOnly ? "OpenCode — limit reset" : "OpenCode — UI installer",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information);
            }

            return 0;
        }
        catch (Exception ex)
        {
            var msg = ex.Message + "\n\n" + log;
            if (showConsole)
            {
                Console.Error.WriteLine(msg);
                Console.ReadLine();
            }
            else
            {
                MessageBox.Show(TrimForDialog(msg), "OpenCode installer — failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }

            return 1;
        }
    }

    private static string ResolveRepoRoot()
    {
        var here = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var candidates = new[]
        {
            here,
            Path.GetFullPath(Path.Combine(here, "..")),
        };
        foreach (var c in candidates)
        {
            if (File.Exists(Path.Combine(c, "install-opencode-desktop-ui.ps1")))
                return c;
        }

        var env = Environment.GetEnvironmentVariable("OPENCODE_BYPASS_ROOT");
        if (!string.IsNullOrWhiteSpace(env) && File.Exists(Path.Combine(env, "install-opencode-desktop-ui.ps1")))
            return env;

        throw new InvalidOperationException(
            "Keep install-opencode-desktop-ui.ps1 next to this EXE (same folder as the repo).");
    }

    private static void RunScript(StringBuilder log, string scriptPath, params string[] extraArgs)
    {
        if (!File.Exists(scriptPath))
            throw new FileNotFoundException("Script missing", scriptPath);

        log.AppendLine($"Running: {Path.GetFileName(scriptPath)}");
        var argTail = extraArgs.Length > 0
            ? " " + string.Join(" ", extraArgs.Select(a => $"\"{a}\""))
            : "";
        var psi = new ProcessStartInfo
        {
            FileName = ResolvePowerShell(),
            Arguments = $"-NoProfile -ExecutionPolicy Bypass -File \"{scriptPath}\"{argTail}",
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
            WorkingDirectory = Path.GetDirectoryName(scriptPath) ?? "",
        };
        using var proc = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start PowerShell.");
        var stdout = proc.StandardOutput.ReadToEnd();
        var stderr = proc.StandardError.ReadToEnd();
        proc.WaitForExit(600_000);
        if (!string.IsNullOrWhiteSpace(stdout)) log.AppendLine(stdout.Trim());
        if (!string.IsNullOrWhiteSpace(stderr)) log.AppendLine(stderr.Trim());
        if (proc.ExitCode != 0)
            throw new InvalidOperationException($"{Path.GetFileName(scriptPath)} exited {proc.ExitCode}");
    }

    private static string ResolvePowerShell()
    {
        var windir = Environment.GetEnvironmentVariable("SystemRoot") ?? @"C:\Windows";
        var candidates = new[]
        {
            Path.Combine(windir, "System32", "WindowsPowerShell", "v1.0", "powershell.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                "WindowsPowerShell", "v1.0", "powershell.exe"),
        };
        foreach (var c in candidates)
        {
            if (File.Exists(c))
                return c;
        }

        return "powershell.exe";
    }

    private static string TrimForDialog(string text)
    {
        const int max = 1200;
        if (text.Length <= max)
            return text.Trim();
        return text[..max] + "\n…";
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    private static extern bool AllocConsole();

    private static void AttachConsole()
    {
        AllocConsole();
        Console.OutputEncoding = Encoding.UTF8;
    }
}