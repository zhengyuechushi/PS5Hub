package com.ps5hub.app

import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.net.URL
import java.util.Collections
import java.util.concurrent.atomic.AtomicInteger

/**
 * 局域网扫描。不依赖 ICMP（Android 上 isReachable 不可靠，多数设备直接返回 false），
 * 直接对 /24 网段做 TCP 连接试探，命中后再抓一次 HTTP 拿 <title> 当插件名。
 */
object LanScanner {

    private class Hit(val host: String, val port: Int)

    private const val OPEN = 0      // 端口开着
    private const val REFUSED = 1   // 主机在，端口没开（快速收到 RST）
    private const val SILENT = 2    // 到超时都没任何回应（大概率主机不在）

    // 图标声明：先整块取出 <link ...> 标签，再在标签内部判断 rel 是不是 icon、取 href。
    // 不能一条大正则直接抓 href —— 用 [^"\s>]+ 收尾会断在空格上，而
    // 8998（PrefBar）的图标是 data:image/svg+xml,%3Csvg xmlns='http://...' ...，
    // 里面全是空格，抓出来只剩 "data:image/svg+xml,%3Csvg"，浏览器解不出图，只能显示首字母。
    private val LINK_TAG = Regex("(?is)<link\\b[^>]*>")
    private val REL_ICON = Regex("(?is)rel\\s*=\\s*[\"']?[^\"'>]*icon")
    private val HREF_DQ = Regex("(?is)href\\s*=\\s*\"([^\"]*)\"")
    private val HREF_SQ = Regex("(?is)href\\s*=\\s*'([^']*)'")
    private val HREF_UQ = Regex("(?is)href\\s*=\\s*([^\\s>]+)")

    fun localIpv4(): String? {
        try {
            val nifs = NetworkInterface.getNetworkInterfaces() ?: return null
            for (nif in nifs) {
                if (!nif.isUp || nif.isLoopback) continue
                for (addr in nif.inetAddresses) {
                    if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress) {
                        return addr.hostAddress
                    }
                }
            }
        } catch (_: Exception) {
        }
        return null
    }

    /** 在主线程之外跑，结果回一个 JSON 字符串（结构跟 Windows 端一致）。 */
    fun scan(onlyIp: String, ports: IntArray, callback: (String) -> Unit) {
        val t = Thread {
            val json = try {
                buildJson(onlyIp, ports)
            } catch (e: Exception) {
                "{\"ok\":false,\"error\":\"" + esc(e.message ?: "scan failed") + "\"}"
            }
            callback(json)
        }
        t.isDaemon = true
        t.start()
    }

    private fun buildJson(onlyIp: String, portsIn: IntArray): String {
        val ports = if (portsIn.isEmpty()) intArrayOf(8081) else portsIn
        val started = System.currentTimeMillis()

        val targets: List<String>
        val subnet: String
        if (onlyIp.isNotEmpty()) {
            targets = listOf(onlyIp)
            subnet = onlyIp
        } else {
            val local = localIpv4()
                ?: return "{\"ok\":false,\"error\":\"没拿到本机局域网 IP，请先连上 WiFi\"}"
            val base = local.substringBeforeLast('.')
            subnet = "$base.0/24"
            targets = (1..254).map { "$base.$it" }.filter { it != local }
        }

        val cursor = AtomicInteger(0)
        val hits = Collections.synchronizedList(ArrayList<Hit>())
        // 一台主机一条线程，每台自己按端口顺序试。这样空 IP 的代价被压到"两个端口超时"就结束，
        // 而不是 18 个端口各等一次。128 条线程是 Android 上还算安全的量级
        //（原来 96 条 + 平铺任务，空 IP 要排队把每个端口都等满）。
        val workers = minOf(targets.size, 128)
        val timeoutMs = 280

        val threads = ArrayList<Thread>(workers)
        for (w in 0 until workers) {
            val th = Thread {
                while (true) {
                    val i = cursor.getAndIncrement()
                    if (i >= targets.size) break
                    val host = targets[i]
                    var silent = 0
                    for (port in ports) {
                        when (probe(host, port, timeoutMs)) {
                            OPEN -> { hits.add(Hit(host, port)); silent = 0 }
                            // 收到 RST：这台机器活着，只是这个端口没开。接着试下一个，不算失败。
                            REFUSED -> silent = 0
                            else -> {
                                // 连着几个端口一点动静都没有（连 RST 都不给），判定这台不在线，
                                // 剩下端口不再逐个等超时。门限取 3 而不是 1：WiFi 拥挤时单次 SYN
                                // 迟到或丢掉都很正常，宁可多花 0.6 秒也不能把真机漏掉。
                                silent++
                                if (silent >= 3) break
                            }
                        }
                    }
                }
            }
            th.isDaemon = true
            th.start()
            threads.add(th)
        }
        for (th in threads) th.join()

        val byHost = LinkedHashMap<String, MutableList<Int>>()
        for (h in hits.toList()) {
            byHost.getOrPut(h.host) { ArrayList() }.add(h.port)
        }

        val sb = StringBuilder()
        sb.append("{\"ok\":true,\"subnet\":\"").append(esc(subnet)).append("\",\"ms\":")
        sb.append(System.currentTimeMillis() - started).append(",\"hosts\":[")
        var firstHost = true
        for ((host, plist) in byHost) {
            if (!firstHost) sb.append(',')
            firstHost = false
            sb.append("{\"ip\":\"").append(esc(host)).append("\",\"mac\":\"\",\"ports\":[")
            var firstPort = true
            for (p in plist.sorted()) {
                val info = httpInfo(host, p)
                if (!firstPort) sb.append(',')
                firstPort = false
                sb.append("{\"port\":").append(p)
                sb.append(",\"title\":\"").append(esc(info.title))
                sb.append("\",\"server\":\"").append(esc(info.server))
                sb.append("\",\"icon\":\"").append(esc(info.icon)).append("\"}")
            }
            sb.append("]}")
        }
        sb.append("]}")
        return sb.toString()
    }

    /** 三种结果分开报，"端口没开" 和 "这台机器不在" 对扫描策略的意义完全不同。 */
    private fun probe(host: String, port: Int, timeoutMs: Int): Int {
        val s = Socket()
        return try {
            s.connect(InetSocketAddress(host, port), timeoutMs)
            OPEN
        } catch (e: java.net.SocketTimeoutException) {
            SILENT          // 等到超时都没回应：大概率这台机器不在线
        } catch (e: Exception) {
            REFUSED         // 立刻抛异常 = 收到 RST，机器在，端口没开
        } finally {
            try { s.close() } catch (_: Exception) { }
        }
    }

    private class Info(val title: String, val server: String, val icon: String)

    private fun httpInfo(host: String, port: Int): Info {
        var conn: HttpURLConnection? = null
        try {
            conn = URL("http://$host:$port/").openConnection() as HttpURLConnection
            conn.connectTimeout = 1200
            conn.readTimeout = 1500
            conn.instanceFollowRedirects = false
            conn.requestMethod = "GET"
            conn.setRequestProperty("User-Agent", "PS5Hub/1.0")
            conn.setRequestProperty("Accept", "*/*")
            val code = conn.responseCode
            val stream: InputStream = if (code >= 400) (conn.errorStream ?: return Info("", "", "")) else conn.inputStream
            val out = ByteArrayOutputStream()
            stream.use { s ->
                val buf = ByteArray(4096)
                var got = 0
                while (got < 16384) {
                    val n = s.read(buf)
                    if (n <= 0) break
                    out.write(buf, 0, n)
                    got += n
                }
            }
            val bytes = out.toByteArray()
            val ctype = conn.contentType ?: ""
            val charset = Regex("charset=([A-Za-z0-9_\\-]+)", RegexOption.IGNORE_CASE)
                .find(ctype)?.groupValues?.get(1)
            val declared = if (!charset.isNullOrBlank()) charset else metaCharset(bytes)
            var text = if (!declared.isNullOrBlank()) {
                decode(bytes, declared)
            } else {
                // 没声明才猜，而且按「谁的错误少」来选。以前的写法是「只要出现替换符就整段按 GBK 重解」，
                // 遇到中文标题会整段变成乱码（真机上 2878 的「风扇曲线」就这么坏过）。
                val u8 = decode(bytes, "UTF-8")
                val gb = decode(bytes, "GBK")
                val u8Bad = u8.count { it == '\uFFFD' }
                val gbBad = gb.count { it == '\uFFFD' }
                if (gbBad < u8Bad) gb else u8
            }

            val raw = Regex("<title[^>]*>(.*?)</title>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
                .find(text)?.groupValues?.get(1) ?: ""
            val title = unescape(raw).replace(Regex("\\s+"), " ").trim().take(60)
            val server = (conn.getHeaderField("Server") ?: "").trim().take(40)
            // 图标：rel 与 href 谁前谁后不固定、引号可以省略、值里可以有空格（内联 data URI）。
            // 不能写死 /favicon.ico —— 实测 8084 是 ./favicon.svg、8888 是 /icon0.png。
            var icon = ""
            for (lm in LINK_TAG.findAll(text)) {
                val tag = lm.value
                if (!REL_ICON.containsMatchIn(tag)) continue
                val href = (HREF_DQ.find(tag) ?: HREF_SQ.find(tag) ?: HREF_UQ.find(tag))
                    ?.groupValues?.get(1)?.trim() ?: ""
                if (href.isNotEmpty()) { icon = unescape(href).take(12000); break }
            }
            if (icon.isNotEmpty()) icon = resolvePath(conn.url, icon)
            // 页面不声明图标时，浏览器会自己去要 /favicon.ico。2878、8998 这类插件正是这种，
            // 只读 HTML 永远拿到空字符串，界面上就退化成首字母。
            if (icon.isEmpty()) icon = findFavicon(host, port)
            return Info(title, server, icon)
        } catch (_: Exception) {
            return Info("", "", "")
        } finally {
            try { conn?.disconnect() } catch (_: Exception) { }
        }
    }

    /** 把 href 按「页面自己的地址」解析成站内路径；绝对地址原样保留。 */
    private fun resolvePath(base: URL, href: String): String {
        val h = href.trim()
        if (h.isEmpty()) return ""
        // 内联图标（2878 的 Breeze 就是 data:image/svg+xml;base64,...）原样交给页面，
        // 图标就在 HTML 里，丢掉等于白丢一个能显示的图。
        if (h.startsWith("data:")) return if (h.startsWith("data:image/")) h else ""
        if (h.startsWith("http://") || h.startsWith("https://")) return h
        return try {
            val u = URL(base, h)
            var p = u.path ?: "/"
            if (u.query != null) p += "?" + u.query
            p
        } catch (_: Exception) {
            ""
        }
    }

    /**
     * 浏览器显示图标靠的是「页面没声明就去要 /favicon.ico」这个默认行为，这里补上同一个。
     * 只认真正的图片（魔数或 image/ 类型）—— 有的服务对不存在的路径也回 200 + HTML，
     * 光看状态码会把错误页当图标，那还不如显示首字母。
     */
    private fun findFavicon(host: String, port: Int): String {
        var c: HttpURLConnection? = null
        return try {
            c = URL("http://$host:$port/favicon.ico").openConnection() as HttpURLConnection
            c.connectTimeout = 400
            c.readTimeout = 400
            c.requestMethod = "GET"
            c.setRequestProperty("User-Agent", "PS5Hub/1.0")
            c.setRequestProperty("Accept", "image/avif,image/webp,image/png,image/svg+xml,image/*,*/*;q=0.8")
            if (c.responseCode != HttpURLConnection.HTTP_OK) return ""
            val buf = ByteArray(24)
            val n = c.inputStream.use { it.read(buf) }
            val b0 = if (n > 0) buf[0].toInt() and 0xFF else -1
            val b1 = if (n > 1) buf[1].toInt() and 0xFF else -1
            val b2 = if (n > 2) buf[2].toInt() and 0xFF else -1
            val b3 = if (n > 3) buf[3].toInt() and 0xFF else -1
            val magic = (b0 == 0 && b1 == 0 && b2 == 1 && b3 == 0) ||
                (b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47) ||
                (b0 == 0xFF && b1 == 0xD8) ||
                (b0 == 0x47 && b1 == 0x49 && b2 == 0x46)
            val ctype = c.contentType ?: ""
            val isImage = magic || ctype.startsWith("image/") ||
                (n > 0 && String(buf, 0, n, Charsets.UTF_8).contains("<svg"))
            if (isImage) "/favicon.ico" else ""
        } catch (_: Exception) {
            ""
        } finally {
            try { c?.disconnect() } catch (_: Exception) { }
        }
    }

    /** 有页面只在 <meta charset> 里声明编码（8084 的 Payload Manager 就是这样）。 */
    private fun metaCharset(bytes: ByteArray): String? {
        if (bytes.isEmpty()) return null
        val head = String(bytes, 0, minOf(4096, bytes.size), Charsets.ISO_8859_1)
        return Regex("(?i)<meta[^>]*?charset\\s*=\\s*[\"']?([A-Za-z0-9_\\-]+)")
            .find(head)?.groupValues?.get(1)
    }

    private fun decode(bytes: ByteArray, charsetName: String?): String {
        return try {
            if (charsetName.isNullOrBlank()) String(bytes, Charsets.UTF_8)
            else String(bytes, java.nio.charset.Charset.forName(charsetName))
        } catch (_: Exception) {
            String(bytes, Charsets.UTF_8)
        }
    }

    private fun unescape(s: String): String {
        if (s.indexOf('&') < 0) return s
        return s.replace("&lt;", "<").replace("&gt;", ">")
            .replace("&quot;", "\"").replace("&#39;", "'")
            .replace("&nbsp;", " ").replace("&amp;", "&")
    }

    private fun esc(s: String): String {
        val sb = StringBuilder(s.length + 8)
        for (c in s) {
            when (c) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\n' -> sb.append(' ')
                '\r' -> sb.append(' ')
                '\t' -> sb.append(' ')
                else -> if (c.code < 0x20) sb.append(' ') else sb.append(c)
            }
        }
        return sb.toString()
    }
}
