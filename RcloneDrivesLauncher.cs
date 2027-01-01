using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("NAS Hopper")]
[assembly: AssemblyDescription("Open the local NAS Hopper Windows Forms manager without a console window.")]

internal static class RcloneDrivesLauncher
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string className, string windowName);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int processId);
    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);

    private static IntPtr ManagerWindow()
    {
        return FindWindow(null, "NAS Hopper");
    }

    private static bool ActivateExisting(bool autoMount)
    {
        EventWaitHandle ready;
        if (!EventWaitHandle.TryOpenExisting(@"Local\RcloneDrivesShow", out ready)) return false;
        using (ready)
        {
            if (autoMount) return true;
            IntPtr window = ManagerWindow();
            int pid;
            if (window != IntPtr.Zero && GetWindowThreadProcessId(window, out pid) != 0)
                AllowSetForegroundWindow(pid);
            // Let the form restore its own visibility, including its managed state.
            ready.Set();
            for (int i = 0; i < 60; i++)
            {
                window = ManagerWindow();
                if (window != IntPtr.Zero && IsWindowVisible(window) && !IsIconic(window))
                {
                    SetForegroundWindow(window);
                    break;
                }
                Thread.Sleep(40);
            }
            return true;
        }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            bool autoMount = args.Length == 1 && args[0] == "--auto-mount";
            if (args.Length != 0 && !autoMount)
                throw new ArgumentException("Only --auto-mount is supported.");
            if (ActivateExisting(autoMount)) return 0;

            string root = AppDomain.CurrentDomain.BaseDirectory;
            string launcher = Path.Combine(root, autoMount ? "Launch-AutoMount.ps1" : "Launch.ps1");
            string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            foreach (string required in new string[] { launcher, ps, Path.Combine(root, "RcloneDrives.ps1"), Path.Combine(root, "rclone.exe"), Path.Combine(root, "rclone.conf") })
                if (!File.Exists(required)) throw new FileNotFoundException("Missing " + Path.GetFileName(required));

            // Keep Windows PowerShell and WinForms. No terminal is allocated for the GUI process.
            var info = new ProcessStartInfo {
                FileName = ps,
                Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File \"" + launcher + "\"",
                WorkingDirectory = root,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using (Process child = Process.Start(info))
            {
                if (child == null) throw new InvalidOperationException("Unable to start NAS Hopper.");
                if (!autoMount) AllowSetForegroundWindow(child.Id);
                if (child.WaitForExit(5000) && child.ExitCode != 0)
                    throw new InvalidOperationException("NAS Hopper returned error " + child.ExitCode + ".");
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "NAS Hopper", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}


