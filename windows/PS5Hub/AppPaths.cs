using System.Text;

namespace PS5Hub;

// 数据目录策略（v1.0.21）：
//   单文件 exe  → 配置目录 / 日志 / 窗口状态放在 %LOCALAPPDATA%\PS5Hub
//   绿色文件夹版 → 在 exe 同级新建 PS5Hub-data 文件夹，统一放配置目录、存储文件、日志
// 绿色版目录不可写时（例如被放进 Program Files）退回 %LOCALAPPDATA%\PS5Hub，避免整个程序起不来。
static class AppPaths
{
    public static readonly string ExeDir;
    public static readonly bool IsGreen;
    public static readonly string DataRoot;
    public static readonly string WebViewDir;
    public static readonly string ConfigFile;
    public static readonly string LogFile;
    public static readonly string WindowStateFile;
    public static readonly string LegacyDataDir;

    static AppPaths()
    {
        ExeDir = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        // 单文件发布时 Assembly.Location 为空；绿色版有 PS5Hub.dll
        IsGreen = !string.IsNullOrEmpty(typeof(AppPaths).Assembly.Location) ||
                  File.Exists(Path.Combine(ExeDir, "PS5Hub.dll"));
        LegacyDataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PS5Hub");

        if (IsGreen)
        {
            var preferred = Path.Combine(ExeDir, "PS5Hub-data");
            DataRoot = EnsureWritable(preferred) ? preferred : LegacyDataDir;
        }
        else
        {
            DataRoot = LegacyDataDir;   // 单文件版：%LOCALAPPDATA%\PS5Hub
            try { Directory.CreateDirectory(DataRoot); } catch { }
        }

        WebViewDir = Path.Combine(DataRoot, "webview2");
        ConfigFile = Path.Combine(WebViewDir, "EBWebView", "Default", "Local Storage", "leveldb");
        LogFile = Path.Combine(DataRoot, "panel.log");
        WindowStateFile = Path.Combine(DataRoot, "window.json");
    }

    static bool EnsureWritable(string dir)
    {
        try
        {
            Directory.CreateDirectory(dir);
            var probe = Path.Combine(dir, ".ps5hub-write-test-" + Guid.NewGuid().ToString("N"));
            File.WriteAllText(probe, "");
            File.Delete(probe);
            return true;
        }
        catch { return false; }
    }

    // 配置迁移（只在目标 profile 还没有 EBWebView 时复制）：
    //   绿色版：从旧 %LOCALAPPDATA%\PS5Hub 搬到 exe 同级 PS5Hub-data；
    //   单文件版：v1.0.20 曾把数据放在 exe 同级，若 %LOCALAPPDATA% 里没有 profile 就搬回来。
    // 旧目录保留不动，作为升级时的备份；程序之后只读写目标位置。
    public static void MigrateLegacyLocalAppData()
    {
        try
        {
            if (IsGreen)
            {
                if (string.Equals(DataRoot, LegacyDataDir, StringComparison.OrdinalIgnoreCase)) return;
                var oldWebView = Path.Combine(LegacyDataDir, "webview2");
                var newProfile = Path.Combine(WebViewDir, "EBWebView");
                if (Directory.Exists(oldWebView) && !Directory.Exists(newProfile))
                {
                    CopyDir(oldWebView, WebViewDir);
                    Log.Write("migrated legacy webview2 profile to " + WebViewDir);
                }
                CopyFileIfMissing(Path.Combine(LegacyDataDir, "window.json"), WindowStateFile);
                CopyFileIfMissing(Path.Combine(LegacyDataDir, "panel.log"), LogFile);
                return;
            }

            // 单文件版：把 v1.0.20 留在 exe 同级的数据搬回 %LOCALAPPDATA%\PS5Hub
            var portableProfile = Path.Combine(ExeDir, "webview2");
            var localProfile = Path.Combine(WebViewDir, "EBWebView");
            if (Directory.Exists(portableProfile) && !Directory.Exists(localProfile))
            {
                CopyDir(portableProfile, WebViewDir);
                Log.Write("migrated portable webview2 profile back to " + WebViewDir);
            }
            CopyFileIfMissing(Path.Combine(ExeDir, "window.json"), WindowStateFile);
            CopyFileIfMissing(Path.Combine(ExeDir, "panel.log"), LogFile);
        }
        catch (Exception ex)
        {
            Log.Write("portable data migration failed: " + ex.Message);
        }
    }

    static void CopyFileIfMissing(string src, string dst)
    {
        try
        {
            if (File.Exists(src) && !File.Exists(dst))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                File.Copy(src, dst);
            }
        }
        catch { }
    }

    static void CopyDir(string src, string dst)
    {
        Directory.CreateDirectory(dst);
        foreach (var dir in Directory.GetDirectories(src, "*", SearchOption.AllDirectories))
        {
            var rel = Path.GetRelativePath(src, dir);
            Directory.CreateDirectory(Path.Combine(dst, rel));
        }
        foreach (var file in Directory.GetFiles(src, "*", SearchOption.AllDirectories))
        {
            var rel = Path.GetRelativePath(src, file);
            var target = Path.Combine(dst, rel);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.Copy(file, target, true);
        }
    }
}
