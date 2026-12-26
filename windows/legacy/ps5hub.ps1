#Requires -Version 5.1
<#
  PS5Hub - local host for the PS5 plugin panel.
  Runs on in-box Windows PowerShell 5.1 (no runtime to install).
  Listens on 127.0.0.1 only -> no firewall prompt, no admin needed.
  ASCII-only on purpose: keeps the script safe under any console code page.
#>

param(
    [switch]$NoBrowser,      # serve only, no window (used by -SelfTest)
    [switch]$Browser,        # open the default browser instead of the app window
    [switch]$SelfTest,
    [string]$SelfTestIp = '',
    [string[]]$SelfTestPorts = @(),   # 只测这几个端口（排查单个插件时用），逗号分隔
    [switch]$Diagnose,         # 打印每个端口的编码判定中间值，排查乱码/名称异常时用
    [switch]$Hidden            # 由 PS5Hub.vbs 拉起：没有控制台，致命错误改用弹窗
)

$ErrorActionPreference = 'Stop'

$script:VER      = '1.0.25'
$script:HiddenMode = [bool]$Hidden
$script:PORT     = 8799
$script:Timeout  = 280     # per TCP connect attempt (ms)
$script:Running  = $true
$script:Diag     = [bool]$Diagnose   # 编码判定的诊断输出，默认关
$script:LogFile  = $null   # set in app mode so a hidden window still leaves a trace
$script:UiPid    = 0
$script:UiSince  = $null
$script:UiLastCheck = $null
$script:UiMiss   = 0

# 窗口存活判定（v1.0.11）：
# 以前靠"进程列表里还有没有 msedge"来判断窗口在不在。实测不可靠 —— Edge 关掉窗口后，
# 浏览器进程经常继续赖在后台（它要守着 user-data-dir，还有"启动加速"），
# 于是脚本永远认为"窗口还开着"，PowerShell 就永远不退出。
# 现在改成以页面心跳为准：页面每 3 秒报一次到，关窗口时还会发一个 bye。
$script:BeatSeen   = $false                # 页面报过心跳没有
$script:BeatLast   = [DateTime]::MinValue  # 最后一次心跳时间
$script:ByeAt      = $null                 # 页面发来 bye 的时间（关窗口 / 刷新都会发）
$script:BeatSilent = 120                   # 心跳静默多少秒算"窗口没了"（后台标签会被节流到 1 分钟一次）
$script:ByeGrace   = 2.5                    # 收到 bye 后再等几秒：刷新页面也会先 bye 后 beat

# ---------------------------------------------------------------- helpers

function Write-Log([string]$msg) {
    $t = (Get-Date).ToString('HH:mm:ss')
    $line = "[{0}] {1}" -f $t, $msg
    try { Write-Host $line } catch { }
    if ($script:LogFile) {
        try { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding utf8 } catch { }
    }
}

# 隐藏启动（PS5Hub.vbs）没有控制台，Read-Host 会无声无限等待，用户只看到"点了没反应"。
# 所以致命错误一律走这里：弹一个消息框，指到日志，然后退出。
function Stop-WithMessage([string]$msg) {
    Write-Log ('FATAL: ' + $msg)
    if ($script:HiddenMode) {
        try {
            $ws = New-Object -ComObject WScript.Shell
            $body = $msg + "`r`n`r`nLog: " + $script:LogFile
            [void]$ws.Popup($body, 0, 'PS5Hub', 16)
        } catch { }
        exit 1
    }
    Write-Host ''
    Write-Host ('  ERROR: ' + $msg) -ForegroundColor Red
    Write-Host ''
    Read-Host 'Press Enter to exit'
    exit 1
}

function Json-Str([string]$s) {
    if ($null -eq $s) { return '""' }
    $s = $s -replace '\\', '\\'
    $s = $s -replace '"', '\"'
    $s = $s -replace "`r", ' '
    $s = $s -replace "`n", ' '
    $s = $s -replace "`t", ' '
    $s = [regex]::Replace($s, '[\x00-\x1f]', '')
    return '"' + $s + '"'
}

function Get-ScriptRoot {
    if ($PSScriptRoot) { return $PSScriptRoot }
    return (Split-Path -Parent $MyInvocation.MyCommand.Definition)
}

function Resolve-WebFile {
    $root = Get-ScriptRoot
    $cands = @(
        (Join-Path (Split-Path $root -Parent) 'web\index.html'),
        (Join-Path (Split-Path (Split-Path $root -Parent) -Parent) 'web\index.html'),
        (Join-Path $root 'index.html'),
        (Join-Path $root '..\web\index.html')
    )
    foreach ($c in $cands) {
        if (Test-Path -LiteralPath $c) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return $null
}

# ---------------------------------------------------------------- network info

function Get-LanIPv4 {
    $best = $null
    foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($ni.OperationalStatus -ne 'Up') { continue }
        if ($ni.NetworkInterfaceType -eq 'Loopback') { continue }
        foreach ($ua in $ni.GetIPProperties().UnicastAddresses) {
            if ($ua.Address.AddressFamily -ne 'InterNetwork') { continue }
            $ip = $ua.Address.ToString()
            if ($ip.StartsWith('127.') -or $ip.StartsWith('169.254.')) { continue }
            $mask = $ua.IPv4Mask
            if ($null -eq $mask) { continue }
            $prefix = 0
            foreach ($b in $mask.GetAddressBytes()) {
                $v = [int]$b
                while ($v -gt 0) { $prefix++; $v = $v -band ($v - 1) }
            }
            $hasGw = $ni.GetIPProperties().GatewayAddresses.Count -gt 0
            $score = 0
            if ($hasGw) { $score += 10 }
            if ($ip.StartsWith('192.168.') -or $ip.StartsWith('10.') -or $ip.StartsWith('172.')) { $score += 5 }
            if ($prefix -eq 24) { $score += 3 }
            if ($null -eq $best -or $score -gt $best.Score) {
                $best = [pscustomobject]@{ IP = $ip; Prefix = $prefix; Score = $score }
            }
        }
    }
    return $best
}

function Get-SubnetHosts([string]$ip, [int]$prefix) {
    $parts = $ip.Split('.')
    # 只扫本机所在的 /24。前缀更短的网络（/23、/22）也只扫这一段，
    # 目的是把耗时压在 2 秒级，避免为了多出来的几十台设备等半分钟。
    $base = "$($parts[0]).$($parts[1]).$($parts[2])"
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = 1; $i -le 254; $i++) {
        $h = "${base}.$i"
        if ($h -ne $ip) { $out.Add($h) }
    }
    return , $out.ToArray()
}

function Get-ArpMap {
    $map = @{}
    try { $raw = & arp -a 2>$null } catch { return $map }
    foreach ($line in $raw) {
        $m = [regex]::Match($line, '(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})')
        if ($m.Success) { $map[$m.Groups[1].Value] = $m.Groups[2].Value.ToUpper() }
    }
    return $map
}

# 用 ARP 先摸一遍"这台网段里到底有哪些设备活着"。
#
# 为什么值得多这一步：TCP 探测一台不存在的机器要等满 timeout(280ms)，
# /24 里绝大多数 IP 是空的 —— 253 台 × 18 端口 = 4554 次连接，其中 4400 多次是必然失败的超时，
# 实测 6.4 秒全花在这上面。而 ARP 是二层协议，同一个交换机/WiFi 下的活设备几毫秒就应答，
# 空 IP 只会在系统里留个 Incomplete（arp -a 不显示），253 个包发完 300-500ms 收工。
#
# 做法：对每个 IP 发一个 UDP 包（端口随便挑个没人用的），目的不是传数据，
# 是逼内核去解析这个 IP 的 MAC —— 解析成功 ARP 表里就有它，失败就什么都没有。
# 这不等于"端口开着"，所以后面还是要用 TCP 真探一遍端口，这里只负责砍掉大部分空 IP。
function Get-ArpLiveHosts([string[]]$ips, [int]$waitMs) {
    $udp = $null
    try {
        foreach ($ip in $ips) {
            if ($null -eq $udp) {
                try { $udp = New-Object System.Net.Sockets.UdpClient }
                catch { return $null }
                # 关掉"ICMP 端口不可达 -> 下次 send 报 10054"这个坑，否则发到活设备上会把 socket 打废
                try { [void]$udp.Client.IOControl(-1744830452, [byte[]](0, 0, 0, 0), $null) } catch { }
            }
            try {
                $b = [byte[]](0)
                [void]$udp.Send($b, 1, $ip, 9)
            } catch {
                try { $udp.Close() } catch { }
                $udp = $null      # 下次循环重建 socket
            }
        }
    } finally {
        if ($null -ne $udp) { try { $udp.Close() } catch { } }
    }

    # 轮询到"连续两轮数量不再增长"就收工：真机应答 ARP 是毫秒级，
    # 等两轮只是给慢速 WiFi 留点余量，不用把 700ms 傻等完
    $deadline = (Get-Date).AddMilliseconds($waitMs)
    $map = @{}
    $prev = -1
    $stable = 0
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 110
        $map = Get-ArpMap
        if ($map.Count -eq $prev) {
            $stable++
            if ($stable -ge 2) { break }
        } else {
            $stable = 0
        }
        $prev = $map.Count
    }

    $live = New-Object System.Collections.Generic.List[string]
    $want = @{}
    foreach ($ip in $ips) { $want[$ip] = 1 }
    foreach ($kv in $map.GetEnumerator()) {
        $mac = $kv.Value
        # 全 0 / 广播 / 组播的条目不是真设备
        if ($mac -eq '00-00-00-00-00-00' -or $mac -eq 'FF-FF-FF-FF-FF-FF') { continue }
        if ($want.ContainsKey($kv.Key)) { $live.Add($kv.Key) }
    }
    return , $live.ToArray()
}

# ---------------------------------------------------------------- probing

function Invoke-PortProbe([string[]]$ips, [int[]]$ports, [int]$timeoutMs) {
    # returns hashtable:  ip -> int[] open ports
    $res = @{}
    $pairs = New-Object System.Collections.Generic.List[object]
    foreach ($ip in $ips) {
        foreach ($p in $ports) { $pairs.Add(@($ip, $p)) }
        $res[$ip] = New-Object System.Collections.Generic.List[int]
    }
    $pairs = $pairs.ToArray()
    $chunkSize = 256   # 一次发这么多 SYN，实机十几台设备 x 18 个端口一批就打完
    for ($i = 0; $i -lt $pairs.Count; $i += $chunkSize) {
        $end = [Math]::Min($i + $chunkSize - 1, $pairs.Count - 1)
        $chunk = $pairs[$i..$end]
        $clients = @()
        $tasks = @()
        foreach ($pr in $chunk) {
            # 用 TcpClient.ConnectAsync(host, port)：.NET Framework 的 Socket 没有 Task 版两参重载，
            # 直接调 Socket.ConnectAsync 只会命中 SocketAsyncEventArgs 那一版。
            $c = [System.Net.Sockets.TcpClient]::new()
            $clients += $c
            try { $tasks += $c.ConnectAsync([string]$pr[0], [int]$pr[1]) } catch { $tasks += $null }
        }
        $real = @($tasks | Where-Object { $null -ne $_ })
        if ($real.Count -gt 0) {
            try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]$real, $timeoutMs) } catch { }
        }
        for ($k = 0; $k -lt $clients.Count; $k++) {
            if ($null -ne $tasks[$k] -and $tasks[$k].Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion -and $clients[$k].Connected) {
                $res[[string]$chunk[$k][0]].Add([int]$chunk[$k][1])
            }
            try { $clients[$k].Close() } catch { }
        }
    }
    return $res
}

function Get-HttpInfo([string]$ip, [int]$port, [int]$timeoutMs) {
    $resp = $null
    try {
        # 用 HttpWebRequest 而不是裸 socket：它自动处理 gzip/deflate、chunked、编码和跳转。
        # 实测 PS5 的 Web File Manager(8888) 强制 gzip，且在 Accept-Encoding: identity 下照样压缩，
        # 裸 socket 读到的是压缩字节流，正则永远匹配不到 <title> —— 这就是"部分端口查不到名字"的原因。
        $url = 'http://' + $ip + ':' + $port + '/'
        $req = [System.Net.WebRequest]::CreateHttp($url)
        $req.Proxy = $null                  # 别让系统代理劫持局域网请求
        $req.Method = 'GET'
        $req.Timeout = $timeoutMs           # 连接 + 首字节的总超时
        $req.ReadWriteTimeout = $timeoutMs
        $req.UserAgent = 'PS5Hub/1.0'
        $req.Accept = 'text/html,application/xhtml+xml,*/*'
        $req.AllowAutoRedirect = $true
        $req.MaximumAutomaticRedirections = 2
        $req.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate

        $resp = $req.GetResponse()

        $server = ''
        try { $server = [string]$resp.Headers['Server'] } catch { }
        $ct = ''
        try { $ct = [string]$resp.Headers['Content-Type'] } catch { }

        # 最多读 64KB：标题一定在 <head> 靠前的位置
        $ms = New-Object System.IO.MemoryStream
        $st = $resp.GetResponseStream()
        $buf = New-Object byte[] 8192
        while ($ms.Length -lt 65536) {
            $n = $st.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $ms.Write($buf, 0, $n)
        }
        try { $st.Close() } catch { }
        $bytes = $ms.ToArray()
        if ($bytes.Length -eq 0) { return @{ Title = ''; Server = $server; Icon = '' } }

        # 编码判定：声明优先，猜只在没声明时做，而且按「替换符占比」而不是「有没有」。
        # 以前的写法是「只要文本里出现替换符就整段按 GBK 重解」——真机上 2878(Breeze) 就被这条
        # 判坏了：中文标题整段变成「椋庢墖鏇茬嚎」。声明了 utf-8 就照它解，绝不再猜。
        $charset = ''
        if ($ct -match '(?i)charset\s*=\s*["'']?([\w\-]+)') { $charset = $Matches[1] }
        if (-not $charset) {
            # 有些页面只在 <meta> 里声明。用 ASCII 扫前 4KB 就够，不会误解码。
            $head = [System.Text.Encoding]::ASCII.GetString($bytes, 0, [Math]::Min(4096, $bytes.Length))
            $mm = [regex]::Match($head, '(?i)<meta[^>]*?charset\s*=\s*["'']?([\w\-]+)')
            if ($mm.Success) { $charset = $mm.Groups[1].Value }
        }

        $txt = $null
        if ($charset) {
            try { $txt = [System.Text.Encoding]::GetEncoding($charset).GetString($bytes) } catch { $txt = $null }
        }
        $u8Bad = -1
        $gbBad = -1
        if ($null -eq $txt) {
            # 没有声明（或声明取不到）：两种都解一遍，谁的错误少用谁
            $u8 = [System.Text.Encoding]::UTF8.GetString($bytes)
            $gb = [System.Text.Encoding]::GetEncoding(936).GetString($bytes)
            $u8Bad = ([regex]::Matches($u8, [string][char]0xFFFD)).Count
            $gbBad = ([regex]::Matches($gb, [string][char]0xFFFD)).Count
            $txt = if ($gbBad -lt $u8Bad) { $gb } else { $u8 }
        }
        $txt = $txt -replace "^\uFEFF", ''
        if ($script:Diag) {
            Write-Log ("  [diag] {0}:{1} ct=[{2}] charset=[{3}] bytes={4} u8bad={5} gbbad={6}" -f $ip, $port, $ct, $charset, $bytes.Length, $u8Bad, $gbBad)
        }

        # 图标路径：不能写死 /favicon.ico —— 实测 8888 的 Web File Manager 用的是 /icon0.png。
        # rel 与 href 的先后顺序不固定，属性引号也可能省略。
        # 这里先整块取出 <link ...> 标签，再在标签内部找带 icon 的 rel 和它的 href：
        # 直接一条大正则抓 href 时用 [^"\s>]+ 收尾，遇到 **带空格的 data URI** 就断在第一个空格上
        # —— 8998（PrefBar）的 data:image/svg+xml,%3Csvg xmlns='...' 就是这么被截成
        # "data:image/svg+xml,%3Csvg" 的，浏览器解不出来，界面上永远只剩首字母。
        $icon = ''
        foreach ($lm in [regex]::Matches($txt, '(?is)<link\b[^>]*>')) {
            $tag = $lm.Value
            if ($tag -notmatch '(?is)rel\s*=\s*["'']?[^"''>]*icon') { continue }
            $href = ''
            $hm = [regex]::Match($tag, '(?is)href\s*=\s*"([^"]*)"')
            if ($hm.Success) { $href = $hm.Groups[1].Value }
            if (-not $href) {
                $hm = [regex]::Match($tag, "(?is)href\s*=\s*'([^']*)'")
                if ($hm.Success) { $href = $hm.Groups[1].Value }
            }
            if (-not $href) {
                $hm = [regex]::Match($tag, '(?is)href\s*=\s*([^\s>]+)')
                if ($hm.Success) { $href = $hm.Groups[1].Value }
            }
            $href = $href.Trim()
            if ($href) { $icon = $href; break }
        }
        if ($icon) {
            $icon = [System.Net.WebUtility]::HtmlDecode($icon)
            if ($icon.StartsWith('data:')) {
                # 2878(Breeze) 把图标内联成 data:image/svg+xml;base64,... 或
                # data:image/svg+xml,%3Csvg...（百分号编码）—— 图标就在 HTML 里，
                # 浏览器能显示正是因为这个。以前按「过长/非路径」一律丢掉，这里就永远只能显示首字母。
                # 原样保留给页面当 <img src>，反而比再发一次请求更省。
                if ($icon -notmatch '(?i)^data:image/') { $icon = '' }
                elseif ($icon.Length -gt 12000) { $icon = '' }
            } elseif ($icon.Length -gt 160) {
                $icon = ''
            } else {
                # 相对路径必须按「最终地址」解析：有的插件从 / 跳到 /web/，
                # 那 ./favicon.svg 指的是 /web/favicon.svg，按根目录拼会 404。
                # 只保留 PathAndQuery，主机端口交给页面用当前 IP 拼 —— PS5 换了 IP 也不会写死旧地址。
                try {
                    $baseUri = $null
                    try { $baseUri = $resp.ResponseUri } catch { }
                    if ($null -eq $baseUri) { $baseUri = [Uri]$url }
                    $icon = [System.Uri]::new($baseUri, $icon).PathAndQuery
                } catch {
                    $icon = ''
                }
            }
        }

        $title = ''
        $tm = [regex]::Match($txt, '(?is)<title[^>]*>(.*?)</title>')
        if ($tm.Success) {
            $title = [System.Net.WebUtility]::HtmlDecode($tm.Groups[1].Value)
            $title = ($title -replace '\s+', ' ').Trim()
            if ($title.Length -gt 120) { $title = $title.Substring(0, 120) }
        }
        return @{ Title = $title; Server = $server; Icon = $icon }
    } catch {
        return $null
    } finally {
        if ($null -ne $resp) { try { $resp.Close() } catch { } }
    }
}

# 浏览器能显示插件图标，靠的是「页面没声明就去要 /favicon.ico」这个默认行为。
# 2878 / 8998 这类页面压根不写 <link rel=icon>，只解析 HTML 永远拿不到图标，只能显示首字母。
# 这里补上同一条默认行为，并且只认真正的图片字节 —— 有的 PS5 服务对不存在的路径
# 也回 200 + HTML，光看状态码会把错误页当图标。
# 并发发一轮、总预算 450ms：不给每个端口都等一次超时，检测耗时不因此变慢。
function Invoke-FaviconBatch($items, [int]$budgetMs = 450) {
    if ($null -eq $items -or $items.Count -eq 0) { return }
    $pending = New-Object System.Collections.Generic.List[object]
    foreach ($it in $items) {
        try {
            $u = 'http://' + $it.ip + ':' + $it.port + '/favicon.ico'
            $r = [System.Net.WebRequest]::CreateHttp($u)
            $r.Proxy = $null
            $r.Method = 'GET'
            $r.Timeout = $budgetMs
            $r.ReadWriteTimeout = $budgetMs
            $r.UserAgent = 'PS5Hub/1.0'
            $r.Accept = 'image/avif,image/webp,image/png,image/svg+xml,image/*,*/*;q=0.8'
            $ar = $r.BeginGetResponse($null, $null)
            $pending.Add([pscustomobject]@{ obj = $it.obj; req = $r; ar = $ar })
        } catch { }
    }
    $deadline = (Get-Date).AddMilliseconds($budgetMs)
    foreach ($x in $pending) {
        $left = [int]($deadline - (Get-Date)).TotalMilliseconds
        if ($left -lt 15) { $left = 15 }
        if (-not $x.ar.AsyncWaitHandle.WaitOne($left, $false)) {
            try { $x.req.Abort() } catch { }
            continue
        }
        $resp = $null
        try {
            $resp = $x.req.EndGetResponse($x.ar)
            $ctype = ''
            try { $ctype = [string]$resp.Headers['Content-Type'] } catch { }
            $st = $resp.GetResponseStream()
            $buf = New-Object byte[] 24
            $n = $st.Read($buf, 0, $buf.Length)
            $hit = $false
            if ($n -ge 4) {
                $b0 = [int]$buf[0]; $b1 = [int]$buf[1]; $b2 = [int]$buf[2]; $b3 = [int]$buf[3]
                if ($b0 -eq 0 -and $b1 -eq 0 -and $b2 -eq 1 -and $b3 -eq 0) { $hit = $true }            # .ico
                elseif ($b0 -eq 0x89 -and $b1 -eq 0x50 -and $b2 -eq 0x4E -and $b3 -eq 0x47) { $hit = $true }  # .png
                elseif ($b0 -eq 0xFF -and $b1 -eq 0xD8) { $hit = $true }                               # .jpg
                elseif ($b0 -eq 0x47 -and $b1 -eq 0x49 -and $b2 -eq 0x46) { $hit = $true }             # .gif
            }
            if (-not $hit -and $n -gt 0 -and $ctype -match '(?i)^\s*image/') { $hit = $true }
            if (-not $hit -and $n -gt 0) {
                $head = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
                if ($head -match '(?i)<svg') { $hit = $true }
            }
            if ($hit) { $x.obj.icon = '/favicon.ico' }
        } catch {
        } finally {
            if ($null -ne $resp) { try { $resp.Close() } catch { } }
        }
    }
}

# ---------------------------------------------------------------- scan

function Invoke-Scan([string]$onlyIp, [int[]]$ports) {
    $t0 = Get-Date
    $lan = Get-LanIPv4

    if ($onlyIp) {
        # 用户点名了某台机器，只打它
        $targets = @($onlyIp)
        $subnet = $onlyIp
    } else {
        if ($null -eq $lan) { throw 'No LAN IPv4 on this PC. Check the network cable / WiFi.' }
        $subnet = ($lan.IP -replace '\.\d+$', '.0') + '/' + $lan.Prefix
        # 关键取舍：不做 ICMP 前置过滤。
        # PS5 上装了插件也常常不回 ping，用 ping 筛一遍会把整段判成"没有设备"。
        # 端口有响应才是唯一可信信号，所以直接对本机所在 /24 逐个端口试。
        $targets = Get-SubnetHosts $lan.IP $lan.Prefix
    }

    $arpMap = Get-ArpMap

    # ARP 预筛：先摸出网段里活着的设备，只对这几十台（而不是 253 台）探端口。
    # 安全阀：一条都没摸到就退回全扫 —— 绝不能因为 ARP 表读不出来就把整段判成空的。
    $probeTargets = $targets
    if (-not $onlyIp) {
        $live = Get-ArpLiveHosts $targets 700
        if ($null -ne $live -and $live.Count -ge 1) {
            $probeTargets = $live
            Write-Log ("arp prefilter   {0}/{1} host(s) alive" -f $live.Count, $targets.Count)
        } else {
            Write-Log 'arp prefilter   unusable, full sweep'
        }
    }

    $openMap = Invoke-PortProbe $probeTargets $ports $script:Timeout

    $hosts = New-Object System.Collections.Generic.List[object]
    foreach ($ip in $probeTargets) {
        $pl = $openMap[$ip]
        if ($null -eq $pl -or $pl.Count -eq 0) { continue }
        $arr = $pl.ToArray()
        [Array]::Sort($arr)

        $portsOut = New-Object System.Collections.Generic.List[object]
        foreach ($p in $arr) {
            $info = Get-HttpInfo $ip $p 1200
            $ttl = ''
            $srv = ''
            $icn = ''
            $nohttp = $false
            if ($null -ne $info) { $ttl = $info.Title; $srv = $info.Server; $icn = $info.Icon } else { $nohttp = $true }
            $portsOut.Add([pscustomobject]@{ port = $p; title = $ttl; server = $srv; icon = $icn; nohttp = $nohttp })
        }
        $mac = ''
        if ($arpMap.ContainsKey($ip)) { $mac = $arpMap[$ip] }
        $hosts.Add([pscustomobject]@{ ip = $ip; mac = $mac; ports = $portsOut.ToArray() })
    }

    # 网页应答了、但页面自己没声明图标的端口，统一补一次 /favicon.ico
    $needIcon = New-Object System.Collections.Generic.List[object]
    foreach ($h in $hosts) {
        foreach ($p in $h.ports) {
            if ($p.nohttp) { continue }
            if ($p.icon) { continue }
            $needIcon.Add([pscustomobject]@{ ip = $h.ip; port = $p.port; obj = $p })
        }
    }
    if ($needIcon.Count -gt 0) { Invoke-FaviconBatch $needIcon }

    # 端口多的排在前面：PS5 上通常不止一个插件在跑
    $list = @($hosts.ToArray())
    if ($list.Count -gt 1) {
        $list = @($list | Sort-Object -Property @{ Expression = { $_.ports.Count }; Descending = $true })
    }
    $ms = [int]((Get-Date) - $t0).TotalMilliseconds
    return @{ Subnet = $subnet; Hosts = $list; Ms = $ms }
}

function Build-ScanJson($result) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('{"ok":true,"subnet":').Append((Json-Str $result.Subnet))
    [void]$sb.Append(',"ms":').Append($result.Ms)
    [void]$sb.Append(',"hosts":[')
    $first = $true
    foreach ($h in $result.Hosts) {
        if (-not $first) { [void]$sb.Append(',') }
        $first = $false
        [void]$sb.Append('{"ip":').Append((Json-Str $h.ip))
        [void]$sb.Append(',"mac":').Append((Json-Str $h.mac))
        [void]$sb.Append(',"ports":[')
        $f2 = $true
        foreach ($p in $h.ports) {
            if (-not $f2) { [void]$sb.Append(',') }
            $f2 = $false
            [void]$sb.Append('{"port":').Append($p.port)
            [void]$sb.Append(',"title":').Append((Json-Str $p.title))
            [void]$sb.Append(',"server":').Append((Json-Str $p.server))
            [void]$sb.Append(',"icon":').Append((Json-Str $p.icon))
            if ($p.nohttp) { [void]$sb.Append(',"nohttp":true') }
            [void]$sb.Append('}')
        }
        [void]$sb.Append(']}')
    }
    [void]$sb.Append(']}')
    return $sb.ToString()
}

# ---------------------------------------------------------------- http

function Send-Bytes($stream, [int]$code, [string]$ctype, [byte[]]$body) {
    $reason = switch ($code) {
        200 { 'OK' }
        404 { 'Not Found' }
        500 { 'Internal Server Error' }
        default { 'OK' }
    }
    $head = "HTTP/1.1 $code $reason`r`n" +
            "Content-Type: $ctype`r`n" +
            "Content-Length: $($body.Length)`r`n" +
            "Cache-Control: no-store, no-cache`r`n" +
            "X-Content-Type-Options: nosniff`r`n" +
            "Connection: close`r`n`r`n"
    $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
    $stream.Write($hb, 0, $hb.Length)
    if ($body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
    $stream.Flush()
}

function Send-Text($stream, [int]$code, [string]$ctype, [string]$text) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    Send-Bytes $stream $code $ctype $bytes
}

function Read-Request($stream) {
    $ms = New-Object System.IO.MemoryStream
    $buf = New-Object byte[] 2048
    while ($ms.Length -lt 8192) {
        $n = 0
        try { $n = $stream.Read($buf, 0, $buf.Length) } catch { break }
        if ($n -le 0) { break }
        $ms.Write($buf, 0, $n)
        $s = [System.Text.Encoding]::ASCII.GetString($ms.ToArray())
        if ($s.Contains("`r`n`r`n")) { break }
    }
    $all = [System.Text.Encoding]::ASCII.GetString($ms.ToArray())
    if (-not $all) { return $null }
    $firstLine = ($all -split "`r`n")[0]
    return $firstLine
}

# ------------------------------------------------- standalone app window

# Minimal HTTP GET /api/ping against a local port, to answer "is this PS5Hub
# already running?". Done by hand instead of Invoke-WebRequest: no proxy
# lookup, no 5s default timeout, no IE engine on first call.
# Minimal HTTP GET /api/ping against a local port, to answer "is this PS5Hub
# already running?". Done by hand instead of Invoke-WebRequest: no proxy
# lookup, no 5s default timeout, no IE engine on first call.
# Connect uses ConnectAsync+Wait because a blocking Connect to a dead port on
# Windows can sit in SYN retransmit for ~2s -- 12 ports would cost 24s.
function Test-HubPort([int]$p, [int]$ms = 150) {
    $c = $null
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $ar = $c.BeginConnect('127.0.0.1', $p, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($ms, $false)) { return $false }
        $c.EndConnect($ar)
        $c.ReceiveTimeout = 800
        $s = $c.GetStream()
        $req = [Text.Encoding]::ASCII.GetBytes("GET /api/ping HTTP/1.1`r`nHost: 127.0.0.1`r`nConnection: close`r`n`r`n")
        $s.Write($req, 0, $req.Length)
        $s.Flush()
        $buf = New-Object byte[] 4096
        $n = $s.Read($buf, 0, $buf.Length)
        if ($n -le 0) { return $false }
        $txt = [Text.Encoding]::UTF8.GetString($buf, 0, $n)
        return ($txt -match '"app"\s*:\s*"ps5hub"')
    } catch {
        return $false
    } finally {
        if ($null -ne $c) { try { $c.Close() } catch { } }
    }
}

function Find-RunningHub {
    for ($p = $script:PORT; $p -lt ($script:PORT + 12); $p++) {
        if (Test-HubPort $p) { return $p }
    }
    return 0
}

function Find-Edge {
    $cand = @(
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\Application\msedge.exe')
    )
    foreach ($p in $cand) { if ($p -and (Test-Path $p)) { return $p } }
    return ''
}

# Chromium app window: no address bar, no tab strip, one taskbar button, and a
# private profile dir so it never merges into the user's normal browser session
# (that merge is exactly what made the old version feel like "just a tab").
function Start-AppWindow([string]$url) {
    if ($script:UseDefaultBrowser) {
        Start-Process $url
        return 0
    }
    $edge = Find-Edge
    if (-not $edge) {
        Write-Log 'Edge not found - falling back to the default browser'
        Start-Process $url
        return 0
    }
    $dir = Join-Path $env:LOCALAPPDATA 'PS5Hub\appwin'
    try {
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        $a = @(
            ('--app=' + $url),
            ('--user-data-dir=' + $dir),
            '--no-first-run',
            '--no-default-browser-check',
            # 这个窗口是壳，不需要任何扩展。实测该 profile 从 Microsoft 账号同步进了 20+ 个扩展，
            # 其中「迅雷下载助手 4.1.8」是启用状态，带 downloads + nativeMessaging：
            # 点下载它会取消浏览器自己的下载、把 URL 交给迅雷客户端，而迅雷拿井下地址
            # (192.168.x.x:端口) 下不动 —— 表现就是"下载被迅雷接管，然后失败"。
            '--disable-extensions',
            # 同步会把用户主浏览器的扩展再灌进来一次，壳里也不该有书签/历史，一并关掉。
            '--disable-sync',
            '--disable-features=msEdgeSidebarV2,msEdgeCollections',
            '--window-size=1180,800'
        )
        $p = Start-Process -FilePath $edge -ArgumentList $a -PassThru
        Write-Log ('app window started, pid ' + $p.Id)
        return $p.Id
    } catch {
        Write-Log ('app window failed: ' + $_.Exception.Message + ' - falling back to browser')
        Start-Process $url
        return 0
    }
}

# 进程活着 != 窗口还在。Edge 关掉最后一个窗口后，浏览器进程常常继续留着
# （守着 user-data-dir、后台模式、启动加速），MainWindowHandle 归零。
# 所以要问的是"有没有窗口"，不是"有没有进程"。
function Test-HasWindow([int]$procId) {
    if ($procId -le 0) { return $false }
    $pr = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($null -eq $pr) { return $false }
    return ($pr.MainWindowHandle -ne 0)
}

# Edge may hand the window to another process and let the one we started exit,
# so liveness is judged by "is there still an msedge with our --app URL" ——
# 但必须再确认它真有窗口。v1.0.10 只看进程，被后台残留的浏览器进程骗死，
# 关掉面板后 PowerShell 一直不退。
# CommandLine is empty for a few hundred ms right after spawn, which is why the
# caller also wants two consecutive misses before shutting the server down.
function Test-AppWindowAlive([string]$url) {
    if ($script:UiPid -gt 0) {
        if (Test-HasWindow $script:UiPid) { return $true }
    }
    try {
        # Only the browser process counts: renderers/gpu helpers also carry the
        # URL in their command line, and matching them would keep the panel
        # alive after the window is gone.
        $hits = Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction Stop |
                Where-Object {
                    $_.CommandLine -and
                    $_.CommandLine.Contains($url) -and
                    $_.CommandLine -notlike '*--type=*'
                }
        foreach ($h in @($hits)) {
            if (Test-HasWindow ([int]$h.ProcessId)) { return $true }
        }
        return $false
    } catch {
        return $true   # cannot tell -> keep serving instead of killing the panel
    }
}

function Get-AppWindowPid([string]$url) {
    try {
        $hits = Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction Stop |
                Where-Object {
                    $_.CommandLine -and
                    $_.CommandLine.Contains($url) -and
                    $_.CommandLine -notlike '*--type=*'
                }
        foreach ($h in @($hits)) {
            if (Test-HasWindow ([int]$h.ProcessId)) { return [int]$h.ProcessId }
        }
    } catch { }
    return 0
}

# Bring an already-open app window to the front. Done through the in-proc
# WScript.Shell COM object (AppActivate by pid) -- no window handles, no P/Invoke.
function Show-AppWindow([int]$procId) {
    try {
        $sh = New-Object -ComObject WScript.Shell
        return [bool]$sh.AppActivate($procId)
    } catch {
        Write-Log ('focus window failed: ' + $_.Exception.Message)
        return $false
    }
}

# ---------------------------------------------------------------- main

# 自检：只跑一次扫描就退出，不开面板。用来量"这台机器上一次检测到底要多久"，
# 也是排查"扫不到 PS5"的第一手材料（.\\ps5hub.ps1 -SelfTest）。
if ($SelfTest) {
    $ports = @(8084, 8888, 8080, 7070, 8081, 8082, 5905, 8844, 9999, 17382, 2878, 9091, 7777, 12800, 13801, 8585, 8520, 9000)
    if ($SelfTestPorts.Count -gt 0) {
        # 既支持 -SelfTestPorts 8084,8888，也支持 -SelfTestPorts "8084,8888"（带引号时是一整串）
        $ports = @($SelfTestPorts | ForEach-Object { $_.Split(',') } |
                   ForEach-Object { $_.Trim() } |
                   Where-Object { $_ } |
                   ForEach-Object { [int]$_ } |
                   Where-Object { $_ -gt 0 -and $_ -lt 65536 })
        if (-not $ports.Count) { Write-Log 'self test: -SelfTestPorts is empty'; exit 1 }
    }
    if ($SelfTestIp) { Write-Log ("self test: {0} port(s), only {1}" -f $ports.Count, $SelfTestIp) }
    else { Write-Log ("self test: {0} port(s), subnet of this PC" -f $ports.Count) }
    $r = Invoke-Scan $SelfTestIp $ports
    Write-Log ("result: {0} host(s) with open ports in {1} ms" -f $r.Hosts.Count, $r.Ms)
    foreach ($h in $r.Hosts) {
        foreach ($p in $h.ports) {
            $tag = ''
            if ($p.nohttp) { $tag = '  (no web reply)' }
            Write-Log ("  {0}  {1}  :{2}  '{3}'  icon='{4}'{5}" -f $h.ip, $h.mac, $p.port, $p.title, $p.icon, $tag)
        }
    }
    exit 0
}

$script:UseDefaultBrowser = [bool]$Browser

# Hidden launch (PS5Hub.vbs) leaves no console to look at, so keep a log file:
# otherwise "it closed by itself" is undebuggable.
if ((-not $NoBrowser -and -not $SelfTest) -or $script:HiddenMode) {
    $logDir = Join-Path $env:LOCALAPPDATA 'PS5Hub'
    try {
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
        $script:LogFile = Join-Path $logDir 'panel.log'
        if ((Test-Path $script:LogFile) -and ((Get-Item $script:LogFile).Length -gt 262144)) {
            Remove-Item -LiteralPath $script:LogFile -Force -ErrorAction SilentlyContinue
        }
    } catch { $script:LogFile = $null }
    Write-Log ("---- PS5Hub " + $script:VER + " start ----")
}

# Double-clicked twice? Do not silently start a second server on 8800.
# Raise the window of the instance that is already serving, then leave.
if (-not $NoBrowser -and -not $SelfTest) {
    # NOTE: do not name this $running -- PowerShell variable names are
    # case-insensitive, so it would silently overwrite $script:Running and the
    # server would consider itself stopped the moment nothing was found.
    $existingPort = Find-RunningHub
    if ($existingPort -gt 0) {
        $ru = "http://127.0.0.1:$existingPort/"
        $wpid = Get-AppWindowPid $ru
        if ($wpid -gt 0) {
            Write-Log ("already serving on " + $ru + " - focusing existing window")
            if (-not (Show-AppWindow $wpid)) {
                # 叫不到前台（窗口被别的虚拟桌面占用等）就干脆再开一次，反正同 profile 会复用进程
                Write-Log 'focus failed - reopening window'
                [void](Start-AppWindow $ru)
            }
        } else {
            Write-Log ("already serving on " + $ru + " - reopening window")
            [void](Start-AppWindow $ru)
        }
        exit 0
    }
}

$webFile = Resolve-WebFile
if ($null -eq $webFile) {
    Stop-WithMessage 'web\index.html not found. Keep the layout: ps5hub\windows\ps5hub.ps1 + ps5hub\web\index.html'
}

$listener = $null
$usedPort = 0
for ($p = $script:PORT; $p -lt ($script:PORT + 12); $p++) {
    try {
        $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $p)
        $l.Start()
        $listener = $l
        $usedPort = $p
        break
    } catch {
        Write-Log "Port $p busy, trying next."
    }
}

if ($null -eq $listener) {
    Stop-WithMessage 'No free local port in 8799-8811. Another program is holding all of them.'
}

$url = "http://127.0.0.1:$usedPort/"
$lan = Get-LanIPv4
$lanIp = if ($lan) { $lan.IP } else { 'n/a' }

Write-Host ''
Write-Host '  ============================================' -ForegroundColor Cyan
Write-Host "   PS5Hub $($script:VER)   running" -ForegroundColor Cyan
Write-Host '  ============================================' -ForegroundColor Cyan
Write-Host "   Panel : $url"
Write-Host "   This PC: $lanIp"
Write-Host '   Close the app window to stop the panel.'
Write-Host ''

# UI: standalone app window by default (this is what makes it feel like the
# Android build). -Browser falls back to a normal browser tab, -NoBrowser
# serves headless.
$appUrl = $url
if (-not $NoBrowser -and -not $SelfTest) {
    $script:UiPid = Start-AppWindow $appUrl
    # start the clock only after the window exists: Edge's first launch on a
    # fresh profile can take 20s+ (AV scan), and measuring from before that
    # made the grace period expire in the same breath as the window opening.
    $script:UiSince = Get-Date
    $script:UiLastCheck = Get-Date
    $script:UiMiss = 0
}

while ($script:Running) {
    $client = $null
    try {
        # Poll with a timeout instead of blocking forever in AcceptTcpClient:
        # that is what lets us notice the app window was closed and stop.
        if (-not $listener.Server.Poll(200000, [System.Net.Sockets.SelectMode]::SelectRead)) {
            if ($null -ne $script:UiSince) {
                $now = Get-Date

                if ($null -ne $script:ByeAt) {
                    # 关窗口时页面发了 bye。留几秒宽限：刷新也会触发 bye，
                    # 新页面一加载就会重新心跳，把这次停止取消掉。
                    if (($now - $script:ByeAt).TotalSeconds -ge $script:ByeGrace) {
                        Write-Log 'page said bye - stopping'
                        $script:Running = $false
                        continue
                    }
                }
                elseif ($script:BeatSeen) {
                    # 有心跳之后就完全以心跳为准，不再看进程列表：
                    # 后台残留的 msedge（没有窗口）会把进程判断永久骗成"还活着"。
                    $idle = ($now - $script:BeatLast).TotalSeconds
                    if ($idle -ge $script:BeatSilent) {
                        Write-Log ('no heartbeat for ' + [int]$idle + 's - stopping')
                        $script:Running = $false
                        continue
                    }
                }
                elseif (($now - $script:UiLastCheck).TotalMilliseconds -ge 1000) {
                    # 页面还没报过到（首屏还没加载出来）：退回进程判断兜底，但要求真有窗口。
                    # 这条要查 WMI，所以单独限速到 1 秒一次；bye / 心跳判定不限速。
                    $script:UiLastCheck = $now
                    # 45 秒：Edge 冷启动（新 profile 被杀软扫一遍）实测能到 20 秒以上。
                    # 以前这条靠"进程还在"就判活，所以不怕慢；现在要求真有窗口，
                    # 就把等待放宽，免得窗口还没画出来先把自己收了。
                    if (($now - $script:UiSince).TotalSeconds -gt 45) {
                        if (Test-AppWindowAlive $appUrl) {
                            $script:UiMiss = 0
                        } else {
                            # two misses in a row: one is not enough, Edge is
                            # briefly invisible in the process list while it boots
                            $script:UiMiss++
                            if ($script:UiMiss -ge 2) {
                                Write-Log 'app window closed - stopping'
                                $script:Running = $false
                                continue
                            }
                        }
                    }
                }
            }
            continue
        }
        $client = $listener.AcceptTcpClient()
        $client.ReceiveTimeout = 5000
        $stream = $client.GetStream()
        $line = Read-Request $stream
        if ($null -eq $line) { continue }

        $path = '/'
        $qm = ''
        $m = [regex]::Match($line, '^[A-Z]+\s+(\S+)')
        if ($m.Success) {
            $full = $m.Groups[1].Value
            $qi = $full.IndexOf('?')
            if ($qi -ge 0) { $path = $full.Substring(0, $qi); $qm = $full.Substring($qi + 1) }
            else { $path = $full }
        }

        switch -Regex ($path) {
            '^/$' {
                # 页面（重新）来取 HTML：说明窗口还在，取消可能挂着的 bye 停止
                $script:ByeAt = $null
                Send-Bytes $stream 200 'text/html; charset=utf-8' ([System.IO.File]::ReadAllBytes($webFile))
                break
            }
            '^/index\.html$' {
                $script:ByeAt = $null
                Send-Bytes $stream 200 'text/html; charset=utf-8' ([System.IO.File]::ReadAllBytes($webFile))
                break
            }
            '^/api/ping$' {
                $sn = ''
                if ($null -ne $lan) { $sn = ($lan.IP -replace '\.\d+$', '.0') + '/' + $lan.Prefix }
                Send-Text $stream 200 'application/json; charset=utf-8' `
                    ('{"ok":true,"app":"ps5hub","ver":"' + $script:VER + '","lanIp":"' + $lanIp + '","subnet":"' + $sn + '"}')
                break
            }
            '^/api/scan$' {
                try {
                    $ports = @(8084, 8888, 8080, 7070, 8081, 8082, 5905, 8844, 9999, 17382, 2878, 9091, 7777, 12800, 13801, 8585, 8520, 9000)
                    $onlyIp = ''
                    foreach ($kv in ($qm -split '&')) {
                        if (-not $kv) { continue }
                        $kvp = $kv -split '=', 2
                        if ($kvp.Length -lt 2) { continue }
                        if ($kvp[0] -eq 'ports') {
                            # 面板用 encodeURIComponent 拼参数，逗号会变成 %2C。以前只对 ip 做了解码，
                            # 于是整串 "8084%2C8888%2C..." 一个都 TryParse 不出来，静默退回到内置默认表 ——
                            # 用户在「扫描设置」里改的端口从来没生效过，手加的端口也永远扫不到。
                            $raw = $kvp[1]
                            try { $raw = [System.Uri]::UnescapeDataString($raw) } catch { }
                            $tmp = @()
                            foreach ($x in ($raw -split '[,\s]+')) {
                                $v = 0
                                if ([int]::TryParse($x, [ref]$v) -and $v -gt 0 -and $v -lt 65536) { $tmp += $v }
                            }
                            if ($tmp.Count -gt 0) { $ports = $tmp[0..([Math]::Min($tmp.Count - 1, 47))] }
                        }
                        elseif ($kvp[0] -eq 'ip') {
                            $cand = [System.Uri]::UnescapeDataString($kvp[1])
                            if ([regex]::IsMatch($cand, '^\d{1,3}(\.\d{1,3}){3}$')) { $onlyIp = $cand }
                        }
                    }
                    $where = 'whole /24 (arp prefilter)'
                    if ($onlyIp) { $where = $onlyIp }
                    Write-Log ("scan start  ip=" + $where + "  ports=" + ($ports -join ','))
                    $r = Invoke-Scan $onlyIp $ports
                    Write-Log ("scan done   {0} host(s) with open ports, {1} ms" -f $r.Hosts.Count, $r.Ms)
                    Send-Text $stream 200 'application/json; charset=utf-8' (Build-ScanJson $r)
                } catch {
                    $line = $_.InvocationInfo.ScriptLineNumber
                    Write-Log ("scan ERROR line " + $line + " : " + $_.Exception.Message)
                    $msg = '{"ok":false,"error":' + (Json-Str ($_.Exception.Message + ' @line ' + $line)) + '}'
                    Send-Text $stream 200 'application/json; charset=utf-8' $msg
                }
                break
            }
            '^/api/beat$' {
                # 面板窗口还活着：页面每 3 秒报一次。这是"窗口还在"的唯一可靠证据。
                $script:BeatLast = Get-Date
                $script:BeatSeen = $true
                $script:ByeAt = $null          # 刷新页面时先 bye 后 beat：新心跳取消停止
                Send-Text $stream 200 'application/json; charset=utf-8' '{"ok":true}'
                break
            }
            '^/api/bye$' {
                # 窗口关闭 / 页面卸载：页面用 sendBeacon 发的，进程被销毁也会送达。
                $script:ByeAt = Get-Date
                Send-Text $stream 200 'application/json; charset=utf-8' '{"ok":true}'
                break
            }
            '^/api/quit$' {
                Send-Text $stream 200 'application/json; charset=utf-8' '{"ok":true}'
                $script:Running = $false
                break
            }
            default {
                Send-Text $stream 404 'text/plain; charset=utf-8' 'not found'
            }
        }
    } catch {
        # 单个请求出错不影响主循环
    } finally {
        if ($null -ne $client) { try { $client.Close() } catch { } }
    }
}

try { $listener.Stop() } catch { }
Write-Log 'PS5Hub stopped.'

# 显式 exit：即使还有挂着的异步回调（等待中的 BeginConnect、CIM 查询等），
# 也要保证这个进程立刻结束 —— 否则黑色控制台窗口会一直留在桌面上。
$script:Running = $false
exit 0
