<p align="center">
  <img src="assets/logo.png" width="112" height="112" alt="Cippus logo">
</p>

<h1 align="center">Cippus</h1>

<p align="center">Coding quotas at a glance.</p>

<p align="center">
  <a href="https://github.com/oskar-albers/cippus/releases/download/v1.0.2/Cippus-1.0.2-macOS-arm64.dmg"><strong>Download for Apple Silicon</strong></a>
  · <a href="#providers">Providers</a>
  · <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src="assets/notch-strip.png" width="520" alt="Cippus with Antigravity and Claude Code on the left and Codex on the right">
</p>

## Install

Open the DMG and drag **Cippus.app** into **Applications**. The app targets macOS 12 or later. The download is ad hoc signed, so macOS may block it. You can also [build it locally](#build-from-source) or get the ZIP and checksums from [Releases](https://github.com/oskar-albers/cippus/releases/latest).

Upgrading from Notch Limits? Quit the old app before opening Cippus. Cippus uses the same preferences.

## Use it

- **Hover** over a percentage for its reset countdown, or **click** for details.
- **Drag** a tile to reorder it or move it to the other side.
- **Hover at the center** of the notch or right-click a tile to open Settings.

Quotas refresh every minute. Yellow starts at 80% used, red at 90%.

## Providers

**On by default:** Antigravity, Claude Code, and Codex. Sign in with their respective CLIs.

**Enable in Settings:** OpenCode Go, Devin, Pi, Oh My Pi, Muse Code, Gemini CLI, ZCode, and GLM Coding Plan. Cursor, Grok Build, Kimi Code, and MiniMax use accounts configured in Oh My Pi.

Gemini needs a file-backed Google sign-in and `NOTCH_GEMINI_PROJECT` or `GOOGLE_CLOUD_PROJECT`. ZCode uses a compatible config at `~/.zcode/cli/config.json`. GLM can use Oh My Pi or `ZAI_CODING_PLAN_API_KEY` / `ZHIPU_CODING_PLAN_API_KEY`.

**Add your own:** In Settings, choose a trusted executable that prints quota JSON. Send percentages remaining using `fiveHour`, `daily`, `weekly`, or `monthly`. Optional reset timestamps are Unix milliseconds, for example `{"weekly":40,"weeklyReset":1800000000000}`.

## Build from source

Install Xcode Command Line Tools, stable Rust, and `librsvg` (`brew install librsvg`).

```sh
./build.sh
open 'build/Cippus.app'
./build.sh --test
```

The build fetches and verifies a pinned [Monocode](https://github.com/hardbeat920/monocode) archive. A separate Monocode checkout isn’t needed.

[MIT license](LICENSE) · [Monocode notices](helper/MONOCODE-LICENSE) · [Orca notices](helper/ORCA-LICENSE)
