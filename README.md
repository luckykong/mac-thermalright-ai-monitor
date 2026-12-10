# MacTR —— 利民 LCD 上的 AI Agent & 系统监控

[中文](README.md) · [English](README.en.md)

<p align="center">
  <img src="img/app-icon-v1.4.1.png" width="112" alt="MacTR App 图标">
</p>

把利民 CPU 散热器上的 1920×480 LCD 变成一块实时仪表盘,既显示 Mac 的系统状态,**又能看到你的 AI 编程助手此刻在干什么** —— 全部原生运行于 macOS,无需 Windows。

![MacTR 1920×480 仪表盘截图](img/dashboard.png)

![仪表盘](img/dashboard.gif)

两个 agent 都空闲半小时后的“时钟布局”：

![时钟布局](img/dashboard-clock.png)

<sub>上图均由当前渲染器使用内置的确定性演示数据生成，不包含本机指标、
会话内容或脚本输出；实际 LCD 与预览窗口使用同一套 1920×480 渲染路径。</sub>

> 基于 [beret21/MacTR](https://github.com/beret21/MacTR) 改造,核心是一块实时追踪
> [Claude Code](https://claude.com/claude-code) 与 [Codex](https://openai.com/codex)
> 会话的 **AI Agents** 面板。

## 亮点

### 🤖 AI Agents 面板
读取**本地**的 Claude Code 和 Codex 会话日志(只读),左右并排显示每个 agent 的:

- **当前项目**和**它最后说的话** —— 第一句话放大成标题(24 px 加粗,最多两行),其余按正文排;消息里的 Markdown 表格会被渲染成对齐的表格,而不是原始的 `| … |` 文本。
- **同时开着几个会话时** —— 每个 agent 只有一张卡片,显示最需要你看的那个会话:有在等你回复的就显示它,否则显示正在工作的,都没有才显示最近的一个;名字旁边标出其余的(`另有 2 个在工作` / `另有 1 个在等你`)。Codex 自己派生的子代理会话不算在内。
- **计划 / 步骤进度** —— `步骤 4/6` 徽章 + 分段进度条,从 Codex 的 `update_plan` 和 Claude 的 `TodoWrite` 解析而来。上一轮已完成的旧计划会自动消失。
- **今日 Token 用量** —— 总量 + In/Out,用简洁的 `万 / 亿` 格式。是否把命中提示词缓存、被重复读取的上下文算进去,可在设置里自行选择(见下)。
- **剩余额度** —— 剩余百分比 + 重置倒计时,5 小时与 7 天两个窗口并排显示(Codex 的 Pro / Pro Lite 账户没有 5 小时限制,只显示 7 天)。Codex 直接从会话日志里的 `rate_limits` 读取;Claude 的额度要联网查询(见下)。剩余 ≤ 10% 时这个窗口换成红底白字;agent 此时既没在工作也没在等你的话,整张卡片的边框也变红。
- **实时状态** —— 写在每张卡片的右上角,同时用卡片边框表示:`工作中`(绿色,边框缓慢呼吸)、`等你回复`(琥珀色标签 + 琥珀色边框,刚进入这个状态的 10 秒整张卡片闪烁,之后保持常亮,最长 15 分钟)、`空闲 · 3 小时前`(卡片不着色,文字降一级灰度)。状态只用绿 / 琥珀两种颜色,不再用 agent 自己的品牌色。
- **长时间运行的命令** —— 构建、测试跑起来时会话日志是不出声的。只要最后一条记录是一次还没返回结果的工具调用,卡片最长 30 分钟内都保持 `工作中`,静默超过 90 秒后改写成 `工作中 · 已 3 分钟`;两步之间(模型在思考)最长保持 5 分钟。按 Esc 中断的回合(Claude 的 `[Request interrupted by user]`、Codex 的 `turn_aborted`)直接算空闲。注意:工具在等你批准权限时,日志里看不出区别,也会显示成 `工作中 · 已 N 分钟`。

### 🖥️ 系统面板

左侧是 3 × 2 的等宽网格：上排 CPU / GPU / 内存，下排网速 / 自定义卡片 /
时钟；右侧 Claude 和 Codex 各占一张大卡片。

**两个 agent 都空闲超过 30 分钟后，版面自动换成“时钟布局”**：时钟和自定义卡片换到
右侧两张大卡片上（时钟 168 px，自定义卡片的字号按 1.6 倍放大），Claude 和 Codex
收成网格里的两张小卡片，只留上次活动时间、项目、最后一句话、今日 Token 和额度。
任何一个 agent 开始工作或等你回复，下一次采集时就换回来。八张卡片的外框在两种
布局里完全相同，换的只是内容。可在“设置 → 显示 → 面板内容”里关闭。

整个版面按“坐在半米外扫一眼就能读出来”设计。这块屏是 9.16 英寸、216 PPI，
1 px 只有 0.118 mm，所以最小的字是 16 px（约 1.9 mm），消息正文 20 px，关键读数
28–40 px，时钟 82 px。

**颜色只用来表达状态。** 数据默认用同一种蓝色（第二序列用深一档的蓝：上传、能效核）；
琥珀色和红色只留给需要你注意的情况——占用 ≥ 80% / ≥ 95%、温度 > 90 °C / > 100 °C、
内存有压力 / 严重、额度或磁盘剩余 ≤ 25% / ≤ 10%。平时面板上没有琥珀色和红色，出现了就值得看一眼。

**少数几种情况会让整张卡片的边框变红**，让你隔着房间也知道该看哪张：macOS 报告
散热吃紧（thermal state 为 serious 或 critical，也就是系统已经在为降温限制性能）、
内存压力为“严重”、磁盘剩余 ≤ 10%、agent 额度剩余 ≤ 10%。占用率和温度的度数
本身都不在其内——M4 Pro 所有核心跑满时芯片就在 100–105 °C，macOS 认为这是
正常状态，这时温度数字是红的，卡片边框不变。

- **CPU** —— 占用率环形表（百分比在环内）、温度大字、1 分钟负载，底部是每核柱状条（性能核浅蓝、能效核深蓝）；标题右侧是开机运行时间。温度经 IOHIDEventSystemClient 读取，无需 sudo。
- **GPU** —— 利用率环形表、温度、显存占用，底部是 Renderer / Tiler 两条细分进度条，标题栏显示芯片名。
- **内存** —— 按内存压力着色的占用环、已用 GB、交换区，以及“活跃 / 常驻 / 压缩”的堆叠条。
- **网速** —— 所有物理接口的实时 ↓ / ↑ 速度各占一行大字，标题栏给出 30 秒窗口内的峰值，下方是镜像趋势图。趋势图用固定的对数刻度（10 KB/s 是两成高、1 MB/s 六成、10 MB/s 八成、100 MB/s 满格），柱高本身就代表量级——不再按窗口内的最大值自动缩放，也不再按速率变色。
- **时钟** —— 全面板最大的字：时与分，下面是日期。默认不显示秒——状态面板上没有人读秒，文字图层也因此每分钟才重画一次。想要的话在“设置 → 显示 → 面板内容”里打开：秒数以小一号的灰字跟在时分后面，只重画那两个数字所在的小矩形；面板因此至少每秒送一帧，Eco 的空闲刷新从 2 秒一帧变成 1 秒一帧。
- **风扇** —— 时钟卡片日期下方一行：转子固定在左侧，随转速改变动画速度，风扇停转时转子也停。单风扇 Mac 只显示一个读数，多风扇用 `×N` 汇总；`FANLESS` 与 `N/A` 含义不同。
- **磁盘** —— 风扇下面一行：个人文件夹所在卷的剩余空间（和访达里的“可用”同一个数）和一条已用比例的进度条，每分钟读一次。和额度一样平时是蓝色，剩余 ≤ 25% 变琥珀、≤ 10% 变红。
- **最忙的进程** —— 时钟卡片最下面一行：过去几秒里占用 CPU 最多的进程名，括号里是它占单个核心的百分比（和活动监视器的算法一样，8 个核心跑满是 800%），行尾是内核记在它名下的 CPU 功耗（瓦）。占用不到 20% 时名字用灰色，机器真的在忙时才显眼。两点限制：只统计**你自己账户下**的进程，`WindowServer`、`kernel_task` 和系统守护进程读不到——没有特权的程序只能读自己账户的进程，`ps` / `top` 看得到它们是因为装成了 setuid root，而每隔几秒起一次 `ps` 的开销大约是现在这种读法的十倍；Intel Mac 的内核不按进程记能耗，不显示功耗。
- **进程数** —— 默认不显示，在同一处设置里打开后写在风扇那一行的右侧（`进程 612`）；风扇读数太长时省掉 `RPM` 单位给它让位。

### 🧩 自定义脚本卡片

- 可在设置中选择脚本文件、自定义卡片名称，并设置 5 秒到 24 小时的循环间隔。
- `.sh`、`.zsh` 和 `.command` 通过系统 `/bin/zsh` 运行；其他文件必须有可执行权限和有效 shebang。
- 只显示纯文本 `stdout/stderr`；输出上限 8 KB，ANSI 控制序列会移除。
- 同一个脚本不会重叠执行，并会按间隔自动设置超时；失败时保留上一次成功输出并显示状态。
- 正文字号可选“自动 / 小 / 中 / 大”。自动模式会选择能完整显示内容的最大字号并垂直
  居中；短天气摘要会明显放大，6 位验证码使用大号居中排版，长文本则逐级缩小并在
  超出容量时安全截断。如果再小一两档就能让每一行都不被从中间折断，会优先用那个字号。
- 标题右侧显示上次成功运行距今多久（`刚刚` / `5 分钟前`），出错时换成红色的 `错误`。

### ⚙️ 底层
- **三档性能模式** —— `Eco` 是默认档，为常驻运行设计；`Balanced` 让动画更连贯，
  `Smooth` 达到面板上限的电影帧率。各档会同时调整帧率和指标采集节奏。
- **低资源渲染** —— 复用 1920×480 栅格和预览帧，亮度处理使用优化的 C 查找表，
  状态更新与本地 Agent 日志扫描均有限流，不再为每帧堆积任务或图像缓存。
- **USB 热插拔** —— 插拔、睡眠/唤醒后自动重连。
- **本机预览** —— 可随时从菜单栏打开；也可选择在 LCD 断开时自动显示。
- **菜单栏应用** —— 后台运行、无 Dock 图标，关闭预览和设置窗口不会退出。
- **双语界面** —— 首次运行默认使用简体中文；可从菜单栏或“设置 → 通用”
  随时切换为 English，菜单、设置窗口、状态提示和 LCD 仪表盘会立即同步更新。
  语言选择会持久保存。

性能模式的主要取舍是动画流畅度和指标时效性；USB 输出分辨率始终保持
1920×480，不会因节能而降低画质。

| 模式 | 活跃动画（Agent 工作中 / 刚完成） | 仅风扇转动 | 空闲刷新 | 适用场景 |
|---|---:|---:|---:|---|
| Eco（默认） | 2 fps | 1 fps | 2 秒/帧 | 长时间常驻，占用最低 |
| Balanced | 12 fps | 6 fps | 1 秒/帧 | 动画更连贯 |
| Smooth | 24 fps | 24 fps | 0.5 秒/帧 | 电影帧率，风扇等小动画也一样 |

面板以 48 Hz 刷新，而且固件每 2 次刷新才接收一帧 —— 24 fps（电影帧率）就是这块
屏的硬件上限。动画帧率因此只取 48 的整数分频（24 / 12 / 6 / 2 / 1），每一帧都停留
相同的刷新次数；30 fps 在这块屏上送不进去，即使能送也会变成 2-1-2-1 的交替停留。
画面没有东西在动时，循环退回到跟着时钟秒针走；Eco 的 2 fps 和 1 fps 也是对齐到
时钟的。

24 fps 时由面板来定节拍。一帧光传输就要 25–30 ms（约 9 MB/s），占掉两次刷新
41.7 ms 的大半，所以下一帧在上一帧还在传输时就已画好、编码好，面板一确认上一帧
就立刻发出；这一档的 JPEG 质量取 0.8（其余为 0.9），给传输留出余量。在 M4 Pro +
1920×480 面板上实测，Smooth 每 10 秒 241 帧全部恰好停留 2 次刷新；Balanced 的
12 fps 由严格定时器发出，帧间隔 83.3 ± 0.1 ms。

每一帧只重画会动的部分：背景和卡片底板缓存一次，文字和图表每分钟（或数据更新时）
画一次，风扇转子（以及打开时的秒数）每帧只擦除并重画各自所在的小矩形，工作中的 Agent
卡片只重画呼吸的那一圈边框；什么都没动的一帧不重画任何像素。亮度和 180° 旋转也只处理
这些矩形，JPEG 直接从处理好的缓冲区编码。在 M4 Pro 上单帧主机侧开销从约 12.8 ms 降到 3 ms 以内。

同一台 M4 Pro 连接面板、Agent 工作中的稳态实测（启动 8 秒后取 45 秒）：

| 版本 / 模式 | 动画帧率 | 功耗 | CPU（占单核） |
|---|---:|---:|---:|
| 1.4.7 Eco | 2 fps | 0.06–0.07 W | 约 9% |
| Eco | 2 fps | 0.017–0.023 W | 约 5% |
| Balanced | 12 fps | 0.04–0.08 W | 约 18% |
| Smooth | 24 fps | 0.13–0.18 W | 27–39% |

帧率相同时，Eco 的 CPU 约为 1.4.7 的一半，功耗约为三分之一到四分之一。启动的
前几秒另需 7–12 J（扫描 Agent 日志，随当天日志量增长）。物理内存约 45 MB。
每档测了两到四次，范围就是这几次的结果：同样的工作量花多少电，取决于机器上
其他负载把核心推到多高的主频。同一个构建、执行的指令数几乎一样，机器清闲的
下午读到 0.013 W，晚上机器忙时读到 0.026–0.029 W。所以比较两个版本要在同一
时刻交替着测，不能拿不同时间的读数相减。不同 Mac、日志规模和采集状态也会有差异。

### 🕘 菜单栏、开机自启与定时

- 在菜单栏直接暂停/恢复 LCD、重连设备、打开预览和设置。
- 菜单栏的“语言”子菜单和设置页顶部均可选择“简体中文 / English”；
  切换无需重启 App。
- 使用 macOS 原生 `SMAppService` 设置登录时自动启动，无需手写 LaunchAgent。
- 每日计划可在指定时间暂停 LCD，并在另一时间自动恢复；支持跨午夜时段。
- 关闭动作也可以选择“退出整个 App”。退出后进程无法自行定时恢复，只能手动启动或等待下次登录自启。
- 亮度、旋转、刷新率、预览行为和定时设置都会持久保存。
- 亮度是一条色调曲线，不是整体乘一个系数：卡片背景只提升三成，中间调按 gamma 曲线
  提亮，接近白色的部分仍保留层次。调高亮度时背景依然是深色，文字与背景的对比度和
  主次文字之间的差别不会被拉平（旧算法在 6 档时把正文对比度从 5.2:1 压到 3.4:1）。

<table>
  <tr>
    <td width="36%"><img src="img/menu-bar-v1.4.1.png" alt="MacTR 原生菜单栏控制"></td>
    <td width="64%"><img src="img/settings-v1.4.1.png" alt="MacTR 简体中文语言设置"></td>
  </tr>
</table>

<sub>菜单图来自正在运行的原生 `NSMenu`；设置图来自同一版 App 的真实 SwiftUI 界面。</sub>

## 发布方式

本仓库**不再公开提供预编译 App、DMG 或 ZIP**。GitHub Releases 只保留版本记录
以及 GitHub 自动生成的源码压缩包；这些 `Source code` 文件不是可执行程序。

这个做法是在界面还带有 Bongo Cat 与皮卡丘两个第三方装饰素材时定下的，它们的
美术版权不属于本项目。1.4.7 及更早的版本仍然包含这些素材，请不要重新分发那些
版本的构建产物。1.5.0 起两个桌宠连同素材已一起移除，源码和由它构建出的 App
里不再有第三方美术素材。

## 硬件

| | |
|---|---|
| **产品** | [利民 Trofeo Vision 9.16 LCD](https://www.thermalright.com/product/trofeo-vision-9-16-lcd-black/) |
| **屏幕** | 9.16" IPS,1920 × 480 |
| **接口** | USB Type-C(USB 2.0) |
| **设备** | `0416:5408`(LY Bulk 协议) |

## 运行要求

- Apple Silicon Mac(M1–M5)
- macOS 15(Sequoia)或更新
- 利民 Trofeo Vision 9.16 LCD（不连接硬件时仍可手动打开本机预览）

## 从源码打包独立 App

以下步骤会在本机生成可复制到其他 Apple Silicon Mac 的独立 App、DMG 和 ZIP。
最终 App 会内置 libusb；目标 Mac 不需要 Homebrew、Swift 或 Xcode。

### 1. 准备构建环境

- Apple Silicon Mac，macOS 15 或更新版本。
- 支持 Swift 6.1 的 Xcode / Command Line Tools（建议 Xcode 16.3 或更新版本）；
  只使用 Command Line Tools 时也要确保 `swift`、
  `xcrun`、`clang`、`make`、`codesign`、`hdiutil` 和 `iconutil` 可用。
  注意 **Command Line Tools for Xcode 27.0** 自带的 macOS 27 SDK 把 SwiftUI 的
  `@State` 改成了宏,却没有附带实现它的 `SwiftUIMacros` 插件,直接 `swift build`
  会报 "plugin for module 'SwiftUIMacros' not found"。`scripts/test.sh` 和打包脚本
  都会通过 `scripts/sdk-env.sh` 自动改用机器上仍保留的 26.x SDK;手动构建时请先
  `source scripts/sdk-env.sh`(完整 Xcode 不受影响)。
- [Homebrew](https://brew.sh/) 提供的 `pkg-config`。打包脚本会自行下载并从
  源码构建固定的 libusb 1.0.30，不使用 Homebrew 的 libusb 作为运行依赖。

```bash
xcode-select --install                 # 已安装时系统会提示
brew install pkg-config

swift --version
xcrun --sdk macosx --show-sdk-path
pkg-config --version
```

### 2. 获取源码

```bash
git clone https://github.com/luckykong/mac-thermalright-ai-monitor.git
cd mac-thermalright-ai-monitor
git checkout main
```

### 3. 生成独立安装包

```bash
chmod +x packaging/build-release.sh
./packaging/build-release.sh
```

脚本会依次完成：

1. 下载 libusb 1.0.30 源码并核对固定 SHA-256。
2. 以 macOS 15、arm64 为目标编译 libusb 和 MacTR。
3. 创建完整的 `MacTR.app`，把 libusb 和许可文件放入 App。
4. 清除 Homebrew、SwiftPM 缓存及开发机绝对路径依赖。
5. 对 App 做 ad-hoc 签名，生成 DMG、ZIP 和校验文件。

主要输出：

```text
.build/release-package/MacTR.app
dist/v<版本>/MacTR-v<版本>-macos-arm64.dmg
dist/v<版本>/MacTR-v<版本>-macos-arm64.zip
dist/v<版本>/SHA256SUMS.txt
dist/v<版本>/AppIcon.icns
dist/v<版本>/app-icon.png
```

`<版本>` 取自 `Sources/MacTR/Resources/Info.plist` 的 `CFBundleShortVersionString`
(例如 `1.5.0`)。`dist/` 下前三项是分发产物,后两项是打包过程中生成的图标副本。

### 4. 验证产物

```bash
codesign --verify --deep --strict --verbose=2 \
  .build/release-package/MacTR.app

otool -L .build/release-package/MacTR.app/Contents/MacOS/MacTR

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  Sources/MacTR/Resources/Info.plist)"
cd "dist/v${VERSION}"
shasum -a 256 -c SHA256SUMS.txt
hdiutil verify "MacTR-v${VERSION}-macos-arm64.dmg"
```

`otool -L` 的结果中不应出现 `/opt/homebrew`、`.build` 或开发机绝对路径。

### 5. 在另一台 Mac 上首次运行

打开 DMG 并把 `MacTR.app` 拖入“应用程序”，或解压 ZIP 后移动 App。当前构建
只有 ad-hoc 签名，没有 Apple Developer ID 公证；首次启动请按住 Control
点击或右键点击 App，选择“打开”并确认一次。不要全局关闭 Gatekeeper。

### 快速调试构建

只在当前开发机调试、无需生成独立 App 时，可以使用 Homebrew 的 libusb：

```bash
brew install libusb pkg-config
swift build -c release
.build/release/MacTR --preview
```

这个快速构建可能依赖 `/opt/homebrew`，不能直接复制给其他 Mac；跨设备使用请
运行上面的 `packaging/build-release.sh`。

### 运行测试

```bash
./scripts/test.sh
```

测试使用 swift-testing。它随命令行工具一起安装，但 Swift 6.4 之前的 SwiftPM
不会自动把它的 framework 与动态库目录加入搜索路径，直接执行 `swift test` 会报
`no such module 'Testing'`；SwiftPM 6.4（Command Line Tools 27）能自己找到 framework，
却会随机找不到它的宏插件（"plugin for module 'TestingMacros' not found"）。上面的脚本
两种情况都处理：老工具链补齐搜索路径，新工具链用 `-load-plugin-library` 显式加载
`libTestingMacros.dylib`；装了完整版 Xcode 时直接调用 `swift test`。

## 运行模式

```bash
.build/release/MacTR                 # 菜单栏应用(有 LCD 走 LCD,没有则安静驻留后台)
.build/release/MacTR --preview       # 强制打开本机预览窗口
.build/release/MacTR --demo          # 用内置演示数据驱动 LCD
.build/release/MacTR --snapshot x.png --cores 10        # 渲染一帧演示数据到 PNG
.build/release/MacTR --snapshot x.png --cores 10 --language en  # 渲染英文仪表盘
.build/release/MacTR --snapshot x.png --cores 10 --scene idle   # 演示数据的三种场景:busy(默认)/ idle(时钟布局)/ alarm(所有告警)
.build/release/MacTR --snapshot x.png --cores 10 --seconds --processes   # 打开秒和进程数;--no-ambient 关闭时钟布局
.build/release/MacTR --snapshot x.png --redact-agents   # 真实系统指标 + 脱敏会话文本
.build/release/MacTR --snapshot x.png --use-preferences --warmup 35   # 按已安装 App 的设置渲染（语言、自定义卡片），预热到网络曲线填满
.build/release/MacTR --snapshot x.png --cores 10 --brightness 6   # 按亮度 6 档送给面板的样子渲染（与设计稿差别不小）
.build/release/MacTR --gif x.gif --frames 60 --fps 12 --scale 2   # 生成演示 GIF（60 帧正好是一次呼吸）
.build/release/MacTR --benchmark 120 # 测量 LCD 可达帧率
.build/release/MacTR --benchmark 480 --fps 24 --pipeline   # 按 App 的方式发送，统计每帧停留的刷新次数
.build/release/MacTR --smc-test      # 诊断内置风扇读取
```

同一时刻只能有一个进程占用 USB 设备 —— 用 `--demo` / `--benchmark` 前先停掉正在运行的实例。

## Agent 数据怎么读取

除了下面单独说明的 Claude 额度查询外,MacTR 不访问网络,只读取这些 CLI 本来就写到
本地磁盘的会话记录:

| Agent | 来源 | 解析内容 |
|---|---|---|
| Claude Code | `~/.claude/projects/*/*.jsonl` | 助手消息、`usage` token、`TodoWrite` |
| Codex | `~/.codex/sessions/YYYY/MM/DD/*.jsonl` | agent 消息、`token_count`、`rate_limits`、`update_plan` |

Token 总量按本地自然日统计;某个 agent 今天还没跑过时,面板会优雅地显示它上一次会话的上下文。

### 缓存 Token 算不算?

长会话里绝大部分输入都是**命中提示词缓存被重复读取的上下文** —— 实测中它能占到输入侧
九成以上,所以把它算进去的总量,通常会比 Claude Code / Codex 自己显示的数字大一个量级。
两种口径都是对的,只是回答的问题不同,所以做成了设置项:**设置 → 显示 → Agent Token 用量
→「计入缓存读取的 Token」**(默认开启,保持旧版行为)。

| | 开启(默认) | 关闭 |
|---|---|---|
| 回答的问题 | 今天一共往模型里送了多少 token | 今天真正新产生了多少内容 |
| Claude | `input_tokens + cache_creation + cache_read` | `input_tokens + cache_creation` |
| Codex | `input_tokens + cache_write` | `input_tokens - cached_input + cache_write` |

缓存**写入**两种口径下都计入 —— 它是第一次发送的新内容,只是顺带被存了下来。
切换开关立即生效,不需要重新扫描日志。

关闭后,屏幕上的「今日 Token」标签会变成 **「今日（不含缓存）」**(英文界面为 `Today, no cache`)。
默认口径不加任何标记 —— 写着「今日 Token」的卡片,含义和这个设置出现之前完全一样。

### Claude 剩余额度:唯一的一次联网

Codex 把 `rate_limits.primary`/`secondary`(已用百分比 + 重置时间,通常分别对应
5 小时和 7 天窗口,哪个键对应哪个时长会随账号当前生效的额度类型变化)写进
**每一条** rollout 日志,所以 MacTR 顺手就能读到。但这也意味着 Codex 的额度是"被动"读到的 ——
只有实际运行 Codex 才会更新,不像 Claude 那样主动轮询。如果最后一条读数的重置时间已经过去
(比如 Codex 空闲超过了一个 5 小时窗口),MacTR 会按已知的窗口时长顺推到当前仍然有效的那个
周期、并把已用百分比归零显示,而不是让额度条直接消失 —— 等 Codex 下次运行、拿到新读数后,
这个乐观估算会立刻被真实数字替换。

读数的挑选有两条规则。第一,`rate_limits` 带有 `limit_id`,只采信账户池(`limit_id` 为
`codex`,老版本没有这个字段的也算);guardian 子代理走的是模型专用的旁路池(`codex_bengalfox`,
"GPT-5.3-Codex-Spark"),自带 5 小时 + 7 天两个窗口且永远 0% 已用,如果按"谁最新用谁"它会把
真实账户池顶掉,让卡片长期停在 100% 剩余。第二,`plan_type` 为 `pro` / `prolite` 的账户没有
5 小时限制,即便读数里带了短窗口也只显示 7 天;`plus` 两个窗口都显示;没有写明计划类型的读数
按原样显示。此外 rollout 文件按会话**开始**日期归档,而一个会话可以连续跑上一周,所以扫描
按文件修改时间取最近三天内有变动的文件,而不只看最近几天的目录。Claude Code 不把限额信息写到磁盘任何地方 ——
`~/.claude/projects`、`stats-cache.json`、`sessions/` 里都没有。唯一的来源就是
带 OAuth token 请求 `https://api.anthropic.com/api/oauth/usage`。

MacTR 因此会做**这一个**网络请求,并排显示 5 小时与 7 天两个窗口。具体行为:

- token 从 Keychain 里 Claude Code 自己那一项(`Claude Code-credentials`)读取,
  走 `/usr/bin/security`。首次会弹出钥匙串授权,点“始终允许”即可。
- **绝不刷新 token。** 那一项里的 refresh token 是和 Claude Code 共用的,轮换它
  会把 Claude Code 登出。access token 过期时额度条直接消失,等你下次正常使用
  Claude Code 时它自己会续期。
- 最快 5 分钟请求一次;失败后退避到 15 分钟。请求在后台线程,不阻塞指标采集。
- 上一次的结果和“下次最早什么时候再问”会存到
  `~/Library/Caches/com.beret21.MacTR/claude-usage.json`(只有百分比、重置时间和当前登录账号的一个
  不可逆摘要,没有 token,也没有账号 ID 本身)。
  重启 App 后先显示这份结果,没到时间不会重新请求 —— 以前每次启动都要问一次,短时间
  重启几次就会被限流(HTTP 429),随后 15 分钟没有额度条。超过 6 小时没有更新的结果不再显示。
- 这份结果只属于取到它的那个账号。在 Claude Code 里换了账号或退出登录后,上一个账号的读数
  和它的等待时间一起作废:重启时立刻发现并重新请求,运行中最多 5 分钟内发现。登录的是谁
  从 Claude Code 自己的 `~/.claude.json`(`oauthAccount` 里的账号和组织)读取,不联网。
- 请求只发出 token,不携带任何会话内容、项目名或本机信息。

不想要这个请求的话,把钥匙串授权拒绝掉即可 —— 额度条不显示,其余功能不受影响。

## 隐私

指标与 Agent 会话读取全部在本地、只读。无遥测,不上传任何使用数据。

唯一的出站请求是上面说明的 Claude 额度查询:只发送你本机 Claude Code 已有的
OAuth token,用于换取你自己的用量百分比。“查看最新版本”则只会按你的操作在默认
浏览器中打开本仓库 Releases 页面。

## 致谢

- [beret21/MacTR](https://github.com/beret21/MacTR) —— 本项目所基于的原版 macOS 驱动
- [thermalright-trcc-linux](https://github.com/Lexonight1/thermalright-trcc-linux) —— LY Bulk 协议逆向
- [fermion-star/apple_sensors](https://github.com/fermion-star/apple_sensors) —— IOHIDEventSystemClient 温度读取

> 1.4.7 及更早的版本里有 Bongo Cat([kuroni/bongocat-osu](https://github.com/kuroni/bongocat-osu))和
> 皮卡丘([PokeAPI/sprites](https://github.com/PokeAPI/sprites),宝可梦版权归 © 任天堂 / Creatures / GAME FREAK 所有)
> 两个装饰性桌宠,1.5.0 起已移除。

## 许可证

MacTR 使用 [MIT License](LICENSE)。本地打包产物动态链接 libusb 1.0.30
（LGPL-2.1-or-later），完整许可和来源信息已包含在 App 内。


---

用 Swift + libusb 构建。与 [Claude Code](https://claude.com/claude-code) 协作开发。
