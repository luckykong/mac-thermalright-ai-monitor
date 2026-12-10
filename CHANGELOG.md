# Changelog

All notable changes to MacTR are documented here. From 1.5.0 on, each version's
list is followed by the same list in Chinese.

从 1.5.0 起，每个版本的英文列表之后附有同样内容的中文列表（“新增 / 移除 / 变更 / 修复”）。

## [1.5.0] - 2026-12-11

中文见本节后半部分，从“[新增](#新增)”开始。

### Added

- A clock layout for when nobody is working. Once Claude and Codex have both
  been idle for half an hour, the clock and the custom card move onto the two
  large cards on the right — a 168 px clock, the custom card's type scaled by
  1.6 — and the agents fold into two small cards in the grid that keep when
  each last ran, on what, its last words, today's tokens and its quota. It
  switches back as soon as either agent is working or waiting. The eight card
  outlines are the same in both layouts. On by default; Settings → Display →
  Dashboard turns it off.
- Disk space on the clock card: what is free on the volume the home folder is
  on, as Finder counts it, over a bar of what is used, read once a minute.
  Blue until it is running out — amber with a quarter left, red with a tenth.
- The busiest process, on the clock card's last row: its name, in brackets
  its share of one core as Activity Monitor counts it, and the CPU power the
  kernel puts down to it ("swift-frontend (386%) 14 W"). Below a fifth of a
  core the name is grey. Read with one `proc_pid_rusage` call a process,
  about 2 ms for a thousand of them, each time the slow readings are taken.
  That call is refused for other accounts' processes, so `WindowServer`,
  `kernel_task` and the system's daemons are not counted; `ps` sees them by
  being setuid root, at about ten times the cost a look. No power on Intel,
  whose kernel keeps no such count.
- A long-running command no longer reads as "idle". The card went back to
  idle 90 seconds after the transcript last changed, and a transcript says
  nothing while a build or a test run is going. A session whose last entry is
  a tool call with no result yet now stays "working" for up to 30 minutes,
  and after 90 seconds of silence says for how long ("WORKING · 3 MIN");
  between steps, with only the model to wait for, it holds for five minutes.
  A tool waiting for a permission to be approved looks the same in the
  transcript and reads the same way.
- Several sessions of one agent. The card showed whichever transcript was
  written last, so with two sessions open it flipped between them, and one
  that had finished and wanted an answer hid behind one still writing. Every
  session written in the last half hour is now read (four at most), the card
  shows one waiting for you before one working before the most recent, and
  the rest are counted beside the agent's name ("+2 working", "+1 waiting").
- The opening sentence of an agent's message is set as a headline — 24 px
  semibold, two lines at most — above the rest of it. The project name steps
  back to the grey of the other cards' titles.
- A red edge on a card whose reading is critical and can be acted on: macOS
  reporting thermal pressure (thermal state serious or critical), memory
  pressure at critical, a disk or an agent quota with a tenth or less left.
  Degrees alone do not do it: an M4 Pro with every core busy reads 100–105 °C
  for as long as the job runs, and macOS calls that nominal. The figure is
  red there; the edge is not. A quota that low is also set white on a red
  plate, whatever the card's edge is doing; the edge itself stays green or
  amber while the agent is working or waiting.
- Settings → Display → Dashboard: seconds on the clock (smaller, after the
  minutes; only their rectangle is repainted, and the panel is sent a frame
  at least once a second while they are on), the process count at the right
  of the fan's row, and the clock layout. The first two are off by default.
- Claude's quota is kept on disk between launches, with the time the
  endpoint may next be asked (`~/Library/Caches/com.beret21.MacTR/
  claude-usage.json`; percentages, reset times and a digest of the signed-in
  account, no token). Every launch used to ask again, and a few in quick
  succession drew an HTTP 429 and a quarter of an hour with no quota on the
  card. A reading more than six hours old is not shown. A reading belongs to
  the account it was fetched for: once Claude Code is signed in to another
  account, or to none, the reading and the wait that went with it are
  dropped — at launch, or within five minutes while running. The account is
  read from `oauthAccount` in `~/.claude.json`.
- `--snapshot --cores N` takes `--scene busy|idle|alarm`, `--seconds`,
  `--processes` and `--no-ambient`.

### Removed

- The two mascots, Bongo Cat and Pikachu, with their artwork. The source and
  an app built from it no longer contain third-party artwork. The part of the
  clock card they stood on now holds the disk and the busiest process.
  Nothing on the panel reacts to
  CPU load any more, so a busy CPU no longer holds the panel at its animation
  frame rate: only a working agent, or one that has just finished, does.

### Changed

- The dashboard is redrawn to be read at a glance from across a desk. The
  panel is 9.16 inches at 216 PPI, so a pixel is 0.118 mm, and most of its
  text was 11–17 px: 1.3–2 mm tall. Nothing is smaller than 16 px now;
  messages are 20 px, readings 28–40 px and the clock 82 px. The left side is
  an even 3 × 2 grid (the two rows used to have different column edges). CPU,
  GPU and memory share one arrangement — a ring with its percentage inside
  it, the card's second reading in large figures beside it, one strip of
  detail beneath. The clock shows hours and minutes across the width of its
  card and, unless asked for, no seconds. The uptime is the CPU card's
  caption — beside the fan's reading it had no room once the fan passed
  999 RPM — and the process count is now a setting.
- Colour means state. Data is drawn in one blue, with a deeper blue for a
  second series (upload, efficiency cores). Amber and red appear only when
  something wants attention: load from 80% and 95%, temperature above 90 °C
  and 100 °C, memory pressure, a quota with a quarter or a tenth left. The
  thresholds used to start at half load, every card had an accent colour of
  its own and the network card turned amber above 5 MB/s, so nine saturated
  hues were always on screen and none of them said anything.
- Each agent has a card of its own, and what the agent is doing is the first
  thing on it: a word at the top right, the card's edge and a faint wash, in
  green for working and amber for waiting. A card whose agent is doing
  neither is plain, with its text one grey dimmer. Waiting stays on the card
  — an amber "YOUR TURN" plate and a steady amber edge, for up to fifteen
  minutes — after the ten-second flash that used to be all there was. The
  cards were tinted in their agent's brand colour whatever they were doing,
  inside an outer card whose title row took 40 px of their height.
- Agent cards: today's tokens and the quota bars are a footer of fixed
  height, so the message above no longer moves 46 px when the quota arrives.
  The token total is a line of that footer, not the card's largest number.
  Token counts are written in three figures ("57.3万", "174万", "48.3M").
  With cache reads left out the label reads "今日（不含缓存）" / "Today, no
  cache"; the badge is gone. A quota is drawn in the data colour until a
  quarter of it is left — it was amber from half.
- Network card: the live rates are a line of large figures each, the
  window's peak is in the title row, and the chart has a fixed logarithmic
  scale (10 KB/s a fifth of the height, 1 MB/s three fifths, 100 MB/s all of
  it). It was scaled to its own tallest bar, so thirty seconds of idle
  chatter filled it exactly as a download did.
- Memory card: the legend is a swatch and the whole word ("活跃 常驻 压缩"),
  not a character and a number per segment, and swap is shown. GPU card: the
  chip's name is in the title row. Custom card: how long ago the script last
  succeeded is a caption beside the title, and the automatic size steps down
  one or two sizes when that keeps every line whole instead of breaking one
  mid-word.
- Brightness is a tone curve. Levels above 1 multiplied every pixel and
  clipped, which on light text over dark cards brightens the wrong half: at
  level 6 the cards were lifted 2.5× while white text stayed where it was,
  taking body text from 5.2:1 against its card to 3.4:1 and leaving primary
  and secondary text 1.14:1 apart. Shadows now get a third of the lift and
  the rest follows a gamma curve, so the background stays dark and two greys
  near the top stay two greys. The same level is darker in the backgrounds
  than it was.
- Smooth animates at a film cadence. The panel refreshes at 48 Hz and takes a
  new frame only on every other refresh, so 24 fps is its ceiling; Smooth now
  runs at it and Balanced at 12 fps (they were 10 and 4), and Eco stays at
  2 fps. While only the fan rotor is moving Eco and Balanced run at half their
  rate, Smooth at all of it. Every rate divides 48, so every frame is held for
  the same number of refreshes. When nothing is moving the loop still follows
  the clock: a frame every 2 s, 1 s or 0.5 s, aligned to the second.
- Eco is the mode a fresh install starts in; it was Balanced. A saved choice is
  left alone.
- At 24 fps the panel is the clock. A frame takes 25–30 ms to transfer, most of
  the 41.7 ms between two acknowledgements, so frames are sent from a thread of
  their own: the next one is drawn and encoded while the last is on the wire,
  and leaves the moment the panel acknowledges it. Frames sent at that cadence
  are encoded at JPEG quality 0.8 instead of 0.9, which shortens the transfer
  by 4 ms. Sending each frame after drawing it, 11–96% of frames reached the
  panel too late and were held for three refreshes instead of two; now every
  frame is held for two (241 of 241 in each ten seconds, on an M4 Pro with a
  1920×480 panel).
- The slower animation cadences leave on a strict timer, a fixed interval after
  each frame is started. `Thread.sleep` wakes up to 10 ms late on current
  macOS, half a panel refresh; at 12 fps a quarter of frames arrived a refresh
  early or late. Frames now leave 83.3 ± 0.1 ms apart.
- A frame costs about a quarter of what it did. The background and card plates
  are cached for the life of the process, text and charts until the minute
  turns or new data arrives, and only the rectangle under the fan rotor and
  the four edges of a working agent's card are repainted in between. A frame
  in which nothing moved repaints nothing.
  Brightness and rotation are applied to those rectangles alone, into a raster
  the encoder keeps, and the JPEG is encoded from it without another copy.
  Host-side time per frame on an M4 Pro: 12.8 ms → under 3 ms. Driving the
  panel in steady state while an agent works, Eco's 2 fps takes about 5% of
  one core and 0.017–0.023 W where 1.4.7's took about 9% and 0.06–0.07 W;
  Balanced at 12 fps takes about 18% and 0.04–0.08 W, Smooth at 24 fps 27–39%
  and 0.13–0.18 W. The ranges are separate runs of one build: what the same
  work costs depends on the clock speed the rest of the machine's load has
  the cores at, and a build that drew 0.013 W on a quiet afternoon drew
  0.026–0.029 W that evening for the same number of instructions.
- Frames are paced from a monotonic clock, each due a fixed interval after the
  last was due rather than after it finished, so encode and USB time no longer
  stretch the cadence. A stopped fan is drawn stopped and no longer keeps the
  loop animating; the rotor's step per frame is capped so it cannot appear to
  spin backwards at any rate.
- `--benchmark` reports the transfer and the wait for the panel's reply
  separately, and how many refreshes each frame was held for. `--pipeline`
  sends the way the app does; `--repeat-frame` and `--gap-us` probe the
  panel's own timing. Setting `MACTR_CADENCE_LOG` makes the app log the same
  count every ten seconds.
- Agent messages: a message's paragraphs share the height available instead
  of being cut to two lines each above an empty column; Latin words,
  timestamps and identifiers are no longer split across lines; a closing
  punctuation mark hangs at the line end instead of opening the next;
  `[label](target)` shows only its label; list items get a bullet and
  paragraphs a gap.
- `--snapshot --cores N` draws its made-up data without starting any
  collection; it used to ask Anthropic for the account's quota on every
  documentation render. `--snapshot` also takes `--use-preferences` (the
  installed app's settings), `--warmup SECONDS` and `--brightness LEVEL` (the
  picture as it is sent to the panel at that level).
- The on-Mac preview is only handed frames it has not shown yet.

### Fixed

- A panel left holding an acknowledgement nobody read — its previous owner
  having crashed, been killed, or quit between sending a frame and reading the
  reply — refused the next handshake, and every one after it, until the cable
  was replugged. The handshake now reads whatever is waiting first.
- Quitting, pausing and the daily schedule wait for the frame on the wire to be
  acknowledged before letting go of the panel, and `SIGTERM` quits the app the
  way the Quit menu item does.
- The GPU card read "GPU GPU" on chips whose registry entry no longer carries
  `gpu_gen` / `gpu-core-count` (M4 Pro, among others). It now shows the chip's
  name.
- Countdowns in the cached text layer are computed from the start of the
  minute, so "resets in 2 h" cannot depend on which frame happened to draw it.
- A turn stopped with Esc read as "working" for the next minute and a half:
  Claude Code's "[Request interrupted by user]" line was taken for a prompt,
  and Codex's `turn_aborted` was skipped over to the call it had cut off.
  Both are idle now.
- A subagent Codex starts for itself — the "guardian" — writes a rollout of
  its own, newer than its parent's, which took the Codex card over each time.
  Rollouts whose first line names a subagent as their source are counted for
  tokens and otherwise left out.
- The end of each live transcript was parsed again on every collection —
  the last 256 KB of it, every 2 to 8 seconds — to learn what it had learned
  the time before. A reading is now kept until the file changes.
- A Codex rollout whose first 16 KB ended inside a multi-byte character lost
  its project name.
- Everything the first scan of the day's transcripts read at launch stayed
  allocated until the app quit. That scan runs in the work item that goes on
  to drive the panel, and a work item's autorelease pool is not drained while
  it lives; on a day with 100 MB of transcripts that was 100 MB of a 200 MB
  footprint. The scan has a pool of its own now, and the reader one per
  half-megabyte block.
- The Claude card was empty, and said "idle", for a session hard at work
  whenever the last 256 KB of its transcript held nothing Claude had said: in
  a long run of tool calls, or after one tool result with an image in it,
  which is a single line of a megabyte or more. The last message is now
  looked for further back — once, and from then on only in what has been
  written since.

### 新增

- 时钟布局，没人干活的时候用。Claude 和 Codex 都空闲满半小时后，时钟和自定义卡片换到右侧两张大卡片——时钟 168 px，自定义卡片的字号放大到 1.6 倍——两个 Agent 收成网格里的两张小卡片，保留各自上次运行的时间、项目、最后说的话、今日 token 和额度。任何一个开始工作或等你回复，立即换回。两种布局里八张卡片的轮廓完全相同。默认开启，可在“设置 → 显示 → 面板内容”里关闭。
- 时钟卡片上的磁盘空间：用户目录所在卷的剩余空间（和访达的口径一致），下面是已用空间的进度条，每分钟读一次。平时是蓝色；只剩四分之一时变琥珀色，只剩十分之一时变红。
- 最忙的进程，在时钟卡片最后一行：进程名，括号里是它占单个核心的百分比（和活动监视器的口径一致），后面是内核记在它名下的 CPU 功率（“swift-frontend (386%) 14 W”）。不到五分之一个核心时名字用灰色。每次采集慢速指标时对每个进程调用一次 `proc_pid_rusage`，一千个进程约 2 ms。这个调用读不了其他账户的进程，所以 `WindowServer`、`kernel_task` 和系统守护进程不在统计之内；`ps` 看得到它们是因为它是 setuid root，但每次的开销约为十倍。Intel 机型不显示功率，它的内核没有这项计数。
- 长时间运行的命令不再显示成“空闲”。原来会话日志停止变化 90 秒后卡片就回到空闲，而构建或测试运行期间会话日志是不出声的。现在，最后一条记录是尚未返回结果的工具调用的会话，最长 30 分钟内保持“工作中”，静默满 90 秒后还会写出已经持续多久（“工作中 · 已 3 分钟”）；两步之间只是在等模型时，保持 5 分钟。等待批准权限的工具调用在会话日志里看起来一样，显示也一样。
- 同一个 Agent 的多个会话。原来卡片显示最后写入的那份会话日志，开着两个会话时就在两者之间来回跳，已经结束、等你回复的会话还会被仍在输出的那个挡住。现在读取最近半小时内写入过的所有会话（最多四个），卡片优先显示等你回复的，其次是工作中的，再次是最近的，其余的在 Agent 名字旁边计数（“另有 2 个在工作”“另有 1 个在等你”）。
- Agent 消息的第一句排成标题——24 px 半粗体，最多两行——放在正文上方。项目名退为和其他卡片标题一样的灰色。
- 红色边框：卡片上的读数到了临界值、而且你能为此做点什么时出现——macOS 报告散热吃紧（thermal state 为 serious 或 critical）、内存压力达到 critical、磁盘或 Agent 额度只剩十分之一或更少。只看温度不会触发：M4 Pro 所有核心满载时，任务跑多久就有多久是 100–105 °C，而 macOS 认为这属于正常（nominal）。这时数字是红的，边框不是。额度低到这个程度时，数字还会以红底白字显示，不管卡片边框是什么状态；Agent 工作中或等你回复时，边框本身仍是绿色或琥珀色。
- “设置 → 显示 → 面板内容”：时钟显示秒（小一号，跟在分钟后面；只重画它们所在的矩形，开启后面板至少每秒收到一帧）、风扇那一行右侧的进程数，以及时钟布局。前两项默认关闭。
- Claude 的额度在两次启动之间保存在磁盘上，一起保存的还有下次最早可以请求接口的时间（`~/Library/Caches/com.beret21.MacTR/claude-usage.json`；内容是百分比、重置时间和当前登录账号的摘要，没有 token）。原来每次启动都要重新请求，短时间内启动几次就会收到 HTTP 429，随后一刻钟卡片上没有额度。超过六小时的读数不再显示。读数只属于取到它的那个账号：Claude Code 换了账号或退出登录后，读数和与它对应的等待时间一起作废——启动时立即生效，运行中最多五分钟内生效。账号从 `~/.claude.json` 的 `oauthAccount` 读取。
- `--snapshot --cores N` 支持 `--scene busy|idle|alarm`、`--seconds`、`--processes` 和 `--no-ambient`。

### 移除

- 两个桌宠 Bongo Cat 和皮卡丘，连同它们的美术素材。源码和由它构建出的 App 里不再有第三方美术素材。时钟卡片上它们原来站的位置，现在放的是磁盘和最忙的进程。面板上不再有任何东西随 CPU 负载而动，所以 CPU 繁忙不再让面板维持动画帧率：只有工作中或刚结束的 Agent 才会。

### 变更

- 仪表盘重新绘制，目标是隔着桌子瞥一眼就能读。面板是 9.16 英寸、216 PPI，一个像素 0.118 mm，而原来大部分文字是 11–17 px，也就是 1.3–2 mm 高。现在没有小于 16 px 的字；消息 20 px，读数 28–40 px，时钟 82 px。左侧是整齐的 3 × 2 网格（原来两行的列边界不一致）。CPU、GPU 和内存用同一种排布——一个环形，百分比写在环内，卡片的第二项读数以大字排在旁边，下面一条细节。时钟以时和分占满卡片宽度，除非另行开启，不显示秒。开机时长成了 CPU 卡片的副标题——放在风扇读数旁边时，转速一过 999 RPM 就没有位置了——进程数改为设置项。
- 颜色表示状态。数据统一用一种蓝色，第二组数据（上传、能效核心）用更深的蓝。琥珀色和红色只在需要注意时出现：负载达到 80% 和 95%，温度超过 90 °C 和 100 °C，内存压力，额度只剩四分之一或十分之一。原来阈值从一半负载就开始，每张卡片有自己的强调色，网络卡片超过 5 MB/s 就变琥珀色，于是屏幕上始终有九种高饱和色，却没有一种在传达信息。
- 每个 Agent 有自己的一张卡片，它在做什么是卡片上最先看到的东西：右上角一个词、卡片的边框和一层淡淡的底色，工作中是绿色，等你回复是琥珀色。两者都不是时卡片保持朴素，文字再暗一级灰。“等你回复”会留在卡片上——一块琥珀色的“等你回复”标牌和常亮的琥珀色边框，最长十五分钟——原来只有十秒钟的闪烁。原来无论 Agent 在做什么，卡片都染成各自品牌的颜色，而且套在一张外层卡片里，光标题行就占掉 40 px 高度。
- Agent 卡片：今日 token 和额度条是高度固定的页脚，额度到达时上面的消息不再移动 46 px。token 总数是页脚里的一行，不再是卡片上最大的数字。token 数量写成三位有效数字（“57.3万”“174万”“48.3M”）。不计入缓存读取时，标签写作“今日（不含缓存）”/ “Today, no cache”，原来的徽标去掉了。额度剩余不到四分之一之前都用数据色绘制——原来从一半起就是琥珀色。
- 网络卡片：实时速率各占一行大字，窗口内的峰值在标题行，图表用固定的对数刻度（10 KB/s 是高度的五分之一，1 MB/s 是五分之三，100 MB/s 是满高）。原来它按自己最高的柱子缩放，于是三十秒的空闲杂讯和一次下载把图表填得一样满。
- 内存卡片：图例是色块加完整的词（“活跃 常驻 压缩”），不再是每段一个字加一个数字，并显示交换空间。GPU 卡片：芯片名称在标题行。自定义卡片：脚本上次成功是多久以前，作为副标题显示在标题旁；自动字号在能让每一行保持完整时会降一到两级，而不是把某一行从词中间断开。
- 亮度改为色调曲线。原来高于 1 的档位把每个像素乘以一个系数再截断，对深色卡片上的浅色文字来说，提亮的正好是不该提亮的那一半：第 6 档时卡片被提亮 2.5 倍，白色文字却留在原处，正文相对卡片的对比度从 5.2:1 降到 3.4:1，主要文字和次要文字之间只剩 1.14:1。现在暗部只得到三分之一的提升，其余部分走伽马曲线，于是背景保持深色，接近顶端的两级灰仍然是两级灰。同一档位下，背景比原来更暗。
- 流畅模式按电影帧率播放动画。面板以 48 Hz 刷新，每两次刷新才接收一帧新画面，所以 24 fps 是它的上限；流畅模式现在就跑在这个帧率，均衡模式是 12 fps（原来分别是 10 和 4），节能模式仍是 2 fps。只有风扇转子在动时，节能和均衡以各自一半的帧率运行，流畅保持全帧率。每种帧率都能整除 48，所以每一帧停留的刷新次数相同。没有东西在动时，循环仍然跟着时钟走：每 2 秒、1 秒或 0.5 秒一帧，并对齐到整秒。
- 全新安装默认使用节能模式，原来是均衡。已保存的选择不受影响。
- 24 fps 时由面板充当时钟。一帧的传输需要 25–30 ms，占了两次应答之间 41.7 ms 的大部分，所以帧由一个独立的线程发送：上一帧还在线路上时，下一帧已经在绘制和编码，面板一应答就立即发出。以这个节奏发送的帧用 0.8 而不是 0.9 的 JPEG 质量编码，传输因此缩短 4 ms。原来每帧画完再发送，有 11–96% 的帧到达面板太晚，停留了三次刷新而不是两次；现在每一帧都停留两次（每十秒 241 帧中的 241 帧，M4 Pro 配 1920×480 面板）。
- 较慢的动画节奏按严格的定时器发出，即每一帧开始之后隔固定的间隔。在当前的 macOS 上 `Thread.sleep` 会晚醒最多 10 ms，相当于半次面板刷新；12 fps 时有四分之一的帧早到或晚到一次刷新。现在各帧之间相隔 83.3 ± 0.1 ms。
- 一帧的开销约为原来的四分之一。背景和卡片底板在进程存活期间一直缓存，文字和图表缓存到分钟变化或新数据到达为止，期间只重画风扇转子下方的矩形和工作中 Agent 卡片的四条边。什么都没动的帧不重画任何东西。亮度和旋转只作用于这些矩形，写进编码器保留的位图，JPEG 直接从它编码，不再多拷贝一次。M4 Pro 上主机侧每帧耗时：12.8 ms → 不到 3 ms。在 Agent 工作、稳定驱动面板的状态下，节能模式的 2 fps 约占一个核心的 5%、0.017–0.023 W，而 1.4.7 约为 9%、0.06–0.07 W；均衡模式 12 fps 约 18%、0.04–0.08 W，流畅模式 24 fps 为 27–39%、0.13–0.18 W。这些范围是同一个构建的多次独立测量：同样的工作耗多少电，取决于机器上其他负载把核心维持在什么频率；同一个构建在安静的下午测得 0.013 W，当晚执行同样数量的指令却测得 0.026–0.029 W。
- 帧按单调时钟定速，每一帧的到期时间是上一帧到期时间之后的固定间隔，而不是上一帧完成之后，所以编码和 USB 耗时不再拉长节奏。停转的风扇画成静止，也不再让循环保持动画状态；转子每帧的转角设了上限，在任何帧率下都不会看起来在倒转。
- `--benchmark` 分别报告传输耗时和等待面板应答的耗时，以及每一帧停留了多少次刷新。`--pipeline` 按 App 的方式发送；`--repeat-frame` 和 `--gap-us` 用来探测面板自身的时序。设置 `MACTR_CADENCE_LOG` 后，App 每十秒记录一次同样的统计。
- Agent 消息：一条消息的各段共享可用高度，不再是每段截成两行、下面空着一栏；拉丁单词、时间戳和标识符不再被拆到两行；句末标点悬挂在行尾，不会跑到下一行开头；`[label](target)` 只显示 label；列表项带项目符号，段落之间留空。
- `--snapshot --cores N` 绘制虚构数据时不再启动任何采集；原来每次渲染文档配图都会向 Anthropic 请求账号额度。`--snapshot` 还支持 `--use-preferences`（使用已安装 App 的设置）、`--warmup SECONDS` 和 `--brightness LEVEL`（该亮度档位下实际发给面板的画面）。
- Mac 上的预览窗口只会收到它还没显示过的帧。

### 修复

- 面板里留着一个没人读取的应答——前一个占用它的进程崩溃、被杀，或者在发出一帧之后、读取回复之前退出——之后它会拒绝下一次握手以及此后的每一次，直到重新插拔数据线。现在握手前会先把等着的数据读掉。
- 退出、暂停和每日定时都会等线路上的那一帧得到应答后再放开面板；`SIGTERM` 以和“退出”菜单项相同的方式退出 App。
- 在注册表条目不再带有 `gpu_gen` / `gpu-core-count` 的芯片上（M4 Pro 等），GPU 卡片显示成“GPU GPU”。现在显示芯片名称。
- 缓存的文字图层里的倒计时从当前分钟的起点算起，“2 小时后重置”不再取决于恰好是哪一帧画的。
- 用 Esc 中断的回合，在接下来的一分半钟里显示为“工作中”：Claude Code 的“[Request interrupted by user]” 一行被当成了提示词，Codex 的 `turn_aborted` 则被跳过，落到了它打断的那次调用上。现在两者都显示为空闲。
- Codex 为自己启动的子代理——“guardian”——会写一份自己的 rollout，比父会话的更新，于是每次都接管了 Codex 卡片。首行标明来源是子代理的 rollout 现在只统计 token，其余不采用。
- 每次采集都会把每份活动会话日志的末尾——最后 256 KB，每 2 到 8 秒一次——重新解析一遍，得到的还是上一次已经知道的内容。现在读数一直保留到文件发生变化。
- Codex rollout 的前 16 KB 如果恰好断在一个多字节字符中间，就会丢失项目名。
- 启动时第一次扫描当天会话日志所读取的全部内容，会一直占着内存直到 App 退出。这次扫描运行在之后负责驱动面板的那个工作项里，而工作项的自动释放池在它存活期间不会排空；在有 100 MB 会话日志的日子里，200 MB 的内存占用中有 100 MB 来自这里。现在这次扫描有自己的自动释放池，读取器每读半兆字节也有一个。
- 只要会话日志的最后 256 KB 里没有 Claude 说过的话，正在全力工作的会话的 Claude 卡片就是空的，还显示“空闲”：一长串工具调用期间，或者一次带图片的工具结果之后（它是单独的一行，一兆字节甚至更大）。现在会往更早的地方找最后一条消息——只找一次，此后只看新写入的部分。

## [1.4.7] - 2026-09-11

### Fixed

- The Codex card showed 100% remaining on both windows while the account was
  38% into its weekly limit. Two causes. Codex now tags each `rate_limits`
  reading with the pool it describes, and a guardian subagent session draws on
  a model-specific side pool (`limit_id` `codex_bengalfox`,
  "GPT-5.3-Codex-Spark") that reports its own 5-hour and 7-day windows at 0%
  used; taking whichever reading was newest let that pool win. And the quota scan only
  visited the four most recent day directories, which are keyed by the day a
  session *started* — the real reading sat in a rollout begun seven days
  earlier. Only the account pool (`limit_id` `codex`, or no id at all in
  older versions) is read now, and the scan covers 45 day directories filtered
  by each file's modification time.
- Pro-tier plans (`plan_type` `pro`, `prolite`) have no 5-hour cap, so the
  card shows the weekly window alone for them even if a reading carries a
  shorter block; Plus keeps 5h and 7d side by side. An unnamed plan shows
  whatever the reading carries.

### Notes

- Command Line Tools for Xcode 27.0 ship the macOS 27 SDK, in which SwiftUI's
  `@State` is a macro implemented by a `SwiftUIMacros` plugin — and ship no
  such plugin, so every SwiftUI file failed with "plugin for module
  'SwiftUIMacros' not found". `scripts/sdk-env.sh`, sourced by `test.sh` and
  the packaging script, builds against the newest 26.x SDK still on disk when
  the plugin is absent, and does nothing under a full Xcode or an explicit
  `SDKROOT`.
- Under the same Command Line Tools, SwiftPM 6.4 finds swift-testing's
  framework on its own but resolves its macro plugin through the search paths
  only intermittently: forced recompiles of the test target failed 5 times out
  of 8 with "plugin for module 'TestingMacros' not found", serial or parallel,
  with or without `SDKROOT`. `scripts/test.sh` now loads
  `libTestingMacros.dylib` explicitly with `-load-plugin-library`, which never
  failed in the same trials, and adds the old framework search paths only for
  toolchains before Swift 6.4. The README's packaging paths no longer name a
  fixed version.
- The packaging script no longer assumes where SwiftPM puts the release
  executable. The build system that ships with Swift 6.4 writes products to
  `out/Products/Release` rather than `<arch>-apple-macosx/release`, so the
  script asks `swift build --show-bin-path` with the same flags as the build.

## [1.4.6] - 2026-09-02

1.4.5 was prepared but never tagged or released, so its entries below ship
here for the first time. This section covers what came after it.

### Added

- The AGENTS card shows Codex's 5-hour quota window beside the 7-day one.
  Codex's `rate_limits` has always carried a `primary` and a `secondary`
  block, but only `primary` was read and assumed to be the 5-hour window.
  Which key reports which duration moves with what is active on the account,
  so while the 5-hour cap was suspended the card showed a single, mislabeled
  window. Both blocks are parsed and ordered by their own `window_minutes`.
- A Codex window whose reset time has passed is projected forward to the
  cycle that covers "now" and shown at zero until a fresher reading lands.
  Codex's reading is passive — it only updates when Codex runs — so the
  5-hour bar used to blank out after any idle stretch longer than five hours,
  which is most of a normal day.

### Fixed

- CPU and memory grew for as long as the app ran: after 2.7 days one copy was
  at roughly 30% CPU and 800 MB. Closing the settings window only hid it, and
  its SwiftUI `TabView` went on re-laying itself out on every once-a-second
  status tick because the frame counter was read in the same view body as the
  tabs; AppKit's tab implementation leaked a set of tab items on each pass
  (325k tab labels in a window that had been closed for days). Each tab is now
  its own view, so a status tick re-evaluates the Device tab alone, and the
  settings and schedule windows are released when closed. Measured with the
  window open for 60 s against the LCD: before, 56 tab-index projections, 224
  tab images and 112 observation registrars accumulated at 13.9% CPU; after,
  none of them at 7.3%.
- The menu-bar icon was redrawn and reassigned once a second whether or not
  the connected/paused state it depicts had changed — `log show` recorded a
  scene commit for the status item every second, forever. It is memoized on
  that pair now and rebuilt only on a transition.
- Network speed was double-counted under a system-wide VPN/proxy tunnel
  (Clash TUN mode and the like): traffic crossed the `utun` interface and was
  re-emitted on the physical adapter, so the dashboard showed tens of Mbps at
  idle. Only `en<N>` interfaces — Wi-Fi, Ethernet, USB/Thunderbolt dongles —
  are summed now, and the name check compares raw bytes so the per-tick path
  allocates nothing.
- Uptime, process count and fan RPM were illegible at a glance on the
  1920×480 panel. Uptime and process count are two centred 16 pt lines at the
  clock's brightness, and the fan label is 17 pt bold with a proportionally
  larger rotor icon.
- The daily schedule's executed-boundary set kept every key it had ever
  inserted. It keeps the current day's only; earlier days can never fire
  again.

### Notes

- `--open-settings` opens the settings window at launch, alongside the
  existing `--open-menu`, so the window's steady-state cost can be measured
  with `heap` and `sample` without driving the menu by hand.
- Healthy steady state on the reference machine after this release, LCD
  connected, `balanced` mode: about 18% of one core and a 210 MB footprint,
  flat — all of it the 4 fps frame pipeline. `eco` roughly halves it.

## [1.4.5] - 2026-07-30

### Fixed

- The CPU temperature was read from the wrong sensors. It came from IOHID's
  `PMU tdie*`, which is not the hot spot: measured idle versus eight busy
  threads, the SMC's `Tp*` sensors went 65.2 → 111.8 °C while HID reported
  54.1 → 74.4. The peak was understated by up to 37 °C. SMC is now the primary
  source, HID the fallback.
- The SMC key names were hardcoded per chip generation and largely wrong on
  this machine — `Tp01`, `Tp05`, `Tp0D`, `Tp1h`, `Tp0V`, `Te0L`, `Tg0U` and
  `Tg0g` do not exist, while real sensors including `Te04`, `Te06`, `Tex0…3`,
  `Tg04`, `Tg0y` and `Tg1l` were never read. The key table is enumerated once
  and filtered by prefix instead: 112 CPU and 22 GPU sensors here, against
  roughly 21 guessed at with about half absent. No new hardcoded list is needed
  for future silicon.
- CPU and GPU disagreed on how to aggregate — max versus mean — so the two
  numbers on the panel meant different things. Both now report the hottest
  sensor, which also makes an idle core's placeholder reading harmless.
- Temperature colour bands move to 70/90 °C, matched to a hottest-core reading
  and Apple Silicon's ~110 °C throttle point. The old 50/65 split was written
  for a cooler averaged value and would now sit on red permanently.
- The CPU/GPU/Memory gauge rings looked frozen. The sweep was correct all
  along, but the track was drawn in a dark shade of the fill colour, so a
  partial ring read as one solid circle. The track is now neutral — the same
  one the bar gauges use — and the ring is thicker, with the outer edge and
  card layout unchanged.

### Notes

Reading three times as many temperature sensors costs less than the old path,
not more: each key's size and type is captured during the one-time scan so
steady-state reads skip the `kSMCGetKeyInfo` round trip (55.5 → 23.7 ms), and
the sweep is throttled to 4 s. Amortised at the fastest cadence that is 0.67%
of one core, against roughly 0.85% before.

## [1.4.4] - 2026-07-29

### Added

- Settings → Display → Agent Token Usage → "Count cached-read tokens", deciding
  whether the AGENTS card's token totals include context re-read from the prompt
  cache. In a long session cache reads are the overwhelming majority of the
  input side — over 90% in the case that prompted this — so folding them in
  produces a number an order of magnitude larger than the ones Claude Code and
  Codex report for themselves. Neither reading is wrong, so it is now a choice.
  Defaults to on, which is exactly the previous behaviour.

  The collector accumulates the fresh and cached halves separately for both
  agents, so toggling the setting lands on the next metrics tick without
  re-reading a single transcript. Cache *writes* count either way: they are
  content sent for the first time that merely happens to be retained. Codex
  needs the mirror-image arithmetic of Claude's, because its `input_tokens`
  already contains `cached_input_tokens` while Claude's excludes both cache
  fields.
- A `不含缓存` / `NO CACHE` badge beside "Tokens Today" whenever cache reads are
  excluded, drawn in the column's own accent. Both modes otherwise print the
  same label over numbers an order of magnitude apart, which makes the panel
  unreadable without knowing the setting. The default accounting stays
  unmarked, so an unbadged card means what it always did.

## [1.4.3] - 2026-07-28

1.4.2 was prepared but never tagged or released, so its entries below ship here
for the first time. This section covers what came after it.

### Changed

- Halved the renderer's CPU cost by memoizing text measurement and the custom
  card's font-size search. Measuring strings was the dominant cost and nearly
  all of it was repeated work: the dashboard redraws 2-4 times a second while
  its data changes every couple of seconds. The worst offender walked up to
  fourteen candidate font sizes measuring once per character, every frame, for
  text produced by a script on a five-minute timer. Render fell from 11.4 ms to
  6.7 ms per frame and the whole app from roughly 26% to 14% of one core.
- Split `MonitorRenderer`'s 1776 lines by panel region into the class plus four
  extensions. The extracted bodies are byte-identical to the lines they
  replaced.
- `Fonts` no longer caches into an unsynchronised dictionary mutated from
  whichever thread is drawing, and `Fonts.mono` is cached at all — it was not,
  despite being called once per candidate size inside that search.

### Fixed

- Fixed a busy device leaving the engine disconnected indefinitely. A panel
  owned by another process and a panel that is simply absent returned the same
  "nothing to do", but only the absent case is woken by a hotplug event —
  releasing a USB interface announces nothing. Quitting whatever held the panel
  now recovers on the existing 5-60 s backoff instead of waiting for the user to
  replug.
- Stopped logging a custom script's stderr verbatim. It is arbitrary user
  content that routinely carries credentials, and `log` persists at `.notice`
  with public privacy, so splitting stderr away from the card in 1.4.2 kept
  secrets off the LCD only to write them somewhere they lasted longer. Only the
  byte count is logged now; the text reaches an attached terminal and no
  further.
- Fixed a rejected frame being reported as a dead device. `frameTooLarge` shared
  a catch with genuine USB errors, so a local encoding problem closed a healthy
  panel and reconnected into the same oversized frame forever. It could reach
  the wire at all because the encoder's quality ladder returned its lowest rung
  without re-checking the size.
- Finished bounding both agent transcript scans. The Claude cap covered only the
  file reads, leaving the per-file stat and the candidate array unbounded, and
  Codex had no cap at all.
- The handshake now refuses a panel that does not accept JPEG instead of sending
  it anyway, which would paint garbage. This also covers the CLI paths, which
  never checked.
- The frame size limit has a single definition rather than one per file.

## [1.4.2] - 2026-07-28

### Added

- Added Claude rate-limit windows to the AI Agents panel. The quota bar was never
  Codex-specific in the renderer, but Claude Code persists no rate-limit data on disk,
  so nothing supplied it. MacTR now makes one authenticated request to Anthropic's
  OAuth usage endpoint and shows the 5-hour and 7-day windows side by side. The token
  is read from Claude Code's own keychain item and **never refreshed** — the refresh
  token there is shared with Claude Code and rotating it would sign it out. This is the
  only network request MacTR makes; see the README for how to opt out.
- Enlarged both mascots. Pikachu goes from 49 to 66 pt and Bongo Cat from 0.54 to 0.78
  scale, and image drawing now requests high interpolation quality. At the old size the
  170 px Pikachu sprite lost its red cheeks and black outlines to downscaling and read
  as a pale yellow blob.
- Added a persistent runtime language picker for Simplified Chinese and English.
  Simplified Chinese is the first-run default, and both Settings and the menu bar
  can switch the entire app and LCD dashboard without restarting.
- Added localized runtime/device states, daily-schedule descriptions, dashboard
  labels, time units, and language-specific compact token formats.
- Added persistent Auto / Small / Medium / Large custom-card text sizing. Auto
  selects the largest fully fitting font, vertically centers short output, uses
  a large centered treatment for six-digit codes, and safely scales or truncates
  long text.

### Changed

- Moved the animated fan rotor beside the RPM label so it no longer crowds Bongo Cat.
- Added per-sample network rate colors: normal direction colors through 5 MB/s,
  orange above 5 MB/s, and red above 10 MB/s.
- Removed all prebuilt DMG, ZIP, and checksum attachments from public Releases.
  Releases are source-only; the README now documents the complete local standalone
  packaging and verification workflow.

### Fixed

- Fixed the brightness pass draining colour from the LCD. It scaled each channel
  independently and clipped at 255, so any channel already above 255/factor stopped at
  the ceiling while the darker channels kept climbing — every vivid colour slid toward
  white. At the default factor of 2.2 the accent red (239,68,68) rendered as a washed
  (255,152,128) and Bongo Cat's pink paws became pure white. Gain is now capped per
  pixel so the brightest channel lands exactly on 255, preserving the ratios between
  channels and therefore hue and saturation; dark pixels still get the full factor. The
  preview window never ran this pass, which is why only the panel looked faded.
- Fixed the quota reset countdown mixing languages: the split two-window layout fell
  back to a bare "3h"/"4d" while Codex showed "5 天后重置" in the same panel.
- Fixed reconnect building an unbounded call stack. `connectAndRun` and
  `runFrameLoop` called each other, so every reconnect cycle pushed two stack
  frames that never unwound; reconnection is now a loop with 5–60 s exponential
  backoff.
- Fixed a data race on the engine's `enabled`/`running` flags, which were plain
  `Bool`s written from the main thread, the USB queue and the IOKit hotplug
  queue. They are atomic now, and the remaining unsynchronised hotplug work
  moved onto the USB queue.
- Fixed a device conflict being reported as `Failed to set configuration
  (code -4)`. On macOS an exclusive-access conflict surfaces at
  `libusb_set_configuration`, not at `libusb_claim_interface`, so the friendly
  "device in use by another application" message was unreachable.
- Fixed `USBHotplug` leaking IOKit notification iterators: both product IDs
  shared one pair of variables, so every registration but the last leaked and
  could not be deregistered.
- Fixed the frame sender advancing its cursor by a fixed 4096 bytes rather than
  the number of bytes actually written, and enforced the previously unused
  650 KB frame limit.
- Fixed `JPEGEncoder`'s `rotate` parameter, whose name, default value and
  documentation all contradicted its `if !rotate { …rotate… }` implementation.
  It is now `rotate180`, and the handshake's `needsRotation` — parsed since
  1.0 but never read — is finally used.
- Made `--cli`, `--demo`, `--benchmark` and the `--cli --test` pattern honour the
  panel's own `needsRotation` instead of assuming every panel needs rotating.
  All of them already performed the handshake and discarded the result, so only
  the menu-bar engine read it. Every profile currently reports `true`, which is
  what the hardcoded behaviour assumed, so this changes nothing on today's
  panels — it removes a divergence that would appear the moment one reports
  `false`. The test pattern also ignored `-b`, and no longer does.
- Bounded the Claude agent scan, which read every session file modified today
  with no upper limit, and moved the quota fetcher's result behind a lock. The
  result was a plain `var` written from the URLSession callback; the semaphore
  already ordered that write before the read, but not in a way the compiler
  could see, so it emitted six concurrency warnings.
- Fixed custom-card output being contaminated by the script's stderr. The two
  streams shared one pipe, so warnings and exception text (potentially
  including credentials) were rendered on the LCD.
- Fixed the app querying `SMAppService` once per second from a menu-refresh
  timer, even with the menu closed.
- Fixed application logs being unretrievable: they were emitted at `.info`,
  which is not persisted, and `--cli` produced no terminal output at all.
- Fixed `swift test` being unrunnable without a full Xcode install; use
  `./scripts/test.sh`.
- Fixed the version number being duplicated across six locations that had
  drifted apart. `Info.plist` is now the only source.
- Fixed the dot-weather example hardcoding the author's personal paths,
  requiring a separate unpublished project even for `--sample`, falling back to
  an unboundedly stale cache, leaving requests without a timeout, and printing
  API keys into failure messages.

## [1.4.1] - 2026-07-27

### Added

- A reusable custom script card with a user-selected path, title, and 5-second to
  24-hour interval.
- Safe launch rules: shell files run as one `/bin/zsh` path argument; all other
  files require execute permission and a shebang. Output is plain text, capped,
  sanitized, non-overlapping, and time-limited.
- Eco, Balanced, and Smooth performance modes for explicit always-on tradeoffs.
- SMC diagnostics for verifying built-in fan access on a target Mac.

### Changed

- Rebalanced the 1920×480 layout into three compact top system cards and a lower
  Network / Custom / Clock + Fan row.
- Made the clock more prominent and integrated fan RPM plus a speed-reactive rotor
  above Bongo Cat, avoiding a mostly empty one-fan panel on Mac mini.
- Put live DOWN and UP rates on one line and labeled both series inside the network graph.
- Narrowed the Claude and Codex columns while retaining their full content.
- Replaced stale documentation assets with captures from the actual renderer, native
  menu, and settings interface.

### Fixed and optimized

- Corrected the AppleSMC C-ABI structure layout so fan keys read successfully on
  Apple Silicon.
- Replaced the retaining Core Image brightness path with reusable raster storage
  and an optimized C lookup table.
- Reused the frame sent to the LCD for Preview, throttled UI status delivery, reduced
  local transcript scanning, and avoided large tail-file allocations.
- Stopped metrics and USB work while output is paused or an absent LCD has no Preview.

### Packaging

- Standalone Apple Silicon DMG and ZIP remain self-contained with bundled libusb,
  ad-hoc signing, and SHA-256 checksums.

## [1.4.0] - 2026-07-27

### Added

- GPU device, Renderer/Tiler, temperature, and allocated-memory telemetry.
- Aggregate non-loopback download/upload speed with a 30-second trend graph.
- AppleSMC fan discovery with RPM, min/max values, percentage bars, and separate
  `FANLESS` and unavailable states.
- Persistent menu-bar settings for brightness, rotation, refresh interval, and
  disconnected-device preview behavior.
- Native Launch at Login control through `SMAppService`.
- Daily display schedules with calendar-aware pause/resume, overnight windows,
  sleep/wake reconciliation, and an optional quit-at-close action.
- Manual pause/resume state that leaves the scheduler and menu bar running.
- Reproducible App icon, settings/menu documentation renders, and schedule tests.

### Changed

- Reworked the 1920×480 dashboard into a 630 px system area and a 1252 px dual-agent
  area instead of four equal panels.
- CPU, memory, GPU, network, fans, date, time, uptime, and process count now share
  compact named regions while the complete Claude/Codex panels remain intact.
- Closing Preview or Settings now keeps the LSUIElement app running in the menu bar.
- A missing LCD no longer opens Preview automatically unless the user enables it.
- Removed Sparkle and the inherited upstream update feed. The menu now opens this
  repository’s Releases page on request.
- Minimum supported system is macOS 15 on Apple Silicon.

### Packaging

- Added a self-contained `MacTR.app` build with a pinned, source-built libusb 1.0.30
  dynamic library and bundled LGPL notices.
- Added ad-hoc signed DMG and ZIP release artifacts plus SHA-256 checksums.
- Removed Homebrew, SwiftPM cache, and developer-toolchain runtime paths from the
  packaged app.

### Known limitation

- The community release has no Apple Developer ID and cannot be notarized. The first
  launch therefore requires Control-click/right-click → Open.

## [1.3.11] - 2026-07-24

- Matched Finder’s disk capacity accounting by including purgeable space.
- Used memory pressure for memory severity and throttled disk polling.

[1.4.1]: https://github.com/luckykong/mac-thermalright-ai-monitor/releases/tag/v1.4.1
[1.4.0]: https://github.com/luckykong/mac-thermalright-ai-monitor/releases/tag/v1.4.0
