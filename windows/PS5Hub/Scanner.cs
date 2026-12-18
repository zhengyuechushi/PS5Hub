using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;

namespace PS5Hub;

sealed class ScanPort
{
    public int Port;
    public string Title = "";
    public string Server = "";
    public string Icon = "";
    public bool NoHttp;
}

sealed class ScanHost
{
    public string Ip = "";
    public string Mac = "";
    public List<ScanPort> Ports = new();
}

sealed class ScanResult
{
    public string Subnet = "";
    public List<ScanHost> Hosts = new();
    public int Ms;
}

// 端口扫描 + 页面识别。规则逐条对齐旧 ps5hub.ps1（v1.0.17），
// 界面无需改动，/api/scan 的 JSON 结构与语义保持一致。
static class Scanner
{
    const int ConnectTimeoutMs = 280;

    static readonly HttpClient Http = CreateHttp();

    static HttpClient CreateHttp()
    {
        var handler = new SocketsHttpHandler
        {
            UseProxy = false,
            AllowAutoRedirect = true,
            MaxAutomaticRedirections = 2,
            AutomaticDecompression = DecompressionMethods.All,
            ConnectTimeout = TimeSpan.FromMilliseconds(1200),
            PooledConnectionLifetime = TimeSpan.FromMinutes(1),
        };
        return new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
    }

    public static (string Ip, int Prefix)? GetLanIPv4()
    {
        (string Ip, int Prefix)? best = null;
        int bestScore = -1;
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up) continue;
                if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                var props = ni.GetIPProperties();
                bool hasGw = props.GatewayAddresses.Count > 0;
                foreach (var ua in props.UnicastAddresses)
                {
                    if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    var ip = ua.Address.ToString();
                    if (ip.StartsWith("127.") || ip.StartsWith("169.254.")) continue;
                    var mask = ua.IPv4Mask;
                    if (mask == null) continue;
                    int prefix = 0;
                    foreach (var b in mask.GetAddressBytes())
                    {
                        int v = b;
                        while (v > 0) { prefix++; v &= v - 1; }
                    }
                    int score = 0;
                    if (hasGw) score += 10;
                    if (ip.StartsWith("192.168.") || ip.StartsWith("10.") || ip.StartsWith("172.")) score += 5;
                    if (prefix == 24) score += 3;
                    if (best == null || score > bestScore)
                    {
                        best = (ip, prefix);
                        bestScore = score;
                    }
                }
            }
        }
        catch { }
        return best;
    }

    static string[] GetSubnetHosts(string lanIp)
    {
        var parts = lanIp.Split('.');
        var baseIp = parts[0] + "." + parts[1] + "." + parts[2];
        var list = new List<string>(254);
        for (int i = 1; i <= 254; i++)
        {
            var h = baseIp + "." + i;
            if (h != lanIp) list.Add(h);
        }
        return list.ToArray();
    }

    static Dictionary<string, string> GetArpMap()
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            var psi = new ProcessStartInfo("arp", "-a")
            {
                RedirectStandardOutput = true,
                UseShellExecute = false,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
            };
            using var p = Process.Start(psi);
            if (p == null) return map;
            var raw = p.StandardOutput.ReadToEnd();
            if (!p.WaitForExit(2000)) { try { p.Kill(); } catch { } }
            foreach (Match m in Regex.Matches(raw, @"(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})"))
                map[m.Groups[1].Value] = m.Groups[2].Value.ToUpperInvariant();
        }
        catch { }
        return map;
    }

    // 先用 UDP 包逼内核解析邻居，再按 ARP 表缩范围；一条都摸不到就由调用方退回全扫。
    static string[] GetArpLiveHosts(string[] ips, int waitMs)
    {
        UdpClient udp = null;
        try
        {
            var one = new byte[] { 0 };
            foreach (var ip in ips)
            {
                try
                {
                    udp ??= new UdpClient();
                    try { udp.Client.IOControl(unchecked((IOControlCode)(-1744830452)), new byte[4], null); } catch { }
                    udp.Send(one, 1, ip, 9);
                }
                catch
                {
                    try { udp?.Close(); } catch { }
                    udp = null;
                }
            }
        }
        finally
        {
            try { udp?.Close(); } catch { }
        }

        var deadline = DateTime.UtcNow.AddMilliseconds(waitMs);
        var map = new Dictionary<string, string>();
        int prev = -1, stable = 0;
        while (DateTime.UtcNow < deadline)
        {
            Thread.Sleep(110);
            map = GetArpMap();
            if (map.Count == prev)
            {
                stable++;
                if (stable >= 2) break;
            }
            else stable = 0;
            prev = map.Count;
        }

        var want = new HashSet<string>(ips);
        var live = new List<string>();
        foreach (var kv in map)
        {
            if (kv.Value == "00-00-00-00-00-00" || kv.Value == "FF-FF-FF-FF-FF-FF") continue;
            if (want.Contains(kv.Key)) live.Add(kv.Key);
        }
        return live.ToArray();
    }

    static Dictionary<string, List<int>> ProbePorts(string[] ips, int[] ports, int timeoutMs)
    {
        var res = new Dictionary<string, List<int>>();
        foreach (var ip in ips) res[ip] = new List<int>();

        var pairs = new List<(string Ip, int Port)>(ips.Length * ports.Length);
        foreach (var ip in ips)
            foreach (var p in ports) pairs.Add((ip, p));
        if (pairs.Count == 0) return res;

        const int chunkSize = 256;
        for (int i = 0; i < pairs.Count; i += chunkSize)
        {
            int count = Math.Min(chunkSize, pairs.Count - i);
            var clients = new TcpClient[count];
            var tasks = new Task[count];
            for (int k = 0; k < count; k++)
            {
                var c = new TcpClient();
                clients[k] = c;
                var pair = pairs[i + k];
                try { tasks[k] = c.ConnectAsync(pair.Ip, pair.Port); }
                catch { tasks[k] = Task.CompletedTask; }
                // 超时未完成的连接会被 Close 打断并 fault，这里观察掉异常
                var t = tasks[k];
                _ = t.ContinueWith(x => { _ = x.Exception; }, TaskContinuationOptions.OnlyOnFaulted);
            }
            try { Task.WaitAll(tasks, timeoutMs); } catch { }
            for (int k = 0; k < count; k++)
            {
                if (tasks[k] != null && tasks[k].IsCompletedSuccessfully && clients[k].Connected)
                    res[pairs[i + k].Ip].Add(pairs[i + k].Port);
                try { clients[k].Close(); } catch { }
            }
        }
        return res;
    }

    sealed class HttpInfo
    {
        public string Title = "";
        public string Server = "";
        public string Icon = "";
    }

    // 抓一个插件页的标题和图标声明。先按声明解编码，没有声明才在 utf-8 / GBK 里按替换符多寡选。
    static HttpInfo GetHttpInfo(string ip, int port, int timeoutMs)
    {
        try { return GetHttpInfoAsync(ip, port, timeoutMs).GetAwaiter().GetResult(); }
        catch { return null; }
    }

    static async Task<HttpInfo> GetHttpInfoAsync(string ip, int port, int timeoutMs)
    {
        var url = "http://" + ip + ":" + port + "/";
        using var cts = new CancellationTokenSource(timeoutMs);
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.TryAddWithoutValidation("User-Agent", "PS5Hub/1.0");
        req.Headers.TryAddWithoutValidation("Accept", "text/html,application/xhtml+xml,*/*");

        using var resp = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, cts.Token);
        var server = resp.Headers.TryGetValues("Server", out var sv) ? string.Join(",", sv) : "";
        var ctFull = resp.Content.Headers.ContentType?.ToString() ?? "";

        var ms = new MemoryStream();
        using (var st = await resp.Content.ReadAsStreamAsync(cts.Token))
        {
            var buf = new byte[8192];
            while (ms.Length < 65536)
            {
                int n = await st.ReadAsync(buf, 0, buf.Length, cts.Token);
                if (n <= 0) break;
                ms.Write(buf, 0, n);
            }
        }
        var bytes = ms.ToArray();
        if (bytes.Length == 0) return new HttpInfo { Server = server };

        // 编码判定：声明优先；没有声明才双解、按替换符占比选
        var charset = "";
        var cm = Regex.Match(ctFull, @"(?i)charset\s*=\s*[""']?([\w\-]+)");
        if (cm.Success) charset = cm.Groups[1].Value;
        if (string.IsNullOrEmpty(charset))
        {
            var head = Encoding.ASCII.GetString(bytes, 0, Math.Min(4096, bytes.Length));
            var mm = Regex.Match(head, @"(?i)<meta[^>]*?charset\s*=\s*[""']?([\w\-]+)");
            if (mm.Success) charset = mm.Groups[1].Value;
        }

        string txt = null;
        if (!string.IsNullOrEmpty(charset))
        {
            try { txt = Encoding.GetEncoding(charset).GetString(bytes); } catch { txt = null; }
        }
        if (txt == null)
        {
            var u8 = Encoding.UTF8.GetString(bytes);
            var gb = Encoding.GetEncoding(936).GetString(bytes);
            int u8Bad = u8.Count(ch => ch == '\uFFFD');
            int gbBad = gb.Count(ch => ch == '\uFFFD');
            txt = gbBad < u8Bad ? gb : u8;
        }
        txt = txt.TrimStart('\uFEFF');

        // 图标：整块取 <link ...> 再在标签内找 rel=icon 与 href（三种引号都认）。
        // 不能一条大正则直接抓 href：8998 那种带空格的 data URI 会被截断。
        var icon = "";
        foreach (Match lm in Regex.Matches(txt, @"(?is)<link\b[^>]*>"))
        {
            var tag = lm.Value;
            if (!Regex.IsMatch(tag, @"(?is)rel\s*=\s*[""']?[^""'>]*icon")) continue;
            var href = "";
            var hm = Regex.Match(tag, @"(?is)href\s*=\s*""([^""]*)""");
            if (hm.Success) href = hm.Groups[1].Value;
            if (string.IsNullOrEmpty(href))
            {
                hm = Regex.Match(tag, @"(?is)href\s*=\s*'([^']*)'");
                if (hm.Success) href = hm.Groups[1].Value;
            }
            if (string.IsNullOrEmpty(href))
            {
                hm = Regex.Match(tag, @"(?is)href\s*=\s*([^\s>]+)");
                if (hm.Success) href = hm.Groups[1].Value;
            }
            href = (href ?? "").Trim();
            if (!string.IsNullOrEmpty(href)) { icon = href; break; }
        }
        if (!string.IsNullOrEmpty(icon))
        {
            icon = WebUtility.HtmlDecode(icon);
            if (icon.StartsWith("data:", StringComparison.OrdinalIgnoreCase))
            {
                if (!Regex.IsMatch(icon, @"(?i)^data:image/")) icon = "";
                else if (icon.Length > 12000) icon = "";
            }
            else if (icon.Length > 160) icon = "";
            else
            {
                // 相对路径按页面最终地址解析，只存站内路径（不含 IP），换 IP 图标照样能用
                try
                {
                    var baseUri = resp.RequestMessage?.RequestUri ?? new Uri(url);
                    icon = new Uri(baseUri, icon).PathAndQuery;
                }
                catch { icon = ""; }
            }
        }

        var title = "";
        var tm = Regex.Match(txt, @"(?is)<title[^>]*>(.*?)</title>");
        if (tm.Success)
        {
            title = WebUtility.HtmlDecode(tm.Groups[1].Value);
            title = Regex.Replace(title, @"\s+", " ").Trim();
            if (title.Length > 120) title = title.Substring(0, 120);
        }
        return new HttpInfo { Title = title, Server = server, Icon = icon };
    }

    static void FaviconBatch(List<(string Ip, ScanPort Port)> items, int budgetMs)
    {
        using var cts = new CancellationTokenSource(budgetMs);
        var tasks = new Task<bool>[items.Count];
        for (int i = 0; i < items.Count; i++)
            tasks[i] = CheckFavicon(items[i].Ip, items[i].Port.Port, cts.Token);
        try { Task.WhenAll(tasks).Wait(budgetMs + 150); } catch { }
        for (int i = 0; i < items.Count; i++)
        {
            try { if (tasks[i].IsCompletedSuccessfully && tasks[i].Result) items[i].Port.Icon = "/favicon.ico"; }
            catch { }
        }
    }

    static async Task<bool> CheckFavicon(string ip, int port, CancellationToken ct)
    {
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, "http://" + ip + ":" + port + "/favicon.ico");
            req.Headers.TryAddWithoutValidation("User-Agent", "PS5Hub/1.0");
            req.Headers.TryAddWithoutValidation("Accept", "image/avif,image/webp,image/png,image/svg+xml,image/*,*/*;q=0.8");
            using var resp = await Http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
            var mediaType = resp.Content.Headers.ContentType?.MediaType ?? "";
            var buf = new byte[24];
            int n = 0;
            using (var st = await resp.Content.ReadAsStreamAsync(ct))
                n = await st.ReadAsync(buf, 0, buf.Length, ct);
            if (n >= 4)
            {
                if (buf[0] == 0 && buf[1] == 0 && buf[2] == 1 && buf[3] == 0) return true;          // .ico
                if (buf[0] == 0x89 && buf[1] == 0x50 && buf[2] == 0x4E && buf[3] == 0x47) return true; // .png
                if (buf[0] == 0xFF && buf[1] == 0xD8) return true;                                 // .jpg
                if (buf[0] == 0x47 && buf[1] == 0x49 && buf[2] == 0x46) return true;               // .gif
            }
            // 有的服务对不存在的路径也回 200+HTML 错误页，不能只看状态码
            if (n > 0 && Regex.IsMatch(mediaType, @"^\s*image/", RegexOptions.IgnoreCase)) return true;
            if (n > 0)
            {
                var head = Encoding.UTF8.GetString(buf, 0, n);
                if (head.Contains("<svg", StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }
        catch { return false; }
    }

    public static ScanResult Scan(string onlyIp, int[] ports)
    {
        var sw = Stopwatch.StartNew();
        var lan = GetLanIPv4();

        string[] targets;
        string subnet;
        if (!string.IsNullOrEmpty(onlyIp))
        {
            targets = new[] { onlyIp };
            subnet = onlyIp;
        }
        else
        {
            if (lan == null) throw new InvalidOperationException("No LAN IPv4 on this PC. Check the network cable / WiFi.");
            subnet = Regex.Replace(lan.Value.Ip, @"\.\d+$", ".0") + "/" + lan.Value.Prefix;
            targets = GetSubnetHosts(lan.Value.Ip);
        }

        var arpMap = GetArpMap();
        var probeTargets = targets;
        if (string.IsNullOrEmpty(onlyIp))
        {
            var live = GetArpLiveHosts(targets, 700);
            if (live.Length >= 1)
            {
                probeTargets = live;
                Log.Write($"arp prefilter   {live.Length}/{targets.Length} host(s) alive");
            }
            else Log.Write("arp prefilter   unusable, full sweep");
        }

        var openMap = ProbePorts(probeTargets, ports, ConnectTimeoutMs);

        var hosts = new List<ScanHost>();
        foreach (var ip in probeTargets)
        {
            if (!openMap.TryGetValue(ip, out var openPorts) || openPorts.Count == 0) continue;
            var arr = openPorts.Distinct().OrderBy(x => x).ToList();
            var portsOut = new List<ScanPort>();
            foreach (var p in arr)
            {
                var info = GetHttpInfo(ip, p, 1200);
                if (info == null) portsOut.Add(new ScanPort { Port = p, NoHttp = true });
                else portsOut.Add(new ScanPort { Port = p, Title = info.Title, Server = info.Server, Icon = info.Icon });
            }
            arpMap.TryGetValue(ip, out var mac);
            hosts.Add(new ScanHost { Ip = ip, Mac = mac ?? "", Ports = portsOut });
        }

        var needIcon = new List<(string, ScanPort)>();
        foreach (var h in hosts)
            foreach (var p in h.Ports)
                if (!p.NoHttp && string.IsNullOrEmpty(p.Icon)) needIcon.Add((h.Ip, p));
        if (needIcon.Count > 0) FaviconBatch(needIcon, 450);

        // 端口多的排前面：PS5 上通常不止一个插件在跑
        var list = hosts.OrderByDescending(h => h.Ports.Count).ToList();
        return new ScanResult { Subnet = subnet, Hosts = list, Ms = (int)sw.ElapsedMilliseconds };
    }
}
