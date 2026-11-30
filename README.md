<p align="center">
  <img src="assets/logo.png" width="128" height="128" alt="Notch Limits logo">
</p>

<h1 align="center">Notch Limits</h1>

<p align="center">
  <strong>Your coding quotas, at a glance.</strong><br>
  A small macOS app that shows how much of each subscription you’ve used, right beside the notch.
</p>

<p align="center">
  <a href="#install">Download</a>
  · <a href="#quick-start">Quick start</a>
  · <a href="#providers">Providers</a>
  · <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <a href="https://github.com/oskar-albers/notch-limits/actions/workflows/ci.yml"><img src="https://github.com/oskar-albers/notch-limits/actions/workflows/ci.yml/badge.svg" alt="macOS build status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-31343b" alt="MIT license"></a>
</p>

<p align="center">
  <img src="assets/notch-preview.png" width="520" alt="Notch Limits beside the camera notch, with a Claude Code popover showing two quota windows and their reset times">
  <br><sub>App preview with sample quotas.</sub>
</p>

## Install

[Download the Apple Silicon DMG](https://github.com/oskar-albers/notch-limits/releases/download/v1.0.0/Notch-Limits-1.0.0-macOS-arm64.dmg), open it, and drag **Notch Limits.app** into **Applications**. Open the app from Finder. It runs beside the notch and doesn’t add a Dock icon. A ZIP is also available on [GitHub Releases](https://github.com/oskar-albers/notch-limits/releases/latest).

The app is ad hoc signed and isn’t Apple-notarized. macOS may block the downloaded app. [Build from source](#build-from-source) gives you a locally built copy. The project targets macOS 12 or later, and the downloadable build is for Apple Silicon.

You’ll also need the provider CLIs and sign-ins for the quotas you want to see. The app includes its own quota helper and runs without a separate Monocode installation.

## Quick start

1. Open Notch Limits. Antigravity, Claude Code, and Codex appear by default.
2. Pause at the center of the notch and click **Settings…**. You can also right-click either strip.
3. Turn on the providers you use. Click the circular arrow in Settings to scan for installed CLIs.
4. Drag a logo or percentage to reorder the provider or move it across the notch. The insertion marker shows where it’ll land.

### Read the strip

- The numbers are **percent used**. Yellow starts at 80%, and red starts at 90%.
- Hover over a percentage for the reset countdown. Click it or the logo for labeled quota periods, exact reset times, and a refresh control.
- Values refresh about once a minute. A failed request dims the last successful value. A dash means there’s no reading yet.
- The seventh visible provider starts a second row. Drop farther out along the menu bar to snap a tile to the outer edge of its side.

## Providers

| Provider | Quota source |
| --- | --- |
| **Antigravity** | Existing sign-in in the `agy` CLI. |
| **Claude Code** | Existing local Claude Code sign-in. |
| **Codex** | Existing local Codex sign-in. The tile shows the weekly quota. |
| **OpenCode Go** | Configured OpenCode Go account. The popover also shows monthly usage when reported. |
| **Devin** | Signed-in Devin CLI. |
| **Pi** | An Anthropic or Codex subscription selected in Pi. |
| **Oh My Pi** | `omp usage --json`. The tile shows the highest reported usage across configured accounts for each period. |
| **Cursor, Grok Build, Kimi Code, MiniMax** | Sign in to the corresponding account in Oh My Pi. |
| **Muse Code** | Signed-in `muse` CLI with `muse usage --json` support. |
| **Gemini CLI** | File-backed Google sign-in and its Code Assist project. Set `NOTCH_GEMINI_PROJECT` or `GOOGLE_CLOUD_PROJECT` in the app’s environment. |
| **ZCode** | Compatible local Coding Plan configuration in `~/.zcode/cli/config.json`. |
| **GLM Coding Plan** | Oh My Pi plan account, or `ZAI_CODING_PLAN_API_KEY` / `ZHIPU_CODING_PLAN_API_KEY` in the app’s environment. |

The CLI scanner finds known executables without starting them. An installed CLI can still need an eligible subscription. Fx and Hermes appear in the catalog and can be connected through custom adapters.

### If a quota is missing

Open the provider’s popover and hover over its status for more detail. Check that you’re signed in through the required CLI and that its account reports subscription quotas. Claude rate limits can temporarily delay its next check, while other providers continue refreshing.

## Add a custom provider

Choose **Settings → Add Provider…**, select a local executable you trust, and pick its quota periods. The executable should print a single JSON object to standard output. The values are percentages **remaining** from 0 to 100. Notch Limits converts them to percentages used.

```json
{
  "fiveHour": 70,
  "weekly": 40,
  "weeklyReset": 1800000000000
}
```

Supported keys are `fiveHour`, `daily`, `weekly`, and `monthly`. Add `Reset` to any key for an optional Unix timestamp in milliseconds. For example, `dailyReset` is the timestamp for the daily quota reset.

Custom adapters run with your user permissions. Built-in readers use the existing local sign-in, provider CLI, or configured environment. They fetch quota data and leave credential renewal to the provider CLI.

## Build from source

Install the Xcode Command Line Tools, stable Rust, and `rsvg-convert` from Homebrew’s `librsvg` package. From a clean clone:

```sh
brew install librsvg
./build.sh
open 'build/Notch Limits.app'
```

The script downloads a pinned, checksum-verified Monocode source archive and applies the quota-reader patch in [helper](helper/). It builds the AppKit app and Rust helper, packages the icon, and ad hoc signs the bundle. All generated files live in `build/`.

Run the quota tests with:

```sh
./build.sh --test
```

GitHub Actions builds the macOS app and runs the quota tests on pushes and pull requests. If you’re contributing a provider, include a sanitized response fixture and document the sign-in method and quota periods it supports.

## Credits

Notch Limits is [MIT-licensed](LICENSE). Quota code and artwork use [Monocode](https://github.com/hardbeat920/monocode), whose license is included in [helper/MONOCODE-LICENSE](helper/MONOCODE-LICENSE). Other integrations were informed by [Orca](https://github.com/stablyai/orca), [Oh My Pi](https://github.com/can1357/oh-my-pi), and [Gemini CLI](https://github.com/google-gemini/gemini-cli). Provider marks identify their respective services.
