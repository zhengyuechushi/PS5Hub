using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;

namespace PS5Hub;

// 只监听 127.0.0.1 的本地静态 + API 服务，端口与 v1.0.17 一致（8799 起，最多后移 12 个）。
// 旧脚本靠心跳静默自己退出；exe 里窗口一关进程就结束，所以 /api/beat、/api/bye 仍应答但不触发停机。
sealed class LocalServer : IDisposable
{
    public const int DefaultPort = 8799;
    const int PortSpan = 12;

    readonly string _ver;
    TcpListener _listener;
    CancellationTokenSource _cts = new();
    volatile bool _stopping;
    string _lanIp = "n/a";
    string _subnet = "";
    string _configDir = "";
    string _configFile = "";
    string _logFile = "";

    public int Port { get; private set; }
    public string BaseUrl => "http://127.0.0.1:" + Port + "/";

    public LocalServer(string ver)
    {
        _ver = ver;
    }

    public void Start()
    {
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);

        var lan = Scanner.GetLanIPv4();
        if (lan != null)
        {
            _lanIp = lan.Value.Ip;
            _subnet = Regex.Replace(_lanIp, @"\.\d+$", ".0") + "/" + lan.Value.Prefix;
        }
        _configDir = AppPaths.WebViewDir;
        _configFile = AppPaths.ConfigFile;
        _logFile = AppPaths.LogFile;

        for (int p = DefaultPort; p < DefaultPort + PortSpan; p++)
        {
            try
            {
                var l = new TcpListener(IPAddress.Loopback, p);
                l.Start();
                _listener = l;
                Port = p;
                break;
            }
            catch
            {
                Log.Write("Port " + p + " busy, trying next.");
            }
        }
        if (_listener == null)
            throw new InvalidOperationException("No free local port in 8799-8811. Another program is holding all of them.");

        Log.Write("---- PS5Hub " + _ver + " start (exe) port " + Port + " ----");
        _ = Task.Run(AcceptLoop);
    }

    async Task AcceptLoop()
    {
        while (!_stopping)
        {
            TcpClient client;
            try { client = await _listener.AcceptTcpClientAsync(_cts.Token); }
            catch { break; }
            _ = Task.Run(() => HandleClient(client));
        }
    }

    void HandleClient(TcpClient client)
    {
        using (client)
        {
            try
            {
                client.ReceiveTimeout = 5000;
                client.SendTimeout = 5000;
                var stream = client.GetStream();
                var line = ReadRequestLine(stream);
                if (line == null) return;

                var m = Regex.Match(line, @"^[A-Z]+\s+(\S+)");
                if (!m.Success) { SendText(stream, 400, "text/plain; charset=utf-8", "bad request"); return; }
                var full = m.Groups[1].Value;
                var path = full;
                var qm = "";
                var qi = full.IndexOf('?');
                if (qi >= 0) { path = full.Substring(0, qi); qm = full.Substring(qi + 1); }

                if (path == "/" || path == "/index.html")
                {
                    SendBytes(stream, 200, "text/html; charset=utf-8", WebContent.Load());
                }
                else if (path == "/api/ping")
                {
                    SendText(stream, 200, "application/json; charset=utf-8",
                        "{\"ok\":true,\"app\":\"ps5hub\",\"ver\":" + JStr(_ver) +
                        ",\"lanIp\":" + JStr(_lanIp) + ",\"subnet\":" + JStr(_subnet) +
                        ",\"configDir\":" + JStr(_configDir) + ",\"configFile\":" + JStr(_configFile) +
                        ",\"logFile\":" + JStr(_logFile) + "}");
                }
                else if (path == "/api/scan")
                {
                    HandleScan(stream, qm);
                }
                else if (path == "/api/beat" || path == "/api/bye" || path == "/api/quit")
                {
                    SendText(stream, 200, "application/json; charset=utf-8", "{\"ok\":true}");
                    if (path == "/api/quit") _ = Task.Run(Stop);
                }
                else
                {
                    SendText(stream, 404, "text/plain; charset=utf-8", "not found");
                }
            }
            catch (Exception ex)
            {
                Log.Write("req error: " + ex.Message);
            }
        }
    }

    void HandleScan(NetworkStream stream, string query)
    {
            // 与 web/index.html 的 DEFAULT_PORTS 保持一致（v1.0.24：加 ShadowMount+ Library 10101）
            var ports = new[] { 8084, 8888, 8080, 7070, 8081, 8082, 5905, 8844, 9999, 17382, 2878, 9091, 7777, 12800, 8585, 8520, 4444, 6769, 7788, 8097, 8833, 10101 };
        var onlyIp = "";
        try
        {
            foreach (var kv in query.Split('&'))
            {
                if (string.IsNullOrEmpty(kv)) continue;
                var idx = kv.IndexOf('=');
                if (idx < 0) continue;
                var key = kv.Substring(0, idx);
                var val = kv.Substring(idx + 1);
                if (key == "ports")
                {
                    // 面板用 encodeURIComponent 拼参数，逗号会变成 %2C：必须先解码再切
                    var raw = val;
                    try { raw = Uri.UnescapeDataString(raw); } catch { }
                    var tmp = new List<int>();
                    foreach (var x in Regex.Split(raw, @"[,\s]+"))
                    {
                        if (int.TryParse(x, out var v) && v > 0 && v < 65536) tmp.Add(v);
                    }
                    if (tmp.Count > 0) ports = tmp.Take(48).ToArray();
                }
                else if (key == "ip")
                {
                    var cand = val;
                    try { cand = Uri.UnescapeDataString(cand); } catch { }
                    if (Regex.IsMatch(cand, @"^\d{1,3}(\.\d{1,3}){3}$")) onlyIp = cand;
                }
            }

            var where = string.IsNullOrEmpty(onlyIp) ? "whole /24 (arp prefilter)" : onlyIp;
            Log.Write("scan start  ip=" + where + "  ports=" + string.Join(",", ports));
            var r = Scanner.Scan(onlyIp, ports);
            Log.Write($"scan done   {r.Hosts.Count} host(s) with open ports, {r.Ms} ms");
            SendText(stream, 200, "application/json; charset=utf-8", BuildScanJson(r));
        }
        catch (Exception ex)
        {
            Log.Write("scan ERROR: " + ex.Message);
            SendText(stream, 200, "application/json; charset=utf-8",
                "{\"ok\":false,\"error\":" + JStr(ex.Message) + "}");
        }
    }

    internal static string BuildScanJson(ScanResult r)
    {
        var sb = new StringBuilder();
        sb.Append("{\"ok\":true,\"subnet\":").Append(JStr(r.Subnet));
        sb.Append(",\"ms\":").Append(r.Ms);
        sb.Append(",\"hosts\":[");
        bool first = true;
        foreach (var h in r.Hosts)
        {
            if (!first) sb.Append(',');
            first = false;
            sb.Append("{\"ip\":").Append(JStr(h.Ip));
            sb.Append(",\"mac\":").Append(JStr(h.Mac));
            sb.Append(",\"ports\":[");
            bool f2 = true;
            foreach (var p in h.Ports)
            {
                if (!f2) sb.Append(',');
                f2 = false;
                sb.Append("{\"port\":").Append(p.Port);
                sb.Append(",\"title\":").Append(JStr(p.Title));
                sb.Append(",\"server\":").Append(JStr(p.Server));
                sb.Append(",\"icon\":").Append(JStr(p.Icon));
                if (p.NoHttp) sb.Append(",\"nohttp\":true");
                sb.Append('}');
            }
            sb.Append("]}");
        }
        sb.Append("]}");
        return sb.ToString();
    }

    static string JStr(string s)
    {
        if (s == null) return "\"\"";
        var sb = new StringBuilder(s.Length + 2);
        sb.Append('"');
        foreach (var ch in s)
        {
            switch (ch)
            {
                case '\\': sb.Append("\\\\"); break;
                case '"': sb.Append("\\\""); break;
                case '\r': case '\n': case '\t': sb.Append(' '); break;
                default:
                    if (ch >= 0x20) sb.Append(ch);
                    break;
            }
        }
        sb.Append('"');
        return sb.ToString();
    }

    static string ReadRequestLine(NetworkStream stream)
    {
        var ms = new MemoryStream();
        var buf = new byte[2048];
        while (ms.Length < 8192)
        {
            int n;
            try { n = stream.Read(buf, 0, buf.Length); } catch { break; }
            if (n <= 0) break;
            ms.Write(buf, 0, n);
            var s = Encoding.ASCII.GetString(ms.ToArray());
            int end = s.IndexOf("\r\n", StringComparison.Ordinal);
            if (end >= 0) return s.Substring(0, end);
            if (s.Contains("\n")) return s.Split('\n')[0].TrimEnd('\r');
            // 等完整请求头：地址请求行不会超过一行，这里等到 CRLFCRLF 或首个换行即可
            if (s.Contains("\r\n\r\n")) break;
        }
        var all = Encoding.ASCII.GetString(ms.ToArray());
        var nl = all.IndexOfAny(new[] { '\r', '\n' });
        return nl < 0 ? (all.Length == 0 ? null : all) : all.Substring(0, nl);
    }

    static void SendBytes(NetworkStream stream, int code, string ctype, byte[] body)
    {
        var reason = code == 200 ? "OK" : code == 404 ? "Not Found" : code == 400 ? "Bad Request" : "Error";
        var head = "HTTP/1.1 " + code + " " + reason + "\r\n" +
                   "Content-Type: " + ctype + "\r\n" +
                   "Content-Length: " + body.Length + "\r\n" +
                   "Cache-Control: no-store, no-cache\r\n" +
                   "X-Content-Type-Options: nosniff\r\n" +
                   "Connection: close\r\n\r\n";
        var hb = Encoding.ASCII.GetBytes(head);
        stream.Write(hb, 0, hb.Length);
        if (body.Length > 0) stream.Write(body, 0, body.Length);
        stream.Flush();
    }

    static void SendText(NetworkStream stream, int code, string ctype, string text)
        => SendBytes(stream, code, ctype, Encoding.UTF8.GetBytes(text));

    public void Stop()
    {
        if (_stopping) return;
        _stopping = true;
        try { _cts.Cancel(); } catch { }
        try { _listener?.Stop(); } catch { }
    }

    public void Dispose()
    {
        Stop();
        _cts.Dispose();
    }
}
