using System.Reflection;

namespace PS5Hub;

static class WebContent
{
    const string ResourceName = "PS5Hub.web.index.html";
    static byte[] _embedded;

    // 绿色版：exe 旁边的 web\index.html 优先（改完刷新就生效）；
    // 单文件版：读内嵌资源，不依赖任何外部文件。
    public static byte[] Load()
    {
        var ext = Path.Combine(AppContext.BaseDirectory, "web", "index.html");
        if (File.Exists(ext)) return File.ReadAllBytes(ext);
        if (_embedded == null)
        {
            using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(ResourceName);
            if (s == null) throw new FileNotFoundException("web/index.html missing (embedded resource not found)");
            using var ms = new MemoryStream();
            s.CopyTo(ms);
            _embedded = ms.ToArray();
        }
        return _embedded;
    }
}
