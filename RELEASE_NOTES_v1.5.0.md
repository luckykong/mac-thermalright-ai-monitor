# MacTR v1.5.0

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
