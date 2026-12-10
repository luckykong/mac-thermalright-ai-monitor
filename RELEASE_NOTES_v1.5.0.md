# MacTR v1.5.0

**中文说明在本页后半部分，“中文说明”一节。**

> **Source-only distribution notice:** Prebuilt DMG, ZIP, and checksum attachments are
> not provided. This release offers GitHub-generated source archives only; build
> locally by following the README. The two mascots, whose third-party artwork was the
> reason given in earlier notices, are removed in this version: the source and an app
> built from it contain no third-party artwork. Builds of 1.4.7 and earlier still do
> and should not be redistributed.

The dashboard is redrawn to be read at a glance, it says what Claude and Codex are
actually doing, and it animates at 2, 12 or 24 frames a second for about a quarter of
what a frame used to cost. The two mascots are gone.

![The dashboard while an agent works](https://raw.githubusercontent.com/luckykong/mac-thermalright-ai-monitor/v1.5.0/img/dashboard.png)

![The clock layout, when nobody is working](https://raw.githubusercontent.com/luckykong/mac-thermalright-ai-monitor/v1.5.0/img/dashboard-clock.png)

## Why

Three things were wrong with 1.4.7, none of them a bug in the usual sense.

- **It could not be read from where it sits.** The panel is 9.16 inches at 216 PPI, so
  a pixel is 0.118 mm, and most of the text was 11–17 px: 1.3–2 mm tall. Every card had
  an accent colour of its own and the warning colours started at half load, so nine
  saturated hues were always on screen and none of them said anything.
- **The agent cards said the wrong thing.** A card went back to "idle" 90 seconds
  after the transcript last changed, and a transcript says nothing while a build or a
  test run is going. With two sessions open the card flipped between them, and one that
  had finished and wanted an answer hid behind one still writing. "Waiting for you" was
  a ten-second flash.
- **Every frame was drawn from scratch**, 12.8 ms of host time each, and the fastest
  mode ran at 10 fps against a panel that refreshes at 48 Hz and takes a new frame on
  every other refresh — a rate that does not divide it.

## Highlights

### Read at a glance

- Nothing is smaller than 16 px: messages are 20 px, readings 28–40 px, the clock
  82 px. The left side is an even 3 × 2 grid; CPU, GPU and memory share one arrangement
  — a ring with its percentage inside it, the second reading in large figures beside
  it, one strip of detail beneath.
- **Colour means state.** Data is drawn in one blue, with a deeper blue for a second
  series. Amber and red appear only when something wants attention: load from 80% and
  95%, temperature above 90 °C and 100 °C, memory pressure, a quota with a quarter or
  a tenth left.
- **A red edge** marks a card whose reading is critical and can be acted on: macOS
  reporting thermal pressure, memory pressure at critical, a disk or an agent quota
  with a tenth or less left. Degrees alone do not do it — an M4 Pro with every core
  busy reads 100–105 °C for as long as the job runs, and macOS calls that nominal.
- The network chart has a fixed logarithmic scale, so thirty seconds of idle chatter
  no longer fills it exactly as a download does. The memory legend is whole words and
  shows swap; the GPU card names the chip.
- **Brightness is a tone curve**, not a multiplier that clipped: the background stays
  dark and two greys near the top stay two greys.

### Agents

- Each agent has a card of its own, and what the agent is doing is the first thing on
  it: a word at the top right, the card's edge and a faint wash — green for working,
  amber for waiting. Waiting stays on the card, as an amber "YOUR TURN" plate and a
  steady amber edge, for up to fifteen minutes.
- **A long-running command no longer reads as "idle".** A session whose last entry is a
  tool call with no result yet stays "working" for up to 30 minutes, and after 90
  seconds of silence says for how long ("WORKING · 3 MIN").
- **Several sessions of one agent.** Every session written in the last half hour is
  read (four at most); the card shows one waiting for you before one working before
  the most recent, and counts the rest beside the agent's name ("+2 working",
  "+1 waiting").
- The opening sentence of a message is set as a headline. Today's tokens and the quota
  bars are a footer of fixed height, so the message above no longer moves when the
  quota arrives.
- Claude's quota is kept on disk between launches, with the earliest time the endpoint
  may be asked again: every launch used to ask, and a few in quick succession drew an
  HTTP 429 and fifteen minutes with no quota bar. A reading belongs to the account it
  was fetched for, and is dropped once Claude Code is signed in to another.

### When nobody is working

- **A clock layout.** Once Claude and Codex have both been idle for half an hour, the
  clock (168 px) and the custom card move onto the two large cards on the right, and
  the agents fold into two small cards that keep when each last ran, on what, its last
  words, today's tokens and its quota. It switches back as soon as either agent is
  working or waiting. On by default; Settings → Display → Dashboard turns it off.
- The clock card carries **disk space** — what is free, as Finder counts it, over a
  bar of what is used — and **the busiest process**: its name, its share of one core
  as Activity Monitor counts it, and the CPU power the kernel puts down to it
  ("swift-frontend (386%) 14 W").
- Uptime is the CPU card's caption. Seconds on the clock and the process count are
  settings, both off by default.

### Frame rate and cost

- **Eco 2 fps, Balanced 12 fps, Smooth 24 fps** — Balanced and Smooth were 4 and 10.
  24 fps is the panel's ceiling, and every rate divides its 48 Hz, so every frame is
  held for the same number of refreshes. A fresh install starts in Eco; a saved choice
  is left alone.
- **A frame costs about a quarter of what it did.** The background and card plates are
  cached for the life of the process, text and charts until the minute turns or new
  data arrives, and only the rectangles that move are repainted in between. Host-side
  time per frame on an M4 Pro: 12.8 ms → under 3 ms.
- At 24 fps frames are sent from a thread of their own, so the next is drawn and
  encoded while the last is on the wire: 241 of 241 frames in each ten seconds are held
  for two refreshes. Sending each frame after drawing it, 11–96% of them arrived late
  and were held for three.

Steady state on an M4 Pro driving the panel while an agent worked:

| Version / mode | Animation | Power | CPU (of one core) |
|---|---:|---:|---:|
| 1.4.7 Eco | 2 fps | 0.06–0.07 W | about 9% |
| 1.5.0 Eco | 2 fps | 0.017–0.023 W | about 5% |
| 1.5.0 Balanced | 12 fps | 0.04–0.08 W | about 18% |
| 1.5.0 Smooth | 24 fps | 0.13–0.18 W | 27–39% |

## Removed

- **The two mascots**, Bongo Cat and Pikachu, with their artwork. Nothing on the panel
  reacts to CPU load any more, so a busy CPU no longer holds the panel at its animation
  frame rate: only a working agent, or one that has just finished, does.

## Fixed

- A panel left holding an acknowledgement nobody read — its previous owner having
  crashed, been killed, or quit between sending a frame and reading the reply — refused
  the next handshake, and every one after it, until the cable was replugged. The
  handshake now reads whatever is waiting first. Quitting, pausing and the daily
  schedule wait for the frame on the wire, and `SIGTERM` quits the app the way the
  Quit menu item does.
- Everything the first scan of the day's transcripts read at launch stayed allocated
  until the app quit: on a day with 100 MB of transcripts, 100 MB of a 200 MB
  footprint. Physical memory is now around 45 MB.
- The Claude card was empty, and said "idle", for a session hard at work whenever the
  last 256 KB of its transcript held nothing Claude had said — in a long run of tool
  calls, or after one tool result with an image in it.
- A turn stopped with Esc read as "working" for the next minute and a half.
- A subagent Codex starts for itself, the "guardian", took the Codex card over each
  time it ran.
- The GPU card read "GPU GPU" on chips whose registry entry no longer carries the
  generation and core count (M4 Pro, among others). It now shows the chip's name.
- The end of each live transcript was parsed again on every collection, every 2 to 8
  seconds. A reading is now kept until the file changes.

`CHANGELOG.md` has the whole list.

## Upgrading from 1.4.7

- A saved Balanced or Smooth now animates at 12 or 24 fps where it ran at 4 or 10.
  Eco is the mode with the lowest draw.
- The same brightness level is darker in the backgrounds than it was.
- The busiest process is chosen among your own account's processes. `WindowServer`,
  `kernel_task` and the system's daemons cannot be read without root and are not
  counted; on Intel the row shows no power.

## Build locally / 本地构建

No executable attachment is available from this Release. Clone the repository and run:

```bash
brew install pkg-config
./packaging/build-release.sh
```

See `README.md` or `README.en.md` for prerequisites, output paths, signature and
dependency checks, and first-launch instructions.

本 Release 不提供可执行附件。请克隆仓库后按中英文 README 的「从源码打包
独立 App」章节在本机生成安装包。

## Notes

- Tests run with `./scripts/test.sh` (174 tests in 22 suites).
- The power and CPU figures are 45 seconds starting 8 seconds after launch, each mode
  measured two to four times; the ranges are those runs. What the same work costs
  depends on the clock speed the rest of the machine's load has the cores at — one
  build read 0.013 W on a quiet afternoon and 0.026–0.029 W that evening — so two
  versions have to be compared by alternating them at the same moment.
- Everything here was measured and checked on one machine and one panel: an M4 Pro
  and a Trofeo Vision 9.16" at 1920×480.

## 中文说明

> **仅提供源码：** 本 Release 不提供预编译的 DMG、ZIP 或校验和附件，只有 GitHub 自动生成的源码压缩包；请按 README 在本机构建。此前给出的理由是界面里两个桌宠的第三方美术素材，这一版已经把它们移除：源码和由它构建出的 App 里不再有第三方美术素材。1.4.7 及更早版本的构建产物仍然包含这些素材，请不要重新分发。

仪表盘重新绘制成瞥一眼就能读的样子，能如实告诉你 Claude 和 Codex 正在做什么，动画以每秒 2、12 或 24 帧播放，而每一帧的开销约为原来的四分之一。两个桌宠移除了。

### 为什么

1.4.7 有三个问题，都不算通常意义上的 bug。

- **放在它该放的地方时读不清。** 面板是 9.16 英寸、216 PPI，一个像素 0.118 mm，而大部分文字是 11–17 px，也就是 1.3–2 mm 高。每张卡片有自己的强调色，警示色从一半负载就开始出现，于是屏幕上始终有九种高饱和色，却没有一种在传达信息。
- **Agent 卡片说的不对。** 会话日志停止变化 90 秒后卡片就回到“空闲”，而构建或测试运行期间会话日志是不出声的。开着两个会话时卡片在两者之间来回跳，已经结束、等你回复的会话还会被仍在输出的那个挡住。“等你回复”只是十秒钟的闪烁。
- **每一帧都从头画起**，每帧占用主机 12.8 ms；最快的模式是 10 fps，而面板以 48 Hz 刷新、每两次刷新接收一帧新画面——10 除不尽它。

### 主要变化

#### 一眼读懂

- 没有小于 16 px 的字：消息 20 px，读数 28–40 px，时钟 82 px。左侧是整齐的 3 × 2 网格；CPU、GPU 和内存用同一种排布——一个环形，百分比写在环内，第二项读数以大字排在旁边，下面一条细节。
- **颜色表示状态。** 数据统一用一种蓝色，第二组数据用更深的蓝。琥珀色和红色只在需要注意时出现：负载达到 80% 和 95%，温度超过 90 °C 和 100 °C，内存压力，额度只剩四分之一或十分之一。
- **红色边框**标出读数到了临界值、而且你能为此做点什么的卡片：macOS 报告散热吃紧、内存压力达到 critical、磁盘或 Agent 额度只剩十分之一或更少。只看温度不会触发——M4 Pro 所有核心满载时，任务跑多久就有多久是 100–105 °C，而 macOS 认为这属于正常。
- 网络图表用固定的对数刻度，三十秒的空闲杂讯不再和一次下载把图表填得一样满。内存图例是完整的词，并显示交换空间；GPU 卡片写出芯片名称。
- **亮度是一条色调曲线**，不再是乘以系数再截断：背景保持深色，接近顶端的两级灰仍然是两级灰。

#### Agent

- 每个 Agent 有自己的一张卡片，它在做什么是卡片上最先看到的东西：右上角一个词、卡片的边框和一层淡淡的底色——工作中是绿色，等你回复是琥珀色。“等你回复”会以琥珀色标牌和常亮的琥珀色边框留在卡片上，最长十五分钟。
- **长时间运行的命令不再显示成“空闲”。** 最后一条记录是尚未返回结果的工具调用的会话，最长 30 分钟内保持“工作中”，静默满 90 秒后还会写出已经持续多久（“工作中· 已 3 分钟”）。
- **同一个 Agent 的多个会话。** 读取最近半小时内写入过的所有会话（最多四个）；卡片优先显示等你回复的，其次是工作中的，再次是最近的，其余的在 Agent 名字旁边计数（“另有 2 个在工作”“另有 1 个在等你”）。
- 消息的第一句排成标题。今日 token 和额度条是高度固定的页脚，额度到达时上面的消息不再移动。
- Claude 的额度在两次启动之间保存在磁盘上，一起保存的还有下次最早可以请求接口的时间：原来每次启动都要请求，短时间内启动几次就会收到 HTTP 429，随后十五分钟没有额度条。读数只属于取到它的那个账号，Claude Code 换了账号后即作废。

#### 没人干活的时候

- **时钟布局。** Claude 和 Codex 都空闲满半小时后，时钟（168 px）和自定义卡片换到右侧两张大卡片，两个 Agent 收成两张小卡片，保留各自上次运行的时间、项目、最后说的话、今日 token 和额度。任何一个开始工作或等你回复，立即换回。默认开启，可在“设置 → 显示 → 面板内容”里关闭。
- 时钟卡片上还有**磁盘空间**——剩余空间（和访达的口径一致），下面是已用空间的进度条——以及**最忙的进程**：进程名、它占单个核心的百分比（和活动监视器的口径一致），以及内核记在它名下的 CPU 功率（“swift-frontend (386%) 14 W”）。
- 开机时长成了 CPU 卡片的副标题。时钟显示秒和进程数是设置项，默认都关闭。

#### 帧率与开销

- **节能 2 fps、均衡 12 fps、流畅 24 fps**——均衡和流畅原来是 4 和 10。24 fps 是面板的上限，每种帧率都能整除它的 48 Hz，所以每一帧停留的刷新次数相同。全新安装默认使用节能模式；已保存的选择不受影响。
- **一帧的开销约为原来的四分之一。** 背景和卡片底板在进程存活期间一直缓存，文字和图表缓存到分钟变化或新数据到达为止，期间只重画会动的矩形。M4 Pro 上主机侧每帧耗时：12.8 ms → 不到 3 ms。
- 24 fps 时帧由一个独立的线程发送，上一帧还在线路上时下一帧已经在绘制和编码：每十秒 241 帧中的 241 帧都停留两次刷新。原来每帧画完再发送，有 11–96% 的帧到得太晚，停留了三次。

Agent 工作时、在 M4 Pro 上稳定驱动面板的数据：

| 版本 / 模式 | 动画 | 功耗 | CPU（占单个核心） |
|---|---:|---:|---:|
| 1.4.7 节能 | 2 fps | 0.06–0.07 W | 约 9% |
| 1.5.0 节能 | 2 fps | 0.017–0.023 W | 约 5% |
| 1.5.0 均衡 | 12 fps | 0.04–0.08 W | 约 18% |
| 1.5.0 流畅 | 24 fps | 0.13–0.18 W | 27–39% |

### 移除

- **两个桌宠** Bongo Cat 和皮卡丘，连同它们的美术素材。面板上不再有任何东西随 CPU 负载而动，所以 CPU 繁忙不再让面板维持动画帧率：只有工作中或刚结束的 Agent 才会。

### 修复

- 面板里留着一个没人读取的应答——前一个占用它的进程崩溃、被杀，或者在发出一帧之后、读取回复之前退出——之后它会拒绝下一次握手以及此后的每一次，直到重新插拔数据线。现在握手前会先把等着的数据读掉。退出、暂停和每日定时都会等线路上的那一帧，`SIGTERM` 以和“退出”菜单项相同的方式退出 App。
- 启动时第一次扫描当天会话日志所读取的全部内容，会一直占着内存直到 App 退出：在有 100 MB 会话日志的日子里，200 MB 的内存占用中有 100 MB 来自这里。现在物理内存约为 45 MB。
- 只要会话日志的最后 256 KB 里没有 Claude 说过的话，正在全力工作的会话的 Claude 卡片就是空的，还显示“空闲”——一长串工具调用期间，或者一次带图片的工具结果之后。
- 用 Esc 中断的回合，在接下来的一分半钟里显示为“工作中”。
- Codex 为自己启动的子代理“guardian”每次运行都会接管 Codex 卡片。
- 在注册表条目不再带有代数和核心数的芯片上（M4 Pro 等），GPU 卡片显示成“GPU GPU”。现在显示芯片名称。
- 每次采集（每 2 到 8 秒）都会把每份活动会话日志的末尾重新解析一遍。现在读数一直保留到文件发生变化。

完整列表见 `CHANGELOG.md`（1.5.0 一节的后半部分是中文）。

### 从 1.4.7 升级

- 已保存的均衡或流畅模式，现在以 12 或 24 fps 播放动画，原来是 4 或 10。节能模式的功耗最低。
- 同一亮度档位下，背景比原来更暗。
- 最忙的进程只在你自己账户的进程里选。`WindowServer`、`kernel_task` 和系统守护进程没有 root 权限读不到，不在统计之内；Intel 机型这一行不显示功率。

### 本地构建

见上文“Build locally / 本地构建”一节。

### 说明

- 测试用 `./scripts/test.sh` 运行（22 个测试套件共 174 个测试）。
- 功耗和 CPU 数据取启动 8 秒之后的 45 秒，每种模式测两到四次，范围就是这几次的结果。同样的工作耗多少电，取决于机器上其他负载把核心维持在什么频率——同一个构建在安静的下午测得 0.013 W，当晚测得 0.026–0.029 W——所以比较两个版本要在同一时刻交替运行它们。
- 以上所有数据和检查都来自同一台机器和同一块面板：M4 Pro 和 1920×480 的 Trofeo Vision 9.16"。
