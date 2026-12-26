using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;

namespace PS5Hub;

static class Program
{
    static Mutex _instanceMutex;

    [STAThread]
    static int Main(string[] args)
    {
        // 无界面模式：自动化验证/排障用，不弹窗
        if (args.Any(a => a.Equals("--selftest", StringComparison.OrdinalIgnoreCase)))
            return RunSelfTest(args);
        if (args.Any(a => a.Equals("--headless", StringComparison.OrdinalIgnoreCase)))
            return RunHeadless();

        Log.Init();
        AppPaths.MigrateLegacyLocalAppData();
        try
        {
            bool createdNew;
            _instanceMutex = new Mutex(true, @"Local\PS5Hub.NativeExe.SingleInstance", out createdNew);
            if (!createdNew)
            {
                FocusExistingWindow();
                return 0;
            }

            Application.SetHighDpiMode(HighDpiMode.SystemAware);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }
        catch (Exception ex)
        {
            Log.Write("FATAL: " + ex);
            MessageBox.Show(ex.Message + "\r\n\r\nLog: " + LogPath(), "PS5Hub", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            try { _instanceMutex?.ReleaseMutex(); } catch { }
            _instanceMutex?.Dispose();
        }
    }

    static string LogPath() => AppPaths.LogFile;

    static int RunSelfTest(string[] args)
    {
        Log.Init();
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        try
        {
            string ip = "";
            int[] ports = { 8084, 8888, 8080, 7070, 8081, 8082, 5905, 8844, 9999, 17382, 2878, 9091, 7777, 12800, 8585, 8520, 4444, 6769, 7788, 8097, 8833, 10101 };
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i].Equals("--ip", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) ip = args[++i];
                if (args[i].Equals("--ports", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
                {
                    var tmp = new List<int>();
                    foreach (var x in args[++i].Split(new[] { ',', ' ' }, StringSplitOptions.RemoveEmptyEntries))
                        if (int.TryParse(x.Trim(), out var v) && v > 0 && v < 65536) tmp.Add(v);
                    if (tmp.Count > 0) ports = tmp.ToArray();
                }
            }
            var r = Scanner.Scan(ip, ports);
            // 复用 /api/scan 的同一份 JSON 构造器，避免 --selftest 输出和界面拿到的结构不一致
            WriteStdout(LocalServer.BuildScanJson(r) + "\n");
            return 0;
        }
        catch (Exception ex)
        {
            try { WriteStdout("{\"ok\":false,\"error\":\"" + ex.Message.Replace("\"", "'") + "\"}\n"); } catch { }
            return 1;
        }
    }

    // 重定向到管道/文件时固定输出 UTF-8 字节；交互控制台才调 OutputEncoding。
    // 之前只设 Console.OutputEncoding，在 WinExe + 重定向下不生效，中文标题会乱码。
    static void WriteStdout(string text)
    {
        if (Console.IsOutputRedirected)
        {
            var bytes = Encoding.UTF8.GetBytes(text);
            using var so = Console.OpenStandardOutput();
            so.Write(bytes, 0, bytes.Length);
            so.Flush();
        }
        else
        {
            try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }
            Console.Out.Write(text);
            Console.Out.Flush();
        }
    }

    static int RunHeadless()
    {
        Log.Init();
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        var server = new LocalServer(AppInfo.Version);
        try
        {
            server.Start();
            Console.WriteLine("listening " + server.BaseUrl);
            Thread.Sleep(Timeout.Infinite);
            return 0;
        }
        catch (Exception ex)
        {
            Log.Write("headless failed: " + ex.Message);
            try { Console.WriteLine("ERROR " + ex.Message); } catch { }
            return 1;
        }
    }

    static void FocusExistingWindow()
    {
        try
        {
            var me = System.Diagnostics.Process.GetCurrentProcess();
            foreach (var p in System.Diagnostics.Process.GetProcessesByName(me.ProcessName))
            {
                if (p.Id == me.Id) continue;
                var h = p.MainWindowHandle;
                if (h == IntPtr.Zero) continue;
                if (IsIconic(h)) ShowWindow(h, SW_RESTORE);
                SetForegroundWindow(h);
                break;
            }
        }
        catch { }
    }

    const int SW_RESTORE = 9;
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hWnd);
}
