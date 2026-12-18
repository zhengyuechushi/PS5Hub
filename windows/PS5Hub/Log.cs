using System.Text;

namespace PS5Hub;

static class AppInfo
{
    public const string Version = "1.0.21";
}

static class Log
{
    static readonly object Gate = new();
    static string _path;

    public static void Init()
    {
        try
        {
            Directory.CreateDirectory(AppPaths.DataRoot);
            _path = AppPaths.LogFile;
            if (File.Exists(_path) && new FileInfo(_path).Length > 262144) File.Delete(_path);
        }
        catch { _path = null; }
    }

    public static void Write(string msg)
    {
        var line = "[" + DateTime.Now.ToString("HH:mm:ss") + "] " + msg;
        lock (Gate)
        {
            try { if (_path != null) File.AppendAllText(_path, line + Environment.NewLine, Encoding.UTF8); } catch { }
        }
    }
}
