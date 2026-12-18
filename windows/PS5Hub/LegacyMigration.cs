namespace PS5Hub;

// 旧版是 Edge --app + 独立 user-data-dir（%LOCALAPPDATA%\PS5Hub\appwin），
// 入口列表存在那个 profile 的 localStorage（ps5hub.v1）里。
// WebView2 的配置目录结构是 <userDataFolder>\EBWebView\Default\Local Storage\leveldb，
// 首次启动时把旧 leveldb 整体搬过去，用户不用重配入口。
static class LegacyMigration
{
    public static void Migrate(string userDataFolder)
    {
        try
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var marker = Path.Combine(userDataFolder, ".legacy-imported");
            var oldLevel = Path.Combine(local, "PS5Hub", "appwin", "Default", "Local Storage", "leveldb");
            var newLevel = Path.Combine(userDataFolder, "EBWebView", "Default", "Local Storage", "leveldb");
            if (File.Exists(marker) || Directory.Exists(newLevel) || !Directory.Exists(oldLevel)) return;

            Directory.CreateDirectory(newLevel);
            var files = Directory.GetFiles(oldLevel);
            foreach (var f in files)
                File.Copy(f, Path.Combine(newLevel, Path.GetFileName(f)), true);
            Directory.CreateDirectory(userDataFolder);
            File.WriteAllText(marker, DateTime.Now.ToString("o"));
            Log.Write("migrated legacy localStorage from appwin profile (" + files.Length + " files)");
        }
        catch (Exception ex)
        {
            Log.Write("legacy migration failed: " + ex.Message);
        }
    }
}
