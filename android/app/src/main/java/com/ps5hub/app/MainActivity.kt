package com.ps5hub.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.Toast
import org.json.JSONObject

class MainActivity : Activity() {

    private lateinit var web: WebView
    private val main = Handler(Looper.getMainLooper())
    private var lastBackAt = 0L
    private var landscape = false   // 横屏时状态栏收起来，把那一整条还给插件页面

    // <input type="file"> 的回调句柄。WebView 里这个动作没有默认实现，
    // 不接管就表现为"点上传没反应"——浏览器能上传是因为浏览器自己接了这一层。
    private var fileCallback: ValueCallback<Array<Uri>>? = null

    companion object {
        private const val REQ_PICK_FILE = 0x51F1
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Suppress("DEPRECATION")   // allowUniversalAccessFromFileURLs 等已标记废弃但没有替代品
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = FrameLayout(this)
        root.fitsSystemWindows = true
        web = WebView(this)
        root.addView(web, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)

        // 先按系统当前深浅上色，页面脚本跑起来后会按用户自己的选择再覆盖一次
        val night = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        applyChromeTheme(night == Configuration.UI_MODE_NIGHT_YES)
        // 启动时可能已经是横屏（比如上次就是横着退出的）
        landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        applyImmersive(landscape)

        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true          // localStorage：入口列表就存在这里，关掉就丢配置
            allowFileAccess = true
            useWideViewPort = true
            loadWithOverviewMode = false
            setSupportMultipleWindows(true)   // window.open 需要，否则「浏览器打开」按钮无效
            javaScriptCanOpenWindowsAutomatically = true
            mediaPlaybackRequiresUserGesture = false
            // PS5 插件页都是明文 http，且主页面是 file://，需要放开跨源访问
            allowUniversalAccessFromFileURLs = true
            allowFileAccessFromFileURLs = true
            mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
        }

        web.addJavascriptInterface(Bridge(), "PS5Native")
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                // 插件页跳转一律留在壳里，只有显式 window.open 才丢给系统浏览器
                return false
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onCreateWindow(view: WebView?, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message?): Boolean {
                val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
                // 用一个一次性 WebView 接住 window.open 的地址，再交给系统默认浏览器
                val probe = WebView(this@MainActivity)
                // 弹窗里也可能有上传框，让弹窗复用同一个 chrome client，否则同样是点了没反应
                probe.webChromeClient = this
                probe.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(v: WebView, req: WebResourceRequest): Boolean {
                        openExternal(req.url.toString())
                        v.destroy()
                        return true
                    }

                    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
                    override fun shouldOverrideUrlLoading(v: WebView, url: String): Boolean {
                        openExternal(url)
                        v.destroy()
                        return true
                    }
                }
                transport.webView = probe
                resultMsg.sendToTarget()
                return true
            }

            /**
             * 插件页里的 <input type="file"> 全靠这个回调。不实现它，点上传按钮
             * 什么都不会发生，而且不报错——这就是"浏览器能传、App 里点不动"的原因。
             */
            override fun onShowFileChooser(
                view: WebView?,
                callback: ValueCallback<Array<Uri>>?,
                params: FileChooserParams?
            ): Boolean {
                // 上一次没走完的回调必须先收尾，否则新的请求会被静默丢弃
                fileCallback?.onReceiveValue(null)
                fileCallback = callback
                if (callback == null) return false
                if (params == null) {
                    fileCallback = null
                    return false
                }
                return try {
                    startActivityForResult(buildPickerIntent(params), REQ_PICK_FILE)
                    true
                } catch (e: Exception) {
                    fileCallback = null
                    Toast.makeText(this@MainActivity, "打不开文件选择器：" + (e.message ?: ""), Toast.LENGTH_LONG).show()
                    false
                }
            }
        }

        web.loadUrl("file:///android_asset/index.html")
    }

    private fun openExternal(url: String) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (e: Exception) {
            Toast.makeText(this, "没有可用的浏览器", Toast.LENGTH_SHORT).show()
        }
    }

    /**
     * 把状态栏/导航栏的颜色和图标明暗调成和页面一致。
     * 页面深色而状态栏还是白的，看着就是一条没对齐的边，比不做还难看。
     * 色值取自 index.html 里的 --bg（浅 #f2f4f8 / 深 #0c1116），改那边时这里要跟着改。
     */
    @Suppress("DEPRECATION")   // systemUiVisibility 在 API 30 以下仍是唯一办法
    private fun applyChromeTheme(dark: Boolean) {
        val bg = if (dark) Color.parseColor("#0c1116") else Color.parseColor("#f2f4f8")
        window.statusBarColor = bg
        window.navigationBarColor = bg
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val ctl = window.insetsController ?: return
            val mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            // 深色底要白字 → appearance 清零；浅色底要黑字 → 置位
            ctl.setSystemBarsAppearance(if (dark) 0 else mask, mask)
        } else {
            // 只改「图标明暗」这两位，别整段覆盖：横屏时这里已经挂着 FULLSCREEN，
            // 直接赋值会把状态栏又请回来。
            val light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR else 0)
            var flags = window.decorView.systemUiVisibility
            flags = if (dark) flags and light.inv() else flags or light
            window.decorView.systemUiVisibility = flags
        }
    }

    /**
     * 横屏时隐藏状态栏，竖屏恢复。手机横着拿本来就没多少竖向空间，
     * 顶部那条时间/电量对看插件页面没有任何帮助。
     * 用户从顶部下滑（API 30+）或点一下（老版本）能临时叫出来，松手自动再收回去。
     */
    @Suppress("DEPRECATION")   // systemUiVisibility 在 API 30 以下仍是唯一办法
    private fun applyImmersive(hide: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val ctl = window.insetsController ?: return
            if (hide) {
                ctl.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                ctl.hide(WindowInsets.Type.statusBars())
            } else {
                ctl.show(WindowInsets.Type.statusBars())
            }
        } else {
            val bits = View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
            var f = window.decorView.systemUiVisibility
            f = if (hide) f or bits else f and bits.inv()
            window.decorView.systemUiVisibility = f
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // 清单里声明了 orientation|screenSize，转屏不会重建 Activity，也就不会重跑 onCreate，
        // 所以这里必须自己按新方向再收/放一次状态栏。
        landscape = newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        applyImmersive(landscape)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        // 弹过系统对话框、切出去再回来，系统会把状态栏放回来，这里补一刀
        if (hasFocus) applyImmersive(landscape)
    }

    /**
     * 按页面声明的 accept 拼选择器。
     * Android 没有"按扩展名过滤"这回事：accept 里只有 .bin / .elf 这类扩展名时，
     * 只能把类型放开成任意文件（星号斜杠）。选错由插件页面自己校验，
     * 宁可让用户能挑到文件，也不要给一个什么都选不了的选择器。
     */
    private fun buildPickerIntent(params: WebChromeClient.FileChooserParams): Intent {
        val accepts = params.acceptTypes.orEmpty().map { it.trim() }.filter { it.isNotEmpty() }
        val mimes = accepts.filter { it.contains('/') }.distinct()
        val intent = Intent(Intent.ACTION_GET_CONTENT)
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        if (mimes.size == 1) {
            intent.type = mimes[0]
        } else {
            intent.type = "*/*"
            if (mimes.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toTypedArray())
        }
        if (params.mode == WebChromeClient.FileChooserParams.MODE_OPEN_MULTIPLE) {
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        return intent
    }

    @Deprecated("Android 官方建议换 ActivityResult API，但工程不引 androidx，退回旧接口更省依赖")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_FILE) {
            val cb = fileCallback
            fileCallback = null
            // 取消要给 null；给空数组会让页面以为"选了个空文件"
            cb?.onReceiveValue(collectPicked(resultCode, data))
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun collectPicked(resultCode: Int, data: Intent?): Array<Uri>? {
        if (resultCode != RESULT_OK || data == null) return null
        val out = ArrayList<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) clip.getItemAt(i)?.uri?.let { out.add(it) }
        } else {
            data.data?.let { out.add(it) }
        }
        return if (out.isEmpty()) null else out.toTypedArray()
    }

    inner class Bridge {

        @JavascriptInterface
        fun scan(portsCsv: String, onlyIp: String) {
            val ports = portsCsv.split(',')
                .mapNotNull { it.trim().toIntOrNull() }
                .filter { it in 1..65535 }
                .toIntArray()
            val ip = onlyIp.trim()
            LanScanner.scan(ip, ports) { json ->
                main.post {
                    web.evaluateJavascript(
                        "window.__ps5hubScan && window.__ps5hubScan(" + JSONObject.quote(json) + ")",
                        null
                    )
                }
            }
        }

        @JavascriptInterface
        fun openExternal(url: String) {
            main.post { this@MainActivity.openExternal(url) }
        }

        @JavascriptInterface
        fun platform(): String = "android"

        @JavascriptInterface
        fun setChromeTheme(dark: Boolean) {
            main.post { applyChromeTheme(dark) }
        }

        @JavascriptInterface
        fun version(): String = "1.0.21"

        @JavascriptInterface
        fun configDir(): String = applicationInfo.dataDir

        @JavascriptInterface
        fun configFile(): String =
            applicationInfo.dataDir + "/app_webview/Default/Local Storage/leveldb"
    }

    // 没有开启预测性返回（enableOnBackInvokedCallback），退回键仍然走这里
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onBackPressed() {
        // 先问页面有没有打开的设置抽屉/弹窗：有就关掉它（回到主界面），
        // 没有才走 WebView 历史和「再按一次退出」。
        web.evaluateJavascript(
            "(function(){try{return !!(window.__ps5hubBack && window.__ps5hubBack())}catch(e){return false}})()"
        ) { result ->
            if (result != "true") fallbackBack()
        }
    }

    private fun fallbackBack() {
        if (web.canGoBack()) {
            web.goBack()
            return
        }
        val now = System.currentTimeMillis()
        if (now - lastBackAt < 2000) {
            super.onBackPressed()
        } else {
            lastBackAt = now
            Toast.makeText(this, "再按一次退出", Toast.LENGTH_SHORT).show()
        }
    }

    override fun onDestroy() {
        try {
            fileCallback?.onReceiveValue(null)   // 退出时别把待回填的选择结果漏在渲染进程里
            fileCallback = null
            web.removeJavascriptInterface("PS5Native")
            web.destroy()
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
