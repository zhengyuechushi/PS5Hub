# PS5Hub 历史版本更新日志

> 本文档收录 v1.0.24 及更早版本的更新日志。最新版本（v1.0.25 及之后）的更新日志见 GitHub Releases。

### v1.0.24 改了什么

**候选端口新增 `10101`（ShadowMount+ Library 游戏库管理网页）。**

- 依据 drakmor/ShadowMountPlus README（"Web interface: http://<PS5_IP>:10101"，10101 为默认端口）新增候选端口 `10101`。
- 内置端口名兜底表同步新增 `ShadowMount+ Library`。
- 端口总数 21 → 22；老配置自动从 21 端口表迁移到 22 端口表，入口和排序不受影响。
- 三端版本号同步到 1.0.24（Android `versionCode 25`）。

### v1.0.23 改了什么

**候选端口全部改为查实的网页端口（依据 farquer/ps5-payloads-mirror 两个源 + 各插件 README 逐个核对）。**

- 新增 5 个网页插件端口：`4444` ZhiThemes、`6769` PS5 Account Tools、`7788` PlayTime、`8097` TITAN-CORE、`8833` Disk Space Analyzer。
- 移除 2 个非网页端口：`13801`（PS5 Suite 的 PKG TCP 监听/payload 代理，网页端是 17382）、`9000`（v1.0.0 遗留兜底，无对应网页插件）。
- 其余 16 个原有端口逐个复核为网页端口（含 8081 App Dumper、7777 SMPlus GUI、12800 DPI v2、8520 Pan-DL）。
- 端口总数 18 → 21；实测扫描耗时无变化（18 端口 437ms vs 21 端口 425~430ms），最坏约 +0.3 秒。
- 老配置自动迁移；内置端口名兜底表同步新增 5 个名称；三端版本号同步到 1.0.23（Android `versionCode 24`）。

### v1.0.22 改了什么

**排序规则调整：标签顺序在每次启动时确定一次，点击只记录次数不跳位。**

- 标签顺序在每次启动时按上次落盘的使用次数/最近使用时间/端口确定一次并冻结；运行期间点击标签只累加次数（后台记录），标签不会自动前移；下次启动才按新次数重排。
- 连通状态仍然实时生效：入口断连后立刻被已连通的排到后面，恢复连通回到原位。
- 设置里「入口列表」下方的说明同步更新。
- 三端版本号同步到 1.0.22（Android `versionCode 23`）。

### v1.0.21 改了什么

**单文件版数据目录改回 `%LOCALAPPDATA%\PS5Hub`；Windows 端改为精简的框架依赖发布；缺少环境包时弹窗并提供官方下载入口。**

- 单文件版：配置目录、存储文件、日志、窗口状态放回 `%LOCALAPPDATA%\PS5Hub`（`webview2\`、`panel.log`、`window.json`）；从 v1.0.20 单文件版升级会把 exe 同级的数据迁回本地配置目录。
- 绿色版：仍在 exe 同级 `PS5Hub-data\` 下（`webview2\`、`panel.log`、`window.json`）；目录不可写时退回 `%LOCALAPPDATA%\PS5Hub`。
- Windows 端改为框架依赖发布，不再自带 .NET 运行时：单文件版约 1.35 MB（原 66.7 MB），绿色版程序文件约 1.4 MB（原 146.8 MB）。
- 缺少 .NET 8 Desktop Runtime (x64) 时由 .NET apphost 弹窗提示并提供官方下载入口；缺少 WebView2 运行时时由程序弹窗提示并可打开微软官方下载页。
- 8520 端口内置名称改为 **Pan-DL**。
- 三端版本号同步到 1.0.21（Android `versionCode 22`）。

### v1.0.20 改了什么

**Windows 端数据改为跟着 exe 走（便携），Android 端确认已符合官方存储规范、未改存储逻辑。**

> 注：v1.0.21 起单文件版已改回 `%LOCALAPPDATA%\PS5Hub`；绿色版仍保持 exe 同级 `PS5Hub-data`。

| 形态 | 配置目录 | 存储文件 | 日志 / 窗口状态 |
|---|---|---|---|
| 单文件 exe | `<exe 所在目录>\webview2` | `…\webview2\EBWebView\Default\Local Storage\leveldb` | `<exe 所在目录>\panel.log`、`window.json` |
| 绿色文件夹版 | `<exe 所在目录>\PS5Hub-data\webview2` | `…\PS5Hub-data\webview2\EBWebView\Default\Local Storage\leveldb` | `…\PS5Hub-data\panel.log`、`window.json` |

- 路径统一由 `windows/PS5Hub/AppPaths.cs` 计算；绿色版在 exe 同级新建一个 `PS5Hub-data` 文件夹，
  把配置目录、存储文件、日志、窗口状态都收进去；单文件版直接放在 exe 所在目录。
- **自动迁移旧数据**：首次启动时如果目标 `webview2` 还没有 `EBWebView`，把旧版
  `%LOCALAPPDATA%\PS5Hub\webview2` 整体复制到新位置，并复制 `window.json` / `panel.log`；
  旧目录保留作备份（程序之后只读写新位置）。实测迁移后 5 个入口、IP `192.168.1.102` 完整保留。
- **兜底**：exe 所在目录不可写（例如放在 `Program Files` 且无权限）时自动退回 `%LOCALAPPDATA%\PS5Hub`，
  不会因为写不了日志/配置而起不来；设置里的「配置缓存位置」会显示实际生效的路径。
- 单文件版和绿色版各自使用自己目录下的配置，互不同步；要在两者间切换配置请用设置里的导出/导入 JSON。
- **Android 存储合规检查**：应用只用 `applicationInfo.dataDir` 下的私有内部存储（WebView 的 localStorage
  在 `app_webview/Default/Local Storage/leveldb`），Manifest 只声明 `INTERNET` 与 `ACCESS_NETWORK_STATE`，
  没有 `READ/WRITE_EXTERNAL_STORAGE`、`MANAGE_EXTERNAL_STORAGE`、`requestLegacyExternalStorage`，
  `targetSdk 35` 下符合 Android 分区存储（Scoped Storage）规范；不需要改存储逻辑。
- 版本号三端同步到 1.0.20（网页 `APP_VER` / Android `versionName=1.0.20, versionCode=21` / exe `AppInfo.Version`）；
  APK：`deliverables/PS5Hub-1.0.20.apk`（671,992 B，同一证书，可覆盖升级）。

### v1.0.19 改了什么

**图标、排序、配置路径、安卓返回键、标签收缩。**

1. **Windows 图标与安卓一致**：重新生成 `windows/ps5hub.ico`（16/24/32/48/64/128/256），
   PS 蓝 `#0070D1` 圆角底 + 白色 PlayStation 标记，和 Android 自适应图标同一份 simple-icons 路径；
   源图在 `windows/ps5hub-icon.svg`，用 `windows/make-icon.cmd` 可重生成。exe 图标、窗口图标、
   绿色版 `ps5hub.ico`、桌面快捷方式图标同步更新。
2. **自动排序（唯一规则）**：已连通的入口永远排在未连通的前面；同组内按累计使用次数（`hits`，
   跨启动持久化）降序，次数相同按最近使用时间、再按端口；★ 只在以上都相同时做次序参考。
   去掉了原来的「智能/常用/手动」排序切换与手动拖拽（手动模式会压过连通优先，v1.0.18 的配置里
   如果是 `manual`，升级后直接按新规则自动排序，不需要手动重置）。实测本机配置顺序：
   Pan-DL(8520,129) → Payload Manager(8084,95) → PS5 Web File Manager(8888,90) → 离线 Breeze(2878) → 离线 PrefBar(8998)。
3. **设置里显示配置缓存位置**（v1.0.20 起路径已改为 exe 同级目录，见上）：Windows 显示配置目录（`%LOCALAPPDATA%\PS5Hub\webview2`）、
   localStorage 存储文件（`webview2\EBWebView\Default\Local Storage\leveldb`）和日志文件
   （`%LOCALAPPDATA%\PS5Hub\panel.log`），数据来自 `/api/ping` 的 `configDir`/`configFile`/`logFile`；
   Android 显示应用私有数据目录（`PS5Native.configDir()`，即 `applicationInfo.dataDir`）和
   存储文件（`app_webview/Default/Local Storage/leveldb`）；
   纯浏览器打开时显示 localStorage（键 `ps5hub.v1`）。
4. **安卓返回键先关设置**：`window.__ps5hubBack()` 依次关闭扫描弹窗 → 修改弹窗 → 设置抽屉，
   关掉后停在主界面；没有浮层时返回 `false`，原生仍走 WebView 历史和「再按一次退出」。
5. **标签栏自适应收缩**：`.tab` 改为 `flex:0 1 auto`（只缩不放），标签栏满时等比缩小每个标签，
   桌面最小 96px、窄屏/矮屏最小 92px；图标、端口、红点、★ 都固定不收缩，保证最小宽度下仍完整可见；
   再放不下才横向滚动。实测 9 个长名标签在 1164 宽时每个缩到 117px，900 宽时缩到 96px 无裁切；
   17 个标签时缩到最小并出现横向滚动，图标/端口/红点均未裁切。
6. **版本号三端同步到 1.0.19**（网页 `APP_VER` / Android `versionName=1.0.19, versionCode=20` / exe `AppInfo.Version`）；
   APK 为 `deliverables/PS5Hub-1.0.19.apk`（同一证书，可覆盖升级）。

验收脚本：`windows/acceptance-1.0.19.js`（设 `PS5HUB_CDP_PORT=9229` 启动 exe 后运行），
覆盖排序、配置路径、返回键钩子、标签收缩与用户配置还原。

### v1.0.18 改了什么

**Windows 端从「PowerShell 脚本 + Edge 应用窗口」换成原生 `PS5Hub.exe`（C# / .NET 8 / WebView2）。**

| 交付形态 | 路径 | 用法 |
|---|---|---|
| 单文件 exe | `deliverables/PS5Hub-win-x64-single/PS5Hub.exe`（约 66.7 MB） | 拷到任意目录双击；界面、运行时、服务全在里面，不依赖同目录文件 |
| 绿色文件夹版 | `deliverables/PS5Hub-win-x64-green/`（约 147 MB） | 整个文件夹拷走，双击里面的 `PS5Hub.exe`；`web\index.html` 外置，改完刷新就生效 |

改了什么、没改什么：

- **是真正的原生 exe**：WinExe 子系统，从头到尾没有控制台窗口，也不再借 `msedge.exe --app`；
  窗口由 WebView2 宿主（`Microsoft.Web.WebView2.WinForms`）承载。
- **扫描和本地服务搬进 exe**：`ps5hub.ps1` 里的 ARP 预筛、TCP 端口试探、标题清洗、图标解析、
  GBK/UTF-8 编码判定逐条移植到 `Scanner.cs`，HTTP 接口 `/api/ping`、`/api/scan`、`/api/beat`、
  `/api/bye`、`/api/quit` 由 `LocalServer.cs` 监听 127.0.0.1:8799 起，仍只绑定本机回环。
- **界面还是唯一真源 `web/index.html`**：编进 exe 作兜底；绿色版同目录有 `web\index.html` 时优先读外置那份。
- **旧配置自动搬家**：首次启动把 `%LOCALAPPDATA%\PS5Hub\appwin\Default\Local Storage\leveldb`
  复制到 WebView2 配置目录（`%LOCALAPPDATA%\PS5Hub\webview2\EBWebView\...`），入口列表不丢；
  迁移只做一次（`.legacy-imported` 标记）。
- **单实例**：第二次双击只把已有窗口叫到前台，不会起第二个服务；关窗口即退进程，8799 立即释放。
- **外部打开**：页面里的 `window.open(..., '_blank')`（标签栏右侧 `↗`）交给系统默认浏览器。
- **默认 `--disable-gpu`**：这台机器上 WebView2 的 GPU 合成层不出画面（DOM 正常、CDP 截图正常，
  但窗口只显示底色）。面板是纯 HTML 界面，软件渲染足够，默认关 GPU 合成；可用环境变量
  `PS5HUB_WV2_ARGS` 覆盖浏览器参数。启动遮罩在 `DOMContentLoaded` 就撤（旧入口指向关机的
  PS5 时图标请求会拖 20 秒才触发 `load`）。
- **版本号三端同步到 1.0.18**（网页 `APP_VER` / Android `versionName+versionCode 19` / exe `AppInfo.Version`）。
- **仍需要系统有 WebView2 运行时**：Win11 及打过补丁的 Win10 自带；没有会弹提示并指向微软安装页。
  `x64` 版本；未做 ARM64。
- **脚本入口保留**：`windows\PS5Hub.cmd` / `PS5Hub.vbs` 现在优先拉起同目录 `PS5Hub.exe`；找不到 exe 时
  仍可退回 `windows\legacy\ps5hub.ps1`。旧排障入口与 `-SelfTest` 已归档到 `windows\legacy\`
  （`ps5hub.ps1`、`PS5Hub-debug.cmd`、`Start-Windows.cmd`）。
- exe 自带无界面排障参数：`PS5Hub.exe --selftest [--ip 192.168.1.104] [--ports 8084,2878]` 打印扫描 JSON；
  `PS5Hub.exe --headless` 只起本地服务；日志仍在 `%LOCALAPPDATA%\PS5Hub\panel.log`。

**重新编译**（工具链也迁到了工作区 `toolchain/`）：

```powershell
$env:DOTNET_ROOT = "D:\AI\DSH\PS5hub\toolchain\dotnet8"
$dotnet = "$env:DOTNET_ROOT\dotnet.exe"
$proj = "D:\AI\DSH\PS5hub\windows\PS5Hub\PS5Hub.csproj"
# 单文件（框架依赖，需要系统 .NET 8 Desktop Runtime）
& $dotnet publish $proj -c Release -r win-x64 --self-contained false `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
  -p:DebugType=none -p:DebugSymbols=false `
  -o "D:\AI\DSH\PS5hub\deliverables\PS5Hub-win-x64-single"
# 绿色文件夹（多一个 web\index.html，数据在 PS5Hub-data）
& $dotnet publish $proj -c Release -r win-x64 --self-contained false `
  -p:PublishSingleFile=false -p:DebugType=none -p:DebugSymbols=false `
  -o "D:\AI\DSH\PS5hub\deliverables\PS5Hub-win-x64-green"
```

Android 重新编译（JDK/SDK/Gradle 都在 `toolchain\`，`android\local.properties` 已指向工作区）：

```powershell
$env:JAVA_HOME = "D:\AI\DSH\PS5hub\toolchain\jdk17"
$env:ANDROID_HOME = "D:\AI\DSH\PS5hub\toolchain\sdk"
& "D:\AI\DSH\PS5hub\toolchain\gradle-8.9\bin\gradle.bat" -p "D:\AI\DSH\PS5hub\android" assembleRelease
```

### v1.0.17 改了什么

**插件改名了，卡片还叫旧名 —— 名字现在跟着插件页标题走。**

根因两处：

1. `commitScan` 里 `addEntry` 撞到已存在端口直接 `return null`（弹一句「端口已经在列表里了」）。所以检测弹窗里明明显示新名字，点「加入」什么都不会变 —— 因为对老端口来说，"加入"这条路径根本没写名字。
2. 名字是入库那一刻的快照，之后没有任何东西再去对。插件改名（升级、换包名）后卡片一辈子是旧名。

改法：

| 场景 | 行为 |
|---|---|
| 检测弹窗里出现**已在列表**的端口 | 行尾标 `已在列表·将更新`，勾着点「加入」→ 按这次检测到的**名字、图标、主机**更新，提示「更新 N 个」 |
| 打开一个插件（探测通过） | 顺手向 `/api/scan` 对一次该端口标题，变了就把 `name` 改掉，弹「A 改名为 B，已跟随插件标题」 |
| 用户自己起过名 | `nameAuto=false`，插件改名不覆盖（编辑弹窗里「名称跟随插件标题」就是开关） |
| 手动改名称 | 自动取消跟随，改完的名字不会被插件顶掉 |

- 只认插件页自己声明的 `<title>`：内置端口表兜出来的名字不比用户手里的准，不用它覆盖。
- 名字对齐限流 **60 秒一次/入口**（`nameAt`），不会每次切标签都多打一次扫描；换 IP 时清空重新对。
- 老数据没有 `nameAuto` 字段 → 按「跟随」处理，所以**你现在这些入口打开一次就会自动变成插件的新名字**，不用删了重加。
- 安卓壳与「检测」共用同一个扫描回调，所以原生扫描路径在扫描/识别进行中会跳过名字对齐，避免抢回调。

### v1.0.16 改了什么

**一、切标签不再重新加载插件页面**

以前 `renderPane()` 每次都 `wrap.innerHTML = ''` 再新建 `<iframe>`。新建 iframe 就是一次全新导航：插件页里的播放进度、表单内容、滚动位置、弹窗状态**全部丢掉**。A → B → 回来 A，A 就被重开了一遍。

现在改成**每个入口一张常驻 iframe**：

- `paneCache[entryId] = { el, url }`，切标签只切 `class="on"`（显隐），iframe 本体不动；
- `iframe.src` **只在地址真的变了**（换了 IP / 改了端口）时重新赋值 —— 赋同名地址浏览器也会当成导航，那等于刷新；
- 入口删除 / 清空全部时 `dropFrame()` 同步回收，不泄漏；
- 占位内容（没选标签、端口不通、浏览器模式）走独立的 `.pane-empty` 层，**它的 innerHTML 重建不碰任何 iframe**。

**二、插件被关掉时，标签上亮红点**

原来只有「这轮探测已经判定 bad」才显示红点，所以：

| 场景 | 以前 | 现在 |
|---|---|---|
| 面板打开时插件就没开 | 红点（探测后） | 红点（探测后，同上） |
| 插件在线、面板以为在线、实际刚被关掉 | **点了没反应，没有任何提示** | 点标签/点刷新后**后台补探**，1.5 秒内亮红点 + 弹提示 |
| 从没加载过的死端口 | iframe 白屏，用户以为点坏了 | 直接给「这个端口没响应」+ 红点 + `重新检测` |

- 红点判定：`probeMap === 'bad'`，或「本轮还没探完，但上次落盘结论是 `up === false`」——所以刚开页面也能看到上一轮的结论。
- **补探失败不抢屏**：已经开着的那张页面留着（用户可能正在看），只亮红点 + 弹提示；手上没有可用页面时才换成提示页。
- 点标签的路径分三种：`ok` → **立刻显示缓存页面**（零等待）再后台补探；未知 → 先探再决定；`bad` → 直接提示页。
- 刷新按钮 `↻` 改成「强制重探 + 重建这张 iframe」，插件刚启动时点它能把页面救回来。

### v1.0.15 改了什么

**两条使用体验上的规则，不是修 bug，是把「图标」和「顺序」变成跟人的预期一致。**

**一、图标记在本地，关机也还在**

以前只存图标的**路径**（`/icon0.png`）。路径只是「去哪儿取」的说明书，PS5 一关机这张说明书就作废，于是卡片退回首字母。

现在多存一份**图标本体**（`entry.iconCache`，data URI）：

| 本次情况 | 显示什么 |
|---|---|
| 连通且拉到图标 | **本次拉到的新图标**（并刷新缓存，插件换图标能跟上） |
| 连通但图标 404 / 拉不到 | **上次缓存的图标** |
| 不连通（关机、换 IP、502） | **上次缓存的图标**，且不再发请求等超时 |
| 从来没有成功拉过一张 | 首字母色块 |

- 抓图用 `fetch(url, {mode:'cors'})` → `FileReader` 转 data URI。**需要插件给 `Access-Control-Allow-Origin`**；不给就只存路径（离线仍旧退回字母），不报错、不刷屏。
- 单张上限 200,000 字符（约 150KB 原图）；`save()` 遇到配额满会**先丢图标缓存保住入口配置**——整份写不进去丢的是所有入口，那才是大事。
- 已知这台机器不通（`probeMap` 判定 bad）时，渲染直接走缓存，**不发网络请求**，所以关机时图标是秒出的。

**二、排序：连通的靠左，其次按常用**

新增「智能排序」并设为默认（设置里可切回 常用优先 / 手动排序）：

1. **在线**（`entry.up === true`）在前，离线/未知在后 —— 判定来源：打开面板时的并发探测、扫描结果、单端口重试；
2. 同组内按 `hits` 降序（点一次 +1）；
3. 再按 `lastAt` 降序（最近用过的靠前）；
4. 最后用端口兜底，保证顺序稳定不来回晃。

`up` 会落盘，所以下次开机不用等探测完就已按上次的在线状态排好，探测定稿后再微调。**`★` 置顶仍然优先于连通性**（那是你手动按的，应该压过自动规则）。（v1.0.19 起排序改为唯一自动规则：连通优先 → 累计使用次数 → 最近使用 → 端口；`★` 只在以上都相同时做次序参考，不再压过连通/常用。）

### v1.0.14 改了什么

**「检测的时候有插件图标，加进面板却变成首字母」。** 图标没坏，是**入口存的主机 IP 过期了**。

1. 面板里每个入口都记着自己属于哪台机器（`entry.host`），拼图标地址时用它：
   `http://{host}:{port}{icon}`。这份记录是**添加那天的 IP**。
2. 实测这条配置里 5 个入口全部钉在 `192.168.1.104`，而面板当前地址是 `192.168.1.102`——
   PS5 换了 IP（DHCP 续租），`.104` 已经 ping 不通了。
3. 「检测」弹窗用的是**刚扫到的那个 IP**，所以缩略图正常；卡片走的是**存储里的旧 IP**，
   `<img>` 连不上 → 退回首字母色块。两边数据源不同，才会出现"检测里有、界面上没有"。
4. 为什么只有 8888 明显：它的 `icon0.png` 响应头是 `Cache-Control: no-store`，每次都真的去拉，
   一拉就失败；8084 的 `favicon.svg` 带 `max-age=604800`，浏览器还留着旧缓存图，看着像正常。
   2878 / 8998 的图标是内联 `data:` URI，跟主机无关，永远不受影响。

**改法**：图标候选表里增加一条「用面板当前 IP 再试同一路径」，**真加载出来才改记录**
（`entry.host` 改成当前 IP 并落盘），加载不出来就还是首字母——不会凭空编一个图标。
另加 1.8 秒的候选切换：旧 IP 那台机器不在线时要等系统 TCP 超时（十几二十秒），
期间图标位置一直空着，现在 1.8 秒没回应就先试下一个候选，实测 **6 秒内**（含页面加载）
图标就从当前 IP 出来了，并且 `entry.host` 已改写成 `127.0.0.1` 落盘。

回归确认：坏路径（404）仍然回退首字母，不会误显示别的图；正常路径照旧直出。

### v1.0.13 改了什么

**下载被迅雷接管、然后失败。** 不是浏览器设置的事，是**应用窗口那个 profile 里真有一个迅雷扩展在跑**。

查证过程（都是本机实测，不是猜）：

1. `%LOCALAPPDATA%\PS5Hub\appwin\Default\Extensions` 里躺着 **22 个扩展** ——
   uBlock、SwitchyOmega、SteamDB…… 还有两个迅雷：
   - `ncennffkjdiamlpmcbajkmaiiiddgioo` 迅雷下载支持 3.52.14 → `disable_reasons=[8192]`，**确实是禁用状态**
   - `popomkonnjgcdagdhgcpcekbdeoibglc` **迅雷下载助手 4.1.8** → `disable_reasons=[]`，**是启用的**
   你说的"插件装了但没启用"，指的是前一个；接管下载的是后一个。
2. 它们为什么会进这个专用 profile：该 profile 登录了 Microsoft 账号并且 `sync.extensions=true`，
   **同步把主浏览器的扩展灌了进来**（不是 Edge 读错了目录）。
3. 用 CDP 抓这个 profile 的目标列表做 A/B（`/json/list`）：
   - 不带参数：11 个 target，**10 个是 `chrome-extension://`**，其中就有
     `chrome-extension://popomkonnjgcdagdhgcpcekbdeoibglc/background.js`
   - 加 `--disable-extensions`：1 个 target，**0 个扩展**
   → 结论坐实。

**为什么交给迅雷就一定失败**：迅雷扩展带 `downloads` + `nativeMessaging`，它会**取消浏览器自己的下载**、
把 URL 甩给迅雷客户端；而 PS5 插件给的是 `http://192.168.x.x:端口/...` 这种**局域网地址**，
迅雷客户端按自己的下载引擎处理不了，于是两头落空：浏览器那边已取消，迅雷这边下不动。

**改法**：应用窗口启动参数加 `--disable-extensions`（这个窗口是壳，不需要任何扩展）和
`--disable-sync`（不许再把主浏览器的扩展灌进来）。**只影响面板窗口，主 Edge 的扩展一个没动。**

### v1.0.12 改了什么

**启动和运行全程不出现任何命令行窗口。** 以前虽然写着 `-WindowStyle Hidden`，但
`.cmd` 自己就是控制台程序——双击那一下，cmd 的黑框先弹出来，后台进程再被"启动后隐藏"，
中间那段闪窗是躲不掉的。

- **新增 `PS5Hub.vbs` 作为主入口**：`wscript.exe` 是 GUI 子系统程序，它用
  `Run(cmd, 0, False)` 拉起本地服务，**窗口从创建那一刻就是隐藏的**（`SW_HIDE`），
  所以连 100ms 的闪窗都没有。`.cmd` 那条路本质做不到这一点。
- **桌面快捷方式改了指向**：不再指向 `PS5Hub.cmd`，而是指向
  `wscript.exe "…\PS5Hub.vbs"`。双击快捷方式 → 全程无窗口。
- **`PS5Hub.cmd` 保留但改为转交 `.vbs`**：万一习惯点它，cmd 自己闪一下（这是 cmd 的
  宿命），然后立刻退出，真正干活的是隐藏的 vbs。
- **新增 `PS5Hub-debug.cmd`**：排障用，故意保留控制台，能看见启动横幅和报错。
- **隐藏模式的报错可见性**（这是无窗口带来的新问题）：
  - 以前 `Read-Host 'Press Enter to exit'` 在隐藏窗口里会**无声无限等一个看不见的回车**，
    用户只看到"点了没反应"。现在致命错误走 `Stop-WithMessage`：写日志 + **弹消息框** +
    退出，并带上日志路径。
  - `PS5Hub.vbs` 启动后自己轮询 `/api/ping`（最多 20 秒），一直起不来说明别处出了问题，
    会弹框提示去看 `%LOCALAPPDATA%\PS5Hub\panel.log`——不会出现"点了像没点一样"。
- 隐藏模式下日志强制开启。

实测：`-Hidden` 启动 → `api/ping` 返回 1.0.12、面板进程 `MainWindowHandle=0`、
有控制台宿主但无可见窗口；关掉面板窗口 → **2.998 秒**进程退出、8799 释放。

### v1.0.11 改了什么

**关掉面板窗口后，Windows 端不退出。** 根因不是"退出没写"，是**判活的依据错了**。

- 老逻辑问的是"进程列表里还有没有带我们 URL 的 `msedge`"。实测：Edge 关掉最后一个窗口后，
  **浏览器进程经常继续留着**（它守着 `--user-data-dir`，还有"启动加速/后台模式"），
  窗口句柄变成 0，进程却还在。于是脚本永远认为"窗口还开着"，`while` 循环不结束，
  面板进程一直挂在那儿——你看到的就是"窗口关了，命令行还在"。
  > 现场证据（关窗 3 秒后）：`msedge 24796` 仍在，`MainWindowHandle=0`；
  > `/api/ping` 照样返回 200；`panel.log` 里没有任何 `app window closed` 记录。
- **现在改成"窗口自己报到"**：页面每 3 秒 `GET /api/beat`，关窗口时在 `pagehide` 里
  `navigator.sendBeacon('/api/bye')`。服务端收到 bye 后 **2.5 秒**收摊；
  一旦有过心跳，**完全不再看进程列表**——进程判断只保留给"页面还没加载出来"时的兜底，
  而且必须"真的有窗口"。
  - **刷新不会误杀**：刷新也会先发 bye，但新页面一加载就重新心跳，而且 `GET /` 本身
    也会取消这次停止（慢机器上刷新超过 2.5 秒也不怕）。
  - **崩溃/强制结束**：心跳静默 120 秒兜底退出。留这么宽是因为后台标签的定时器会被
    浏览器节流到 1 分钟一次。
- 顺带修的两处：
  - `Get-AppWindowPid` 也要求"真有窗口"。否则第二次双击会把一个**看不见的幽灵进程**
    当前台窗口，用户以为"点了没反应"，实际上窗口根本没开。
  - 进程收尾后显式 `exit 0`，不让挂着的异步回调把控制台拖在桌面上。

实测：**关窗 → 2.9 秒后进程消失、8799 端口释放**；模拟刷新（bye 后 0.4 秒再取 HTML），
服务照常存活。

### v1.0.10 改了什么

**图标这次是真的补到底了：把"只补一半"的三条路全堵上。**

1. **检测请求里的端口清单，服务端根本没收到（真 bug）** —— 前端用
   `encodeURIComponent` 拼参数，逗号变成了 `%2C`；服务端只对 `ip` 做了解码，
   `ports=8084%2C8888%2C...` 一个都 `TryParse` 不出来，于是**静默退回内置的 18 个端口**。
   后果有两个，都很难自己看出来：
   - 「⚙ → 扫描设置」里改的端口**从来没生效过**，检测一直在扫内置表；
   - 你自己加的端口（8998 就不在表里）**永远扫不到**，所以它的标题和图标永远补不上。
   现在端口值先做 URL 解码再切逗号，上限放到 48 个。
2. **"只补空图标"这个判定太粗** —— 老入口里存的是当年那个 404 的路径，
   它不算"空"，于是真图标被永久挡在外面。现在配置里多一个 `iconOk`：
   **图标没在界面上真正显示过，就允许被覆盖**。而且**页面声明过的图标优先于
   `/favicon.ico` 兜底**（Breeze 的 base64 SVG 会盖掉先试出来的 ico）。
3. **面板自己补上浏览器的默认行为** —— 没声明图标、或声明的路径加载失败，
   会按 `声明图标 → /favicon.ico → 首字母块` 依次试；哪一条真的显示出来了，
   就把这条写回配置（`icon=/favicon.ico` + `iconOk=true`），下次启动不用重试。
   **手动添加的端口因此一进来就是原图标**，不再依赖识别那一次是否赶巧拿到。
4. **检测端口改成「扫描设置 ∪ 已有入口的端口」**（最多 40 个）。
   手加的端口不必非得塞进候选表，也会跟着每一轮检测一起刷新标题和图标。
5. **手动添加时把主机 IP 记进入口**（以前只靠全局 IP 拼图标地址，IP 一变图标全丢）。
6. **8998（PrefBar）的图标被截断成 `data:image/svg+xml,%3Csvg`** —— 它的图标是
   **带空格的百分号编码 SVG**（`data:image/svg+xml,%3Csvg xmlns='...' viewBox='...'`），
   而抓 href 的正则用 `[^"'\s>]+` 收尾，遇到第一个空格就断了。断掉的串浏览器解不出来，
   于是这个入口**永远**是首字母，跟"有没有解析功能"完全无关。
   现在先整块取出 `<link ...>`，再在标签内部判 `rel`、取 `href`（双引号 / 单引号 / 无引号三种都认），
   Windows 端和安卓端的 `LanScanner` 同步改了。

### 怎么验证的

不是"看着像好了"，是拿真机跑的：

1. 本地 mock 插件页（2878 内联 SVG / 8888 声明 png / 8084 相对 svg / 8998 只有 `/favicon.ico`）
   跑 `-SelfTest`，四种图标全解出来 → 说明服务端解析逻辑没问题，问题在**参数没传到**和**回填判定**上。
2. 把 5 个入口按你反馈的状态写进配置（2878 空图标、8084 存了个 404 的 `/nope.png`、
   8520 名字还是「端口 8520」、8888 本来就正常、8998 是手加的且不在候选表里），
   对着真机 `192.168.1.104` 点一次「检测」，逐个读 DOM 里 `<img>` 的 `naturalWidth`：
   **5 个全部 `loaded=true`**，名字也换成了页面真标题（`PrefBar — 控制中心`、`Pan-DL`）。

这条链路现在有三段：**服务解析 → 扫描结果回填 → 渲染时自愈**。
任何一段单独失效，图标最多晚一步出现，不会再永久卡在首字母。

### v1.0.9 改了什么

**三个跟图标和 IP 有关的毛病，根子都在"只做了一半"。**

1. **2878、8998 这类页面显示首字母，浏览器里却正常** —— 查下来是**两个**原因，都不是"路径没拼对"：
   - 2878（Breeze）的图标根本不是一个文件，而是内联在 HTML 里的
     `data:image/svg+xml;base64,...`（5KB 的 SVG）。以前按"太长/不是路径"把它丢了。
     现在原样保留给页面当 `<img src>`，连请求都省了。
   - 8998 这类当时判断是「页面不声明图标、靠浏览器默认去要 `/favicon.ico`」。
     **这条判断是错的（v1.0.10 更正）**：8998（PrefBar）确实声明了图标，
     只是那句 `href` 里带空格，正则被截断了。`/favicon.ico` 这一步本身仍然需要，
     但只认图片字节（魔数或 `image/*`），防止把 `200 + HTML` 的错误页画成图标。
     并发一轮、总预算 450ms，检测不变慢。
2. **电脑端所有插件都没有原图标** —— 老入口的图标字段是空的，加的时候还没有解析功能，
   之后再没机会补。现在每次检测成功会**回填空图标**（只填空值，不覆盖手动改过的），
   名字还停在「端口 2878」的也顺手换成页面的真标题。
3. **IP 填 192.168.1.102 就扫不到（PS5 实际是 .104）** —— IP 框有值时只打那一台，
   打不通就只回一句"未检测到"。现在**一台都没应答会自动退回整段再扫**，
   扫到别处就把 IP 框切过去并明说换成了哪个。

**顺手抓到第三个 bug（不在反馈里，但会让人以为"名称识别不准"）**：编码判定原来是
「只要文本里出现替换符，就整段按 GBK 重解」。真机 2878 的中文标题因此被解成
`椋庢墖鏇茬嚎`。现在**声明优先**（响应头 `charset` → `<meta charset>`），
没声明才两种都试、按替换符占比选，声明了 utf-8 就绝不改押。

顺带：相对图标路径按页面**最终地址**解析（`/` 跳 `/web/` 时 `favicon.png` 不再 404），
配置里只存站内路径、不存 IP，换 IP 图标照样能用；`-SelfTest` 加了 `-SelfTestPorts`，
`-Diagnose` 可打印每个端口的编码判定中间值。

### v1.0.8 改了什么

**Windows 端不再是"浏览器标签页"，改成独立应用窗口**，用起来跟安卓版一致：
双击 → 直接出窗口；关窗口 → 服务自己退出。

1. 窗口用 Edge 的 Chromium `--app` 模式：无地址栏、无标签、独立任务栏按钮、
   独立配置目录（不会并进你平时用的浏览器会话）；
2. 启动器 `PS5Hub.cmd` 以隐藏方式起后台服务，**不再留命令行黑框**；
3. **单实例**：已在跑时再次双击，只把已有窗口叫到前台，不会起第二个服务；
4. 关窗即退：主循环从阻塞 `AcceptTcpClient` 改成 200ms 轮询，顺带盯窗口存活；
5. 桌面快捷方式 + PS5 图标（`Make-Shortcut.cmd` 一键生成）。

### v1.0.7 改了什么

**顶栏 + 标签栏压到更小**，横竖屏都减了，横屏减得更多（横屏高度本来就紧张）：

| 视口（3 个标签） | 改前占屏 | 改后占屏 | 插件页可用高度 |
|---|---|---|---|
| 竖屏 500×900 | 97px | **82px**（-15） | 652 → 667px |
| 横屏 900×500 | 104px | **72px**（-32，-31%） | 245 → **277px**（+13%） |

做法：全局字号 14→13.5px、按钮/输入框内边距 6→4px、顶栏内边距 6→3px、
标签栏 5→3px、标签内边距 5px→3px、标签间距 2→1px、logo 26→23px、
红点 7→6px、IP 框 148→134px；新增 `@media (max-height:520px)` 一档专门给手机横屏
（顶栏 2px、标签栏 2px、标签 2px，标签名 11.5px）。
**可读性下限守住**：按钮实际高度仍 ≥26px、标签名 ≥11.5px、端口数字 ≥10.5px。

### v1.0.6 改了什么

1. **8520 认领了**：`zhengyuechushi/quark-dl-native`（页面标题 `Pan-DL`，夸克网盘下载），
   写进内置名表，抓不到 `<title>` 时也用这个名；
2. **端口没响应时只留「重新检测」**，去掉「仍然尝试加载」——不通时硬加载只会得到白屏；
   重试仍不通会再轻提示一次「还是连不上 :端口」，不会点了没动静。

### v1.0.5 改了什么

1. **第一次打开自动检测一次**，不必先点「检测」；
2. 候选端口按社区端口总表从 6 个扩到 **18 个**（8080/7070/8081/8082/5905/8844/9999/17382/…）；
3. **检测快了一个量级**：Windows 端加 ARP 预筛（6388ms → 993ms），安卓端改主机优先 + 连续超时提前放弃；
4. 设置面板最底下加了**版本号**，扫描设置里显示**上次检测耗时**。

---
