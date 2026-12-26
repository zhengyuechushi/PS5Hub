# PS5Hub 用 Rust 改造：可行性分析、利弊与方案

> 结论先行：**能用 Rust 改，但只值得改 Windows 端那一层壳（约 1,200 行 C#）；网页界面和 Android 端不该动。** 若只是"听说 Rust 火"就全量重写，得不偿失。本文只做分析，未改任何代码。
> 依据：v1.0.22 当前仓库实测数据（2026-12-27 盘点）。

## 一、项目现状盘点

| 部分 | 技术 | 规模 | 发布形态 |
|---|---|---|---|
| 网页界面（唯一真源） | 纯 HTML/CSS/JS，零依赖 | `web/index.html` 1,992 行 / 93.9 KB | 编进 Windows 程序 + Android assets |
| Windows 端 | C# / .NET 8 WinForms + WebView2 | 8 个文件共 1,223 行 | 单文件 exe 1.35 MB（依赖 .NET 8 Desktop Runtime + WebView2）；绿色版约 1.4 MB |
| Android 端 | Kotlin + 系统 WebView，无第三方库 | MainActivity 307 行 + LanScanner 302 行 | APK 约 672 KB |
| 旧脚本 | PowerShell（已归档，不参与发布） | 975 行 | `windows/legacy/` |

Windows 端实际职责只有三件事：**本地 HTTP 服务（/api/ping、/api/scan 等）+ 局域网扫描识别（ARP 预筛、TCP 探测、标题/图标解析、GBK/UTF-8 判定）+ WebView2 窗口宿主**。它没有任何业务界面代码，所有界面都在 `index.html` 里。

当前最大的用户成本是：Windows 端需要系统先装 **.NET 8 Desktop Runtime (x64)**（约 50 MB 安装包）和 WebView2 运行时，这也是上一版把自包含（66.7 MB）改成框架依赖（1.35 MB）后留下的唯一门槛。

## 二、能不能用 Rust 改？

**能。** 常用路径是 `wry`（Tauri 团队维护的 WebView2 绑定）+ `tao`（窗口）。它们和现有 C# 方案做的是同一件事：开一个系统 WebView2 窗口加载本地 HTTP 页面。局域网扫描用 `std::net`/`socket2`（或 `tokio`），HTTP 抓取用 `reqwest`，GBK 解码用 `encoding_rs`，JSON 用 `serde_json`，Windows API（单实例、弹窗、ARP 结果读取）用 `windows` crate，图标资源用 `winres`/`embed-resource`。

**但"能"不等于"值得"。** 下面分开说。

## 三、利

1. **去掉 .NET 8 Desktop Runtime 前置**：Rust 编译成原生 exe，用户只需系统自带的 WebView2（Win11 及正常更新的 Win10 自带）。这是最实在的收益——直接消除上一轮被迫做的"缺运行时弹窗提示并引导下载"。
2. **体积更小**：预计单文件约 **2–6 MB**（估算，实际以编译为准，取决于是否静态链接 MSVC CRT、wry/tao 版本），对比现在 1.35 MB + 必须另装 .NET 运行时，对用户的"净安装成本"是降低的。
3. **进程启动和内存略优**：无 .NET 运行时初始化、无 GC。但页面加载和扫描耗时才是体感大头（WebView2 启动占多数），语言层面收益有限。
4. **单一原生二进制、无运行时版本冲突**；Rust 侧工具链稳定（`cargo`、单测、`clippy`、`fmt`）。
5. **若未来要加 macOS/Linux 版**，Rust + wry 的跨平台底子比 WinForms 好。但当前只发 Windows，这属于"以后可能"，不应作为当前理由。

## 四、弊与风险

1. **重写与回归成本**：约 1,200 行 C# 不是大工程，但里面有一批踩出来的边角行为要逐条重做并重测：ARP 预筛与超时兜底、GBK/UTF-8 按替换符占比选码、data URI 图标截断修复、单实例、关窗即退、数据迁移（`%LOCALAPPDATA%\PS5Hub` 与绿色版 `PS5Hub-data`）、旧版迁移标记等。已有 CDP 验收脚本可以复用，但 Rust 窗口的调试入口要重做。
2. **WebView2 的那台机器白屏坑要重新踩**：之前 C# 侧定位到 WebView2 GPU 合成不出画面，才默认加 `--disable-gpu`。wry 里必须同样验证 `browser_args` 是否能透传、窗口是否正常绘制；这不是必然复现，但必须在目标机器实测。
3. **WebView2 运行时缺失检测要自己写**：C# 有 `CoreWebView2Environment.GetAvailableBrowserVersionString()`，Rust/wry 侧要自己查注册表或等创建失败再弹窗，体验略差、代码略多。
4. **WebView2Loader.dll 的打包**：现有绿色版里带着 `WebView2Loader.dll` 和 `runtimes/win-x64/native/` 目录；Rust 侧也要处理加载器是静态链接还是随 exe 发布（需实测确认，标待核实）。
5. **Windows GUI 生态成熟度**：WinForms 开箱即用（消息循环、窗体、高 DPI、托盘、单实例一行代码）；wry/tao 能行，但文档/示例少、版本迭代快、API 变动多，遇到底层问题要读 Tauri 源码。WinForms 上踩过的坑（Dock、DPI、WebView2 初始化）在 Rust 里要再踩一遍。
6. **工具链门槛**：Rust 在本机未安装（实测 `rustc`/`cargo`/`rustup` 都没有，`~/.cargo`、`~/.rustup` 不存在）。Windows 上还需要 MSVC 链接器（Visual Studio Build Tools），是否已有待核实；这套工具链 + 依赖缓存通常几百 MB 到 1 GB+，对只有一个人维护的项目是真实负担。
7. **项目会变成三种语言**：网页是 HTML/JS（1,992 行不动），Android 是 Kotlin，Windows 变 Rust。改一个功能要在两处改（HTML 是共用的，所以还行），但新人/未来的你接手时门槛提高。
8. **杀软误报**：新的未签名 Rust exe 同样可能被 SmartScreen/杀软拦，和 C# exe 一样要签名或加白，不会因为换语言消失。
9. **Rust 的"火"不是理由**：这个项目没有并发安全、内存安全、性能瓶颈的问题（1200 行桌面壳 + 网络超时为主的扫描）。语言转换不会让"扫不到 PS5"变少，也不会让界面更好用。

## 五、四个方案对比

| 方案 | 做法 | 工作量（参考） | 结论 |
|---|---|---|---|
| **A. 只重写 Windows 壳**（推荐若要动） | Rust + wry/tao 重写 Windows 端，保留 `web/index.html`、Android、发布脚本逻辑；复刻单文件/绿色版两种形态和现有数据路径 | 熟悉 Rust：约 3–5 人天（含目标机器回归）；不熟 Rust：约 6–10 人天 | 收益明确（去 .NET 依赖），范围可控 |
| B. 全量 Rust 重写 | Windows 用 Rust；Android 也用 Rust（NDK/JNI 写 WebView 壳、重写扫描） | 2–4 周起 | **不推荐**：Android 现在 672 KB、Kotlin + 系统 WebView 已经很轻，换 Rust 只会更重更复杂 |
| C. Rust 只做扫描核心，C# 壳保留 | 编成 Rust 库/sidecar 给 C# 调 | 2–3 人天 | **不推荐**：双语言、双进程/FFI 复杂度，换来的只是扫描实现换语言；.NET 依赖仍在 |
| D. 维持现状 | .NET 8 + WinForms | 0 | 当前最省；唯一门槛是 .NET 8 Desktop Runtime |

补充：**网页界面（1,992 行 HTML/CSS/JS）不在任何重写方案里**——Rust 不会、也不应该重写它，三端共用一份，改了它 Windows/Android 一起变。

## 六、推荐：先做 1–2 天 spike 再定

如果动机是"去掉 .NET 运行时这个安装门槛"或"个人想借项目练 Rust"，按方案 A 走，但先花 **1–2 天**做一个最小验证，把风险落在前面：

1. 装 Rust 工具链（确认 MSVC 链接器可用）。
2. 写一个最小 `wry` 窗口：加载 `http://127.0.0.1:8799/`，起一个 `tiny_http`/`axum` 服务托管 `web/index.html`，验证页面能正常显示（含这台机器 WebView2 GPU 白屏问题是否需要 `--disable-gpu`）。
3. 用 `--selftest` 等价逻辑复跑一遍扫描：ARP 预筛 + TCP 探测 + 标题/图标/GBK 解析，和 C# 结果比对。
4. 打包一个 release 单文件 exe，实测体积、WebView2 运行时缺失时的表现、图标资源。

**通过标准**：窗口正常显示、扫描结果与现版一致、单文件可用且无需 .NET。任一条不达标就承认"继续留在 C#"更省。

## 七、需要你回答的问题（决定要不要做）

1. **动机是什么？** 是"不想让用户装 .NET 运行时"、"想学/用 Rust"、还是"Rust 看起来更流行"？如果只是最后一条，建议维持现状。
2. **你或后续维护者熟悉 Rust 吗？** 不熟的话，方案 A 的维护成本要按 2 倍估。
3. **要不要保留 Android 端不动？** 我的建议是 Android 端完全不动（Kotlin 已是该平台最优解）。

## 八、直接回答"能不能"

- **技术上能**：Windows 壳 1,223 行，Rust + wry 完全可以重写，预计 3–5 人天（熟悉 Rust 的前提下），去 .NET 依赖是实打实的收益。
- **工程上不建议全量**：网页、Android 保持原样；只改 Windows 壳。
- **先别动**：建议先按第六节做 1–2 天 spike 验证 wry + WebView2 在目标机器上的表现，再决定是否立项。
