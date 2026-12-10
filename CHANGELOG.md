# Changelog

All notable changes to MacTR are documented here.

## [1.5.0] - 2026-12-11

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
