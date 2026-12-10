# MacTR — AI Agent & System Monitor for Thermalright LCD

[中文](README.md) · [English](README.en.md)

<p align="center">
  <img src="img/app-icon-v1.4.1.png" width="112" alt="MacTR app icon">
</p>

Turn the 1920×480 LCD on your Thermalright CPU cooler into a live dashboard that shows
your Mac's vitals **and what your AI coding agents are doing right now** — all native on
macOS, no Windows required.

![MacTR 1920×480 dashboard screenshot](img/dashboard.png)

![Dashboard](img/dashboard.gif)

The clock layout, once both agents have been idle for half an hour:

![Clock layout](img/dashboard-clock.png)

<sub>Both images come from the current renderer using its deterministic showcase
dataset, with no local metrics, session content, or script output. The physical LCD
and Preview window use the same 1920×480 rendering path.</sub>

> Fork of [beret21/MacTR](https://github.com/beret21/MacTR), reworked around a central
> **AI Agents** panel that tracks [Claude Code](https://claude.com/claude-code) and
> [Codex](https://openai.com/codex) sessions in real time.

## Highlights

### 🤖 AI Agents panel
Reads your **local** Claude Code and Codex session logs (read-only) and shows,
for each agent, side by side:

- **Current project** and the **last thing it said** — its opening sentence is set as a
  headline (24 px semibold, two lines at most) and the rest as body text. Markdown tables
  in the message are rendered as real aligned tables, not raw `| … |` text.
- **Several sessions at once** — there is one card per agent, and it shows the session
  that most needs looking at: one waiting for you if there is one, otherwise one that is
  working, otherwise the most recent. The others are counted beside the agent's name
  (`+2 working` / `+1 waiting`). Subagent sessions Codex starts itself are not counted.
- **Plan / step progress** — a localized `步骤 4/6` / `Step 4/6` badge plus a segmented progress bar, parsed from
  Codex `update_plan` and Claude `TodoWrite`. Stale plans from a finished turn disappear.
- **Today's token usage** — total + In/Out, using compact `万 / 亿` in Chinese and
  K / M / B in English. Whether context re-read from the prompt cache counts toward the
  total is your choice (see below).
- **Remaining quota** — % left + reset countdown, with the 5-hour and 7-day windows shown
  side by side (Codex Pro / Pro Lite accounts have no 5-hour cap and show the 7-day window
  alone). Codex comes straight from `rate_limits` in its session logs; Claude's
  comes from the one network request described below. With 10% or less left, the
  window is set white on a red plate; if the agent is neither working nor waiting at
  the time, the card's edge turns red as well.
- **Live status** — written at the top right of each card and shown by its edge:
  `WORKING` (green, the edge breathing slowly), `YOUR TURN` (an amber plate and an amber
  edge; the whole card flashes for the first 10 s, then holds steady for up to
  15 minutes), or `idle · 3h ago` (a plain card with its text one grey dimmer). State
  uses green and amber only, never the agent's own brand colour.
- **Long-running commands** — a transcript is silent while a build or a test run is
  going. As long as its last entry is a tool call whose result has not come back, the
  card stays `WORKING` for up to 30 minutes, and after 90 seconds of silence reads
  `WORKING · 3 MIN`; between steps, while the model is thinking, it holds for up to 5
  minutes. A turn stopped with Esc (Claude's `[Request interrupted by user]`, Codex's
  `turn_aborted`) is idle at once. Note that a tool waiting for you to approve a
  permission looks the same in the transcript, and reads `WORKING · N MIN` too.

### 🖥️ System panels

The left side is an even 3 × 2 grid: CPU / GPU / Memory above Network / Custom Card /
Clock. Claude and Codex each have a large card of their own on the right.

**Once both agents have been idle for 30 minutes the panel switches to its clock
layout**: the clock and the custom card move onto the two large cards on the right (a
168 px clock; the custom card's type scaled by 1.6), and Claude and Codex fold into two
small cards in the grid that keep when each last ran, on what, its last words, today's
tokens and its quota. The moment either agent is working or waiting for you, the next
collection switches back. The eight card outlines are the same in both layouts; only
their contents trade places. Turn it off under Settings → Display → Dashboard.

The whole layout is meant to be read at a glance from half a metre away. The panel is
9.16 inches at 216 PPI — one pixel is 0.118 mm — so nothing is set smaller than 16 px
(about 1.9 mm); messages are 20 px, key readings 28–40 px and the clock 82 px.

**Colour is used for state and nothing else.** Data is drawn in one blue, with a deeper
blue for a second series (upload, efficiency cores). Amber and red are kept for what
wants your attention: load from 80% / 95%, temperature above 90 °C / 100 °C, memory
under pressure / critical, a quota or a disk with 25% / 10% left. A quiet panel has no
amber or red on it, so when one appears it is worth a look.

**A few conditions turn a whole card's edge red**, so that you know which card to look
at from across the room: macOS reporting thermal pressure (a thermal state of serious
or critical, which is the system holding the machine back to cool it), memory pressure
at critical, a disk with 10% or less free, an agent quota with 10% or less left.
Neither load nor a temperature in degrees is one of them — an M4 Pro with every core
busy sits at 100–105 °C and macOS calls that nominal; the figure is red then, and the
card's edge is not.

- **CPU** — a usage ring with the percentage inside it, the temperature in large
  figures, the 1-minute load, and a bar per core along the bottom (performance cores
  light blue, efficiency cores deep blue); how long the Mac has been up is the card's
  caption. Temperature comes from IOHIDEventSystemClient, no sudo.
- **GPU** — a utilization ring, temperature, allocated memory, renderer and tiler bars
  along the bottom, and the chip's name in the title row.
- **Memory** — a usage ring coloured by memory pressure, gigabytes used, swap, and a
  stacked bar of active / wired / compressed.
- **Network** — the live ↓ and ↑ rates of all physical interfaces, a line of large
  figures each, the 30-second window's peak in the title row, and a mirrored trend
  chart below. The chart has a fixed logarithmic scale (10 KB/s is a fifth of the
  height, 1 MB/s three fifths, 10 MB/s four fifths, 100 MB/s all of it), so a bar's
  height is the magnitude. It is no longer scaled to the window's own maximum and no
  longer changes colour with the rate.
- **Clock** — the largest type on the panel: hours and minutes, with the date under
  them. No seconds by default — nobody reads the time to the second off a status
  panel, and the text layer is redrawn once a minute because of it. Turn them on under
  Settings → Display → Dashboard and they follow the minutes in smaller grey type;
  only the small rectangle holding those two digits is repainted. The panel is then
  sent a frame at least once a second, so Eco's idle refresh goes from one frame every
  two seconds to one a second.
- **Fan** — the row under the date: the rotor stays at the left, turns faster with
  the fan and stops when the fan does. A one-fan Mac shows one reading; multi-fan Macs
  use `×N`; `FANLESS` and `N/A` remain distinct.
- **Disk** — the row under the fan: free space on the volume your home
  folder is on (the figure Finder calls "available") over a bar of how much is used,
  read once a minute. Like a quota it is blue until it is running out: amber at 25%
  left, red at 10%.
- **Busiest process** — the bottom row of the clock card: the name of the process that
  used the most CPU over the last few seconds, in brackets its share of one core
  (counted as Activity Monitor counts it: eight cores flat out is 800%), and at the end
  of the row the CPU power the kernel puts down to it, in watts. Below 20% the name is
  grey, so that it stands out when the machine really is busy. Two limits. Only
  processes of **your own account** are counted: `WindowServer`, `kernel_task` and the
  system's daemons cannot be read, because an unprivileged program may only read its
  own account's processes — `ps` and `top` see the rest by being installed setuid root,
  and running `ps` every few seconds would cost about ten times what this does. And an
  Intel Mac's kernel keeps no per-process energy count, so no power is shown there.
- **Process count** — off by default; the same settings section puts it at the right of
  the fan's row (`PROCS 612`), and a fan reading too long to leave it room gives up its
  `RPM`.

### 🧩 Custom script card

- Choose a script, card title, and a repeat interval from 5 seconds to 24 hours.
- `.sh`, `.zsh`, and `.command` files run through `/bin/zsh`; other files require
  execute permission and a valid shebang.
- The card displays plain-text stdout/stderr only, capped at 8 KB with ANSI controls removed.
- Runs never overlap and time out automatically. A failure keeps the last successful
  output visible alongside the error state.
- Text sizing offers Auto / Small / Medium / Large. Auto picks the largest font
  that fully fits and vertically centers short output, gives six-digit codes a
  large centered treatment, and scales or safely truncates long text. If a size one
  or two steps smaller keeps every line whole instead of breaking one mid-word, it
  takes that.
- The title row shows how long ago the script last succeeded (`just now` / `5m ago`),
  or a red `ERROR` when it did not.

### ⚙️ Under the hood
- **Three performance modes** — Eco is the always-on default; Balanced animates more
  continuously and Smooth reaches the panel's film-rate ceiling. Metric cadence follows the mode.
- **Low-resource rendering** — reuses the 1920×480 raster and preview frame, applies
  brightness through an optimized C lookup table, and throttles status updates and
  local agent-log scans instead of accumulating per-frame work.
- **USB hotplug** — auto-reconnect on plug/unplug and sleep/wake.
- **On-Mac preview** — open it from the menu at any time, or opt into showing it
  automatically while the LCD is disconnected.
- **Menu bar app** — runs in the background with no Dock icon; closing Preview or
  Settings does not quit it.
- **Bilingual interface** — Simplified Chinese is the first-run default. Switch to
  English from the menu bar or Settings → General; menus, Settings, status messages,
  and the LCD dashboard update immediately, and the choice persists.

Performance modes trade animation smoothness and metric freshness for resource use.
The USB output remains 1920×480 in every mode.

| Mode | Active animation (agent working / just finished) | Fan only | Idle refresh | Best for |
|---|---:|---:|---:|---|
| Eco (default) | 2 fps | 1 fps | 2 s/frame | always-on use, lowest cost |
| Balanced | 12 fps | 6 fps | 1 s/frame | more continuous animation |
| Smooth | 24 fps | 24 fps | 0.5 s/frame | film rate, fan and small animations included |

The panel refreshes at 48 Hz, and its firmware takes a new frame only on every
other refresh — 24 fps, the film cadence, is the hardware's ceiling. Animation
rates are therefore whole divisions of 48 (24 / 12 / 6 / 2 / 1), so every frame is
held for the same number of refreshes; 30 fps cannot be delivered to this panel, and
would alternate two- and one-refresh holds if it could. When nothing on screen is
moving the loop falls back to following the clock's seconds, and Eco's 2 fps and
1 fps are aligned to the clock as well.

At 24 fps the panel sets the pace. A frame takes 25–30 ms just to transfer (about
9 MB/s), most of the 41.7 ms two refreshes last, so the next frame is drawn and
encoded while the previous one is still on the wire and leaves the moment the panel
acknowledges it; frames at that cadence are encoded at JPEG quality 0.8 (0.9
otherwise) to leave the transfer some slack. Measured on an M4 Pro with a 1920×480
panel, Smooth held all 241 frames of every ten seconds for exactly two refreshes;
Balanced's 12 fps leaves on a strict timer, 83.3 ± 0.1 ms apart.

Each frame repaints only what moves. The background and card plates are cached
once, text and charts are drawn once a minute (or when data changes), the fan rotor
(and the seconds, when shown) erase and redraw only their own small rectangles, and a
working agent's card repaints only the edge that breathes; a frame in which nothing
moved repaints no pixels at all. Brightness and the 180° rotation
touch only those rectangles too, and the JPEG is encoded straight from the processed
buffer. On an M4 Pro the host-side cost of a frame fell from about 12.8 ms to under
3 ms.

Steady state on the same M4 Pro driving the panel while an agent worked (45 seconds,
starting 8 seconds after launch):

| Version / mode | Animation | Power | CPU (of one core) |
|---|---:|---:|---:|
| 1.4.7 Eco | 2 fps | 0.06–0.07 W | about 9% |
| Eco | 2 fps | 0.017–0.023 W | about 5% |
| Balanced | 12 fps | 0.04–0.08 W | about 18% |
| Smooth | 24 fps | 0.13–0.18 W | 27–39% |

At the same frame rate Eco uses about half the CPU 1.4.7 did and a quarter to a third
of the power. The first seconds after launch cost 7–12 J more (scanning agent logs; it
grows with the day's logs). Physical memory is around 45 MB. Each mode was measured
two to four times and the ranges are those runs: what the same work costs depends on
the clock speed the rest of the machine's load has the cores at. One build, executing
almost the same number of instructions, read 0.013 W on a quiet afternoon and
0.026–0.029 W that evening with the machine busy. So two versions have to be compared
by alternating them at the same moment, not by subtracting readings taken at
different times. Hardware, log size, and telemetry availability affect the result too.

### 🕘 Menu bar, login launch, and daily scheduling

- Pause/resume LCD output, reconnect, preview, and open Settings from the menu bar.
- Choose 简体中文 or English from the menu-bar Language submenu or the picker at the
  top of General Settings; no restart is required.
- Uses macOS `SMAppService` for Launch at Login—no hand-written LaunchAgent.
- A daily schedule can pause output at one time and resume at another, including
  overnight active windows.
- The close action can instead quit MacTR. A terminated app cannot start itself at the
  resume time; reopen it manually or use Launch at Login.
- Brightness, rotation, refresh interval, preview behavior, and schedule settings persist.
- Brightness is a tone curve, not a multiplier: the cards' background gets a third of
  the lift, the middle of the range follows a gamma curve, and greys near white keep
  their separation. Turning it up leaves the background dark, so the contrast between
  text and card — and between primary and secondary text — is not flattened (the old
  multiply-and-clip took body text from 5.2:1 to 3.4:1 at level 6).

<table>
  <tr>
    <td width="36%"><img src="img/menu-bar-v1.4.1.png" alt="MacTR native menu-bar controls"></td>
    <td width="64%"><img src="img/settings-v1.4.1.png" alt="MacTR Simplified Chinese language settings"></td>
  </tr>
</table>

<sub>The menu image is captured from the running native `NSMenu`; the Settings image
is the real SwiftUI interface from the same build.</sub>

## Distribution

This repository **does not provide prebuilt apps, DMGs, or ZIPs anymore**. GitHub
Releases retain version history and GitHub-generated source archives only; those
`Source code` archives are not executable applications.

That was decided while the UI still carried two decorative third-party mascots, a Bongo
Cat and a Pikachu, whose artwork this project does not own. Versions up to and
including 1.4.7 still contain that artwork: do not redistribute builds of those
versions. Later versions have removed both mascots and their assets, and neither the
source nor an app built from it contains third-party artwork any longer.

## Hardware

| | |
|---|---|
| **Product** | [Thermalright Trofeo Vision 9.16 LCD](https://www.thermalright.com/product/trofeo-vision-9-16-lcd-black/) |
| **Display** | 9.16" IPS, 1920 × 480 |
| **Connection** | USB Type-C (USB 2.0) |
| **Device** | `0416:5408` (LY Bulk protocol) |

## Runtime requirements

- Apple Silicon Mac (M1–M5)
- macOS 15 (Sequoia) or newer
- Thermalright Trofeo Vision 9.16 LCD (the manual Preview still works without hardware)

## Build a standalone app from source

These steps create a self-contained app, DMG, and ZIP that can be copied to another
Apple Silicon Mac. The resulting app bundles libusb, so the target Mac does not need
Homebrew, Swift, or Xcode.

### 1. Prepare the build Mac

- Apple Silicon Mac running macOS 15 or newer.
- Xcode or Command Line Tools with Swift 6.1 support (Xcode 16.3 or newer is
  recommended). If you use Command Line Tools only, verify that `swift`, `xcrun`,
  `clang`, `make`, `codesign`, `hdiutil`, and `iconutil` are available.
  Note that **Command Line Tools for Xcode 27.0** ship the macOS 27 SDK, in which
  SwiftUI's `@State` is a macro, without the `SwiftUIMacros` plugin that implements
  it, so a bare `swift build` fails with "plugin for module 'SwiftUIMacros' not
  found". `scripts/test.sh` and the packaging script fall back to the 26.x SDK still
  on disk through `scripts/sdk-env.sh`; `source scripts/sdk-env.sh` before building
  by hand (a full Xcode install is unaffected).
- `pkg-config` from [Homebrew](https://brew.sh/). The packaging script downloads and
  builds pinned libusb 1.0.30 itself; Homebrew libusb is not a runtime dependency.

```bash
xcode-select --install                 # macOS reports if it is already installed
brew install pkg-config

swift --version
xcrun --sdk macosx --show-sdk-path
pkg-config --version
```

### 2. Get the source

```bash
git clone https://github.com/luckykong/mac-thermalright-ai-monitor.git
cd mac-thermalright-ai-monitor
git checkout main
```

### 3. Build the standalone packages

```bash
chmod +x packaging/build-release.sh
./packaging/build-release.sh
```

The script:

1. Downloads libusb 1.0.30 source and verifies its pinned SHA-256.
2. Builds libusb and MacTR for arm64 with macOS 15 as the deployment target.
3. Creates `MacTR.app` with bundled libusb and license files.
4. Removes Homebrew, SwiftPM cache, and development-machine absolute dependencies.
5. Ad-hoc signs the app and creates a DMG, ZIP, and checksum file.

Main outputs:

```text
.build/release-package/MacTR.app
dist/v<version>/MacTR-v<version>-macos-arm64.dmg
dist/v<version>/MacTR-v<version>-macos-arm64.zip
dist/v<version>/SHA256SUMS.txt
dist/v<version>/AppIcon.icns
dist/v<version>/app-icon.png
```

`<version>` is `CFBundleShortVersionString` from `Sources/MacTR/Resources/Info.plist`
(for example `1.4.7`). Under `dist/`, the first three are the distributable artifacts;
the last two are icon copies produced along the way.

### 4. Verify the packages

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

`otool -L` should not show `/opt/homebrew`, `.build`, or an absolute development-machine
path.

### 5. First launch on another Mac

Open the DMG and drag `MacTR.app` to Applications, or unzip the ZIP and move the app.
The local build is ad-hoc signed, not Developer ID notarized. On first launch,
Control-click or right-click the app, choose **Open**, and confirm once. Do not disable
Gatekeeper globally.

### Quick development build

For local development only, without a standalone app:

```bash
brew install libusb pkg-config
swift build -c release
.build/release/MacTR --preview
```

This quick build may depend on `/opt/homebrew` and should not be copied to another Mac.
Use `packaging/build-release.sh` for a transferable private build.

### Running tests

```bash
./scripts/test.sh
```

The tests use swift-testing. It ships with the Command Line Tools, but SwiftPM before
Swift 6.4 does not add its framework and dylib directories to the search paths, so a
bare `swift test` fails with `no such module 'Testing'`; SwiftPM 6.4 (Command Line
Tools 27) finds the framework itself but intermittently fails to find its macro plugin
("plugin for module 'TestingMacros' not found"). The script handles both: it supplies
the search paths on older toolchains and loads `libTestingMacros.dylib` explicitly with
`-load-plugin-library` on newer ones; with a full Xcode install it calls `swift test`
directly.

## Modes

```bash
.build/release/MacTR                 # menu-bar app (LCD, or quiet background mode without it)
.build/release/MacTR --preview       # force the on-Mac preview window
.build/release/MacTR --demo          # drive the LCD with the built-in showcase dataset
.build/release/MacTR --snapshot x.png --cores 10   # render one demo frame to a PNG
.build/release/MacTR --snapshot x.png --cores 10 --language en  # render the English dashboard
.build/release/MacTR --snapshot x.png --cores 10 --scene idle   # the demo data's three scenes: busy (default) / idle (clock layout) / alarm (every alarm)
.build/release/MacTR --snapshot x.png --cores 10 --seconds --processes   # seconds and the process count on; --no-ambient turns the clock layout off
.build/release/MacTR --snapshot x.png --redact-agents   # real metrics + redacted session text
.build/release/MacTR --snapshot x.png --use-preferences --warmup 35   # Render with the installed app's settings (language, custom card), warmed up until the network history is full
.build/release/MacTR --snapshot x.png --cores 10 --brightness 6   # the picture as sent to the panel at brightness 6 (it differs a good deal from the design)
.build/release/MacTR --gif x.gif --frames 60 --fps 12 --scale 2   # animated demo GIF (60 frames is exactly one breath)
.build/release/MacTR --benchmark 120 # measure achievable LCD frame rate
.build/release/MacTR --benchmark 480 --fps 24 --pipeline   # send the way the app does; count refreshes per frame
.build/release/MacTR --smc-test      # diagnose built-in fan access
```

Only one process can hold the USB device at a time — stop the running instance before
using `--demo` / `--benchmark`.

## How agent data is read

Apart from the single Claude quota request described below, MacTR does not use the
network. It reads the local session transcripts the CLIs already write to disk:

| Agent | Source | What's parsed |
|---|---|---|
| Claude Code | `~/.claude/projects/*/*.jsonl` | assistant messages, `usage` tokens, `TodoWrite` |
| Codex | `~/.codex/sessions/YYYY/MM/DD/*.jsonl` | agent messages, `token_count`, `rate_limits`, `update_plan` |

Token totals are scoped to the local day; the panel gracefully shows the last session's
context when an agent hasn't run yet today.

### Do cached tokens count?

In a long session the overwhelming majority of input is **context re-read from the
prompt cache** — measured at well over 90% of the input side — so a total that folds it
in reads an order of magnitude larger than the figures Claude Code / Codex report
themselves. Both readings are correct; they answer different questions, so it is a
setting: **Settings → Display → Agent Token Usage → "Count cached-read tokens"**
(on by default, preserving the previous behaviour).

| | On (default) | Off |
|---|---|---|
| Answers | how many tokens were sent to the model today | how much genuinely new content there was today |
| Claude | `input_tokens + cache_creation + cache_read` | `input_tokens + cache_creation` |
| Codex | `input_tokens + cache_write` | `input_tokens - cached_input + cache_write` |

Cache *writes* count either way — they are content sent for the first time that merely
happens to be retained. Flipping the switch takes effect immediately; no rescan.

With it off, the "Tokens today" label on the panel reads **"Today, no cache"**
(`今日（不含缓存）` in Chinese). The default accounting is left unmarked — a card that
says "Tokens today" means exactly what it did before this setting existed.

### Claude quota: the one network request

Codex writes `rate_limits.primary`/`secondary` (percent used + reset time — usually the
5-hour and 7-day windows respectively, though which key reports which duration moves with
whatever caps are currently active on the account) into **every** rollout line, so MacTR
gets its quota for free. The catch is that this reading is passive — it only updates while
Codex is actually running, unlike Claude's active poll below. If the last reading's reset
time has already passed (Codex idle longer than a 5-hour window, say), MacTR rolls it
forward to the cycle that currently covers "now" using the window's known length and shows
it at zero usage, rather than letting the bar disappear — the next real reading replaces
that optimistic guess as soon as Codex runs again.

Two rules decide which reading is used. First, `rate_limits` carries a `limit_id`, and only
the account pool counts (`limit_id` `codex`, or no field at all in older versions). A
guardian subagent draws on a model-specific side pool (`codex_bengalfox`,
"GPT-5.3-Codex-Spark") that reports its own 5-hour and 7-day windows at a permanent 0%
used; "newest reading wins" let it displace the real pool and park the card at 100%
remaining. Second, accounts whose `plan_type` is `pro` or `prolite` have no 5-hour cap, so
they show the weekly window alone even if a reading carries a shorter block; `plus` shows
both, and a reading without a plan name is shown as it is. Rollouts are also filed under
the day their session *started*, and a session can run for a week, so the scan picks files
by modification time (the last three days) rather than by directory date. Claude Code
persists no such thing anywhere on disk — not in `~/.claude/projects`, `stats-cache.json` or `sessions/`. The only source is
an authenticated `GET https://api.anthropic.com/api/oauth/usage`.

MacTR makes that **one** request and shows the 5-hour and 7-day windows side by side:

- The token comes from Claude Code's own keychain item (`Claude Code-credentials`) via
  `/usr/bin/security`. macOS asks for permission the first time; choose "Always Allow".
- **It never refreshes the token.** The refresh token in that item is shared with Claude
  Code, and rotating it signs Claude Code out. When the access token expires the quota
  bars simply disappear until Claude Code renews it during normal use.
- At most one request every 5 minutes, backing off to 15 after a failure. It runs on a
  background thread and never blocks metrics collection.
- The last answer, and the earliest time the endpoint may be asked again, are kept in
  `~/Library/Caches/com.beret21.MacTR/claude-usage.json` (percentages, reset times and
  a one-way digest of the signed-in account; no token, and not the account's id
  itself). A relaunch shows that answer first and does not ask again before it is due
  — every launch used to ask, and a few of them in quick succession drew an HTTP 429
  and fifteen minutes with no quota bar. An answer more than six hours old is no
  longer shown.
- That answer belongs to the account it was fetched for. Sign in to another account in
  Claude Code, or sign out, and the previous account's reading is discarded together
  with its wait: at once on a relaunch, and within five minutes while running. Who is
  signed in is read from Claude Code's own `~/.claude.json` (the account and
  organisation under `oauthAccount`), not from the network.
- The request carries only the token — no transcript content, project names or machine
  details.

Deny the keychain prompt if you would rather not have it: the quota bars stay empty and
nothing else changes.

## Privacy

Metrics and agent transcripts stay local and read-only. There is no telemetry and no
usage data is uploaded.

The only outbound request is the Claude quota lookup described above: it sends the OAuth
token Claude Code already holds on this machine, in exchange for your own usage
percentages. “View Latest Release” only opens this repository’s Releases page in your
default browser when you choose it.

## Credits

- [beret21/MacTR](https://github.com/beret21/MacTR) — the original macOS driver this is built on
- [thermalright-trcc-linux](https://github.com/Lexonight1/thermalright-trcc-linux) — LY Bulk protocol reverse engineering
- [fermion-star/apple_sensors](https://github.com/fermion-star/apple_sensors) — IOHIDEventSystemClient temperature reading

> Versions up to and including 1.4.7 had two decorative mascots, a Bongo Cat
> ([kuroni/bongocat-osu](https://github.com/kuroni/bongocat-osu)) and a Pikachu
> ([PokeAPI/sprites](https://github.com/PokeAPI/sprites); Pokémon is © Nintendo /
> Creatures / GAME FREAK). Later versions have removed them.

## License

MacTR is available under the [MIT License](LICENSE). Local packaged builds dynamically link
libusb 1.0.30 (LGPL-2.1-or-later); its complete license and source information are bundled
inside the app.

---

Built with Swift + libusb. Developed with [Claude Code](https://claude.com/claude-code).
