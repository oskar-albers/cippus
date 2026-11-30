# Notch Limits

Notch Limits is a macOS menu bar app that shows coding subscription quotas beside the notch. It shows percentage used, highlights high usage, and keeps the last successful values dimmed when a refresh fails.

- Click a logo or percentage for quota periods and reset times.
- Hover over a percentage to see its reset countdown.
- Drag a provider tile to reorder it or move it to the other side. More than six providers wrap to another row.
- Hover at the center of the notch, or right-click a tile, to open Settings.

## Build from source

Requires macOS 12 or newer, Xcode Command Line Tools, stable Rust, and `rsvg-convert` from `librsvg` (`brew install librsvg`). The current build has been exercised on Apple Silicon.

```sh
./build.sh
open 'build/Notch Limits.app'
./build.sh --test
```

The build downloads a pinned, checksum-verified Monocode source archive and applies the small quota-reader patch in [helper](helper/). It does not need a separate Monocode checkout. The built app includes the helper. Provider accounts and external CLIs are set up separately.

## Providers

- **Antigravity, Claude Code, Codex** are enabled by default. Antigravity uses the signed-in `agy` CLI. Claude and Codex use their existing local account setup. The Codex tile shows the weekly quota.
- **OpenCode Go, Devin, Pi** can be enabled in Settings. OpenCode Go needs its own configured Go account. Devin needs a signed-in CLI. Pi reads quota for a supported Anthropic or Codex subscription selected in Pi.
- **Oh My Pi, Cursor, Grok Build, Kimi Code, MiniMax** use Oh My Pi’s JSON quota command. Sign in to the corresponding account in Oh My Pi. The Oh My Pi tile shows the highest reported usage across its configured accounts for each period.
- **Muse Code** uses a signed-in version of `muse` that supports `muse usage --json`.
- **Gemini CLI** needs a file-backed Google sign-in and the associated Code Assist project. Set `NOTCH_GEMINI_PROJECT` or `GOOGLE_CLOUD_PROJECT` in the app's environment. The tile shows the most-used quota bucket. Gemini owns sign-in renewal.
- **ZCode** reads a compatible local Coding Plan configuration in `~/.zcode/cli/config.json`. **GLM Coding Plan** can use a plan account configured in Oh My Pi or `ZAI_CODING_PLAN_API_KEY` / `ZHIPU_CODING_PLAN_API_KEY` in the app's environment.
- **Fx and Hermes Agent** appear in the CLI catalog and can be connected with a custom quota adapter.

CLI discovery looks for known executables without starting the harnesses. Optional integrations may need a subscription or a specific sign-in method to return quota. A missing reading is displayed as a dash.

## Custom providers

In **Settings → Add Provider…**, choose a trusted executable and the quota periods it reports. Notch Limits runs it locally and reads JSON from standard output. Supported keys are `fiveHour`, `daily`, `weekly`, and `monthly`. Values are percentages **remaining** from 0 to 100. Optional keys such as `weeklyReset` use a Unix timestamp in milliseconds.

```json
{"fiveHour": 70, "weekly": 40, "weeklyReset": 1800000000000}
```

A bundled example credential is never required. Built-in readers use the local provider sign-in, configured environment, or supported provider CLI. Custom adapters run with your user permissions.

## Credits

Notch Limits is MIT-licensed. Quota code and provider artwork use [Monocode](https://github.com/hardbeat920/monocode), whose license is included in [helper/MONOCODE-LICENSE](helper/MONOCODE-LICENSE). Some additional integrations were informed by [Orca](https://github.com/stablyai/orca), [Oh My Pi](https://github.com/can1357/oh-my-pi), and [Gemini CLI](https://github.com/google-gemini/gemini-cli). Provider marks identify their respective services.
