using System.Diagnostics;
using System.Text;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace PS5Hub;

sealed class MainForm : Form
{
    readonly WebView2 _web = new();
    LocalServer _server;
    readonly Label _splash = new();

    public MainForm()
    {
        Text = "PS5 插件面板";
        Width = 1180;
        Height = 800;
        MinimumSize = new Size(720, 480);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(0xf2, 0xf4, 0xf8);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        // 两个控件都铺满；页面加载完之前用 splash 遮住，加载完把 splash 收起。
        // 之前漏了 _web.Dock = Fill —— 页面其实加载成功了（日志有 page loaded），
        // 但 WebView2 控件本身是 0×0，屏幕上只剩表单浅色底，看着就是白屏。
        _web.Dock = DockStyle.Fill;
        Controls.Add(_web);

        _splash.Dock = DockStyle.Fill;
        _splash.TextAlign = ContentAlignment.MiddleCenter;
        _splash.Font = new Font("Microsoft YaHei UI", 11f);
        _splash.ForeColor = Color.FromArgb(0x11, 0x18, 0x20);
        _splash.Text = "正在启动 PS5 插件面板 …";
        Controls.Add(_splash);
        _splash.BringToFront();

        RestoreWindowState();

        Shown += async (_, _) => await StartAsync();
        FormClosing += (_, _) => SaveWindowState();
        FormClosed += (_, _) =>
        {
            try { _server?.Stop(); } catch { }
            try { _web.Dispose(); } catch { }
        };
    }

    async Task StartAsync()
    {
        try
        {
            AppPaths.MigrateLegacyLocalAppData();
            var dataDir = AppPaths.WebViewDir;
            Directory.CreateDirectory(dataDir);
            LegacyMigration.Migrate(dataDir);
            Log.Write("data root " + AppPaths.DataRoot + " (green=" + AppPaths.IsGreen + ")");

            string browserVersion;
            try { browserVersion = CoreWebView2Environment.GetAvailableBrowserVersionString(); }
            catch (Exception ex)
            {
                Log.Write("WebView2 runtime missing: " + ex.Message);
                PromptInstall(
                    "Microsoft Edge WebView2 运行时",
                    "https://developer.microsoft.com/microsoft-edge/webview2/",
                    "缺少系统组件 Microsoft Edge WebView2 运行时，面板界面无法显示。\r\n" +
                    "点击「是」打开微软官方下载页（Evergreen Runtime）；安装完成后请重新启动 PS5Hub。");
                return;
            }
            Log.Write("WebView2 runtime " + browserVersion);

            var envOpts = new CoreWebView2EnvironmentOptions();
            // 这台机器上 WebView2 的 GPU 合成不出画面（DOM 正常、CDP 截图正常，窗口就是白/底色）。
            // 页面是纯 HTML 面板，软件渲染完全够用，默认关掉 GPU 合成躲开这个坑；
            // 需要覆盖时用 PS5HUB_WV2_ARGS 显式传参。
            envOpts.AdditionalBrowserArguments = "--disable-gpu";
            var cdpPort = Environment.GetEnvironmentVariable("PS5HUB_CDP_PORT");
            var extraArgs = Environment.GetEnvironmentVariable("PS5HUB_WV2_ARGS");
            if (!string.IsNullOrEmpty(extraArgs)) envOpts.AdditionalBrowserArguments = extraArgs;
            if (!string.IsNullOrEmpty(cdpPort) && int.TryParse(cdpPort, out var cdpNum) && cdpNum > 0 && cdpNum < 65536)
            {
                var dbg = "--remote-debugging-port=" + cdpNum;
                envOpts.AdditionalBrowserArguments = string.IsNullOrEmpty(envOpts.AdditionalBrowserArguments)
                    ? dbg : envOpts.AdditionalBrowserArguments + " " + dbg;
                Log.Write("debugging port " + cdpNum + " enabled via PS5HUB_CDP_PORT");
            }
            if (!string.IsNullOrEmpty(envOpts.AdditionalBrowserArguments))
                Log.Write("WebView2 args: " + envOpts.AdditionalBrowserArguments);
            var env = await CoreWebView2Environment.CreateAsync(null, dataDir, envOpts);
            await _web.EnsureCoreWebView2Async(env);

            var core = _web.CoreWebView2;
            try
            {
                Log.Write("web control visible=" + _web.Visible + " size=" + _web.Size +
                          " createHandle=" + _web.IsHandleCreated);
            }
            catch (Exception ex) { Log.Write("controller info failed: " + ex.Message); }
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.AreDefaultContextMenusEnabled = true;
            core.Settings.IsZoomControlEnabled = false;
            // 面板窗口不需要任何扩展/同步，WebView2 本身也没有，旧版迅雷扩展接管下载的问题自然消失

            // window.open(..., '_blank') → 交给系统默认浏览器（标签栏右侧 ↗ 的兜底路径）
            core.NewWindowRequested += (_, e) =>
            {
                e.Handled = true;
                OpenExternal(e.Uri);
            };
            core.NavigationCompleted += (_, e) =>
            {
                if (e.IsSuccess)
                {
                    Log.Write("page loaded");
                    HideSplash();
                }
                else
                {
                    Log.Write("page nav failed: " + e.WebErrorStatus);
                    _splash.Text = "页面加载失败：" + e.WebErrorStatus + "\r\n日志：" + LogPath();
                    _splash.Visible = true;
                    _splash.BringToFront();
                }
            };
            // 旧入口的图标指向已关机的 PS5 时，<img> 要等 TCP 超时，load 事件可能拖 20 秒。
            // DOM 一就绪就撤掉启动遮罩，让用户马上看到面板自己的「正在连接…」画面。
            core.DOMContentLoaded += (_, _) =>
            {
                Log.Write("dom ready");
                HideSplash();
            };

            _server = new LocalServer(AppInfo.Version);
            _server.Start();
            Log.Write("local server " + _server.BaseUrl);
            core.Navigate(_server.BaseUrl);
        }
        catch (Exception ex)
        {
            Log.Write("startup failed: " + ex);
            Fail("启动失败：" + ex.Message);
        }
    }

    void Fail(string msg)
    {
        if (IsDisposed) return;
        MessageBox.Show(this, msg + "\r\n\r\n日志：" + LogPath(), "PS5Hub", MessageBoxButtons.OK, MessageBoxIcon.Error);
        BeginInvoke(new Action(Close));
    }

    // 缺少环境包时：弹窗说明 + 提供官方下载入口（点「是」用默认浏览器打开），安装后重启即可。
    void PromptInstall(string name, string url, string detail)
    {
        if (IsDisposed) return;
        var r = MessageBox.Show(this,
            detail + "\r\n\r\n官方下载页：" + url + "\r\n\r\n现在打开官方下载页吗？",
            "PS5Hub - 缺少 " + name,
            MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
        if (r == DialogResult.Yes)
        {
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
            catch (Exception ex) { Log.Write("open download page failed: " + ex.Message); }
        }
        try { BeginInvoke(new Action(Close)); } catch { }
    }

    static string LogPath() => AppPaths.LogFile;

    void HideSplash()
    {
        if (_splash.Visible) _splash.Visible = false;
        _web.BringToFront();
    }

    static void OpenExternal(string url)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(url)) return;
            if (url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                url.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
            }
        }
        catch (Exception ex) { Log.Write("open external failed: " + ex.Message); }
    }

    void RestoreWindowState()
    {
        try
        {
            var file = AppPaths.WindowStateFile;
            if (!File.Exists(file)) return;
            var st = JsonSerializer.Deserialize<WindowPlacement>(File.ReadAllText(file, Encoding.UTF8));
            if (st == null || st.Width < 400 || st.Height < 300) return;
            var rect = new Rectangle(st.Left, st.Top, st.Width, st.Height);
            bool visible = Screen.AllScreens.Any(s => s.WorkingArea.IntersectsWith(rect));
            if (!visible) return;
            StartPosition = FormStartPosition.Manual;
            Bounds = rect;
            if (st.Maximized) WindowState = FormWindowState.Maximized;
        }
        catch { }
    }

    void SaveWindowState()
    {
        try
        {
            var file = AppPaths.WindowStateFile;
            var b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
            var st = new WindowPlacement { Left = b.Left, Top = b.Top, Width = b.Width, Height = b.Height, Maximized = WindowState == FormWindowState.Maximized };
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            File.WriteAllText(file, JsonSerializer.Serialize(st), Encoding.UTF8);
        }
        catch { }
    }

    sealed class WindowPlacement
    {
        public int Left { get; set; }
        public int Top { get; set; }
        public int Width { get; set; }
        public int Height { get; set; }
        public bool Maximized { get; set; }
    }
}
