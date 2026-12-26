# PS5Hub（PS5 插件面板）

一个管理 PS5 局域网插件 Web 页面的小工具：不用每次在浏览器地址栏输入 `IP:端口`，打开面板就能检测、添加并切换各个插件。

## 功能

- **自动检测**：扫描本机所在网段，找出开着候选端口的设备，支持自定义候选端口、IP 历史、手动填写 IP。
- **插件识别**：自动读取插件页面标题和图标；图标支持本地缓存，PS5 关机后仍能显示上次的图标。8520 端口内置名称对应 **Pan-DL**。
- **标签页管理**：每个入口使用常驻页面，切换标签不会重新加载插件页面；支持刷新、在默认浏览器打开、编辑/删除、星标。
- **自动排序**：已连通的入口排在前面，断连的排到后面；同组内的先后次序在每次启动时确定（按累计使用次数，次数相同看最近使用时间和端口），运行期间点标签只记录次数、不会让标签跳位，下次启动才按新次数重排。
- **标签栏自适应**：入口较多时标签自动变窄，最小宽度下仍完整显示图标、端口和红点提示。
- **主题与配置**：支持浅色/深色/跟随系统；配置可导出/导入 JSON，方便备份或换设备迁移。
- **配置缓存位置**：设置里直接显示当前平台实际使用的配置目录、存储文件和日志路径。
- **Android 返回键**：设置抽屉或弹窗打开时，按返回键先关闭浮层回到主界面。
- **Windows 与 Android 共用同一套界面**。

## 版本区别

| 版本 | 文件（Releases） | 说明 | 环境要求 | 配置数据位置 |
|---|---|---|---|---|
| Windows 单文件版 | `PS5Hub-1.0.23-win-x64-single.exe` | 一个 exe（约 1.35 MB），双击即可启动；单文件内已包含界面和程序 | .NET 8 Desktop Runtime (x64) + WebView2 Runtime | `%LOCALAPPDATA%\PS5Hub\` |
| Windows 绿色版 | `PS5Hub-1.0.23-win-x64-green.zip` | 解压后整个文件夹可移动/备份（程序文件约 1.4 MB）；`web\index.html` 外置，改完刷新即生效 | .NET 8 Desktop Runtime (x64) + WebView2 Runtime | 解压目录下 `PS5Hub-data\` |
| Android 版 | `PS5Hub-1.0.23.apk` | Android 8.0 及以上（minSdk 26），可直接覆盖升级 | Android 系统自带 WebView，不需要安装 .NET | 应用私有数据目录（见下） |

> Windows 单文件版和绿色版各自使用独立的配置；在两者之间切换配置请用设置里的导出/导入 JSON。

## 环境要求与下载

Windows 版是精简的框架依赖程序，需要系统已安装：

- **.NET 8 Desktop Runtime (x64)**：<https://dotnet.microsoft.com/download/dotnet/8.0>
- **Microsoft Edge WebView2 Runtime**：<https://developer.microsoft.com/microsoft-edge/webview2/>（Windows 11 及正常更新的 Windows 10 一般自带）

如果启动时缺少环境包：

- 缺少 .NET 8 Desktop Runtime：系统会弹出 .NET 启动提示框，带 “Download it now” 按钮打开官方下载链接；
- 缺少 WebView2 Runtime：PS5Hub 会弹窗说明，并可点击“是”打开微软官方下载页。

安装完成后重新启动 PS5Hub 即可。第一次启动时如果环境齐全，不需要额外配置。

## 使用方法

### Windows

1. 从 [Releases](../../releases/latest) 下载对应版本：
   - 单文件版：直接运行 `PS5Hub-1.0.23-win-x64-single.exe`（可重命名为 `PS5Hub.exe`）；
   - 绿色版：解压 `PS5Hub-1.0.23-win-x64-green.zip`，运行文件夹里的 `PS5Hub.exe`。
2. 首次打开会自动检测一次；也可以把 IP 框留空直接点「检测」，或填入 PS5 的 IP 后点「检测」。
3. 在检测结果里勾选插件，点「添加所选」。
4. 点击标签打开插件页面；标签栏右侧 `↻` 刷新当前页，`↗` 在默认浏览器打开当前地址。
5. 点击右上角 `⚙` 可以管理入口、编辑名称/端口、设置候选端口、切换主题、导出/导入配置，以及查看「配置缓存位置」。

### Android

1. 安装 `PS5Hub-1.0.23.apk`（系统提示“未知来源应用”时允许安装）。
2. 手机和 PS5 连接同一个 WiFi。
3. 打开 App，IP 框留空点「检测」扫描网段，或手填 PS5 的 IP 再点「检测」。
4. 勾选结果添加为标签；点标签打开插件页面。设置界面打开时，按系统返回键会先回到主界面；主界面再按一次返回键按提示退出。
5. 在设置里同样可以导出/导入配置、切换主题、查看配置缓存位置。

## 配置目录

| 平台 / 版本 | 配置目录 | 存储文件 | 日志 / 窗口状态 |
|---|---|---|---|
| Windows 单文件版 | `%LOCALAPPDATA%\PS5Hub\webview2` | `…\webview2\EBWebView\Default\Local Storage\leveldb` | `%LOCALAPPDATA%\PS5Hub\panel.log`、`window.json` |
| Windows 绿色版 | `<解压目录>\PS5Hub-data\webview2` | `…\PS5Hub-data\webview2\EBWebView\Default\Local Storage\leveldb` | `<解压目录>\PS5Hub-data\panel.log`、`window.json` |
| Android | `/data/user/0/com.ps5hub.app`（应用私有目录） | `…/app_webview/Default/Local Storage/leveldb` | 应用私有数据目录内 |

说明：

- 入口列表、IP、排序、主题等配置保存在 WebView2/Android WebView 的 localStorage 中，键名为 `ps5hub.v1`。
- 绿色版把 `PS5Hub-data\` 整个文件夹一起拷走即可保留配置；如果 exe 所在目录不可写，会自动退回 `%LOCALAPPDATA%\PS5Hub`。
- `webview2` 目录里只有 `Default\Local Storage` 等少量文件是配置必需；`Cache`、`GPUCache`、`Subresource Filter`、`component_crx_cache` 等是 WebView2 运行时自动生成的缓存，关闭程序后可以清理，下次启动会重新生成。
- Android 只使用应用私有内部存储，不申请外部存储权限，符合 Android 分区存储规范。

## 已知限制

- 插件页面如果带 `X-Frame-Options` 等禁止内嵌的响应头，标签内会显示空白，此时请使用标签栏右侧 `↗` 在默认浏览器打开。
- 自动检测只扫描本机所在的 `/24` 网段；PS5 不在同一网段时请手动填写 IP。
- 内置端口名称只是兜底，插件页面自身的 `<title>` 永远优先。

## 更新日志

- 最新版本（v1.0.23）更新日志见 [GitHub Releases](../../releases/latest)。
- v1.0.20 及更早版本见 [CHANGELOG-OLD.md](CHANGELOG-OLD.md)。
