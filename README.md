# omp quotas for Tern

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Made for Tern](https://img.shields.io/badge/made%20for-Tern-8a63d2.svg)](https://stencil.so/tern)

See how much of your coding agent limits is left, without leaving the terminal. This [Tern](https://stencil.so/tern) plugin puts the usage [omp](https://omp.sh) reports for Claude, Codex, GitHub Copilot and [other providers](#supported-providers) in the widget bar, with the details one hover away.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img src="docs/screenshot-light.png" width="720" alt="A Tern window. At the bottom right, the widget bar reads: Claude 34%, 58%, 12%, Copilot 21%, Codex 8%, 46%. Above it, the open card has tabs for each provider, then one section per provider with its plan and each usage window with its meter and reset time.">
</picture>

<sub>Screenshots use sample data.</sub>

## Features

- **At a glance**: the share used of each usage window, per provider, always visible in the bar.
- **Pace warnings**: when a window is being used up faster than its time runs out, the card says how fast and when it would run dry (`1.5× pace · empty in ~1 d 23 h`).
- **Saved resets**: resets you have banked (Codex's saved resets, Claude's Fable reset), with the date the first one expires.
- **Account problems**: expired or disabled accounts, reached limits, and numbers omp could not refresh.
- **Your choice of windows**: hide a provider or a single window from the bar; the card keeps showing it.
- **Remote hosts**: the widget follows the host of the session you are looking at, so an SSH-attached host shows its own accounts, with what you chose to show on that host.
- **English and French**, following Tern's language.

## Install

You need:

- Tern with plugin support (developed and tested with Tern 1.0.1);
- omp, logged in to your providers, on every machine whose usage you want to see.

1. In a Tern pane, run:

   ```sh
   tern plugin install github.com/LeuciRemi/tern-omp-quotas
   ```

2. Open the command palette, choose **Edit widgets…** and add **omp quotas** to the bar. It places itself at the right end.

For a remote host attached to your Tern window, also run the install command in a pane on that host: the plugin runs `omp` there.

To update, run the install command again with `--force`. To uninstall, run `tern plugin remove quotas`.

## Usage

### The bar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bar-dark.png">
  <img src="docs/bar-light.png" width="360" alt="The bar widget in four states, top to bottom: normal in grey, a window at 78% in amber, a window at 94% in red, and an account problem marked with a warning sign after Codex.">
</picture>

From top to bottom:

1. **Normal**: every window shown is below 75% and on pace.
2. **Warning**: a window is at 75% or more, or running ahead of its pace.
3. **Error**: a window is at 90% or more.
4. **`⚠` after a provider**: it has a problem, explained in the card.

The widget fades when its numbers are more than 15 minutes old.

### The card

Hover or click the widget to open the card. The selected tab and what you hide are kept on the machine whose usage is shown: change them from a window attached to a remote host, and they change on that host too. A change made elsewhere shows at the next refresh.

- The **tabs** show all providers or just one. Those that don't fit are under **More**.
- The **eye** next to a provider or a window shows or hides it in the bar.
- **Refresh** reads the usage again. The plugin also does so every 5 minutes, and **Quotas: refresh** in the command palette does the same.

## Supported providers

Any provider `omp usage` reports is shown. These have their own name and color:

> Claude, Copilot, Codex, OpenAI, Gemini, Antigravity, Cursor, Grok, Kimi, MiniMax, Qwen, Z.ai, OpenCode Go, Muse, Devin, Factory, Synthetic

These have their own name, in a neutral color:

> omp pass, Kimi Global, Google AI Ultra, Kiro, ClinePass, Command Code, Charm Hyper, Umans, Venice, Ollama

Any other provider appears under its omp id.

## Privacy

The plugin is read-only. The only command it runs is `omp usage --json --redact`, which masks account emails and ids. It makes no network request itself and sends your usage nowhere; omp queries the providers.

## Troubleshooting

| The widget or card says | What to do |
| --- | --- |
| Nothing: the widget is missing | Check that it is in the bar (**Edit widgets…**), that `omp usage` prints something in a pane, and that not every window is hidden. |
| `Quotas unavailable on <host>` | Install the plugin on that host, then refresh. |
| A remote host shows this machine's hidden windows | Update the plugin on that host to 0.4.0 or later. |
| `omp not found` | Install omp on that host. The plugin looks on the `PATH`, then in `~/.local/bin`, `~/.bun/bin`, `~/.local/share/tern/omp/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. |
| `Account expired (token)` | Log in to that provider again in omp. |
| `Not refreshed since …` | The provider stopped answering; omp keeps serving its last report. |

`tern plugin list` shows whether the plugin loaded and any error.

## Customize

Colors and the card layout live in [`quotas.css`](quotas.css). For example, to give a provider another color:

```css
.wgc[data-widget='quotas/quotas'] .wgc-plugin-row:is([data-id='eye:opencode-go'], [data-id^='opencode-go:']) {
	--q: #c678dd;
}
```

<details>
<summary>Row ids to target</summary>

Each card row has a `data-id`:

| `data-id` | Row |
| --- | --- |
| `tabs` | the tabs |
| `eye:<provider>` | a provider's heading |
| `<provider>:w<n>` | a window |
| `<provider>:r<n>` | its reset |
| `<provider>:p<n>` | its pace |
| `<provider>:s<n>` | saved resets |
| `<provider>:a<n>` | an account |
| `<provider>:f<n>` | a problem |
| `refresh` | the footer |

</details>

## Contributing

Bug reports, ideas and pull requests are welcome in the [issues](https://github.com/LeuciRemi/tern-omp-quotas/issues). For a wrong or missing number, attach the output of `omp usage --json --redact`, after checking that it holds nothing you want to keep private.

To work on the plugin, link a clone instead of installing a copy:

```sh
git clone https://github.com/LeuciRemi/tern-omp-quotas
tern plugin link ./tern-omp-quotas
tern plugin types ./tern-omp-quotas  # optional: types for luau-lsp
```

Tern watches a linked plugin and reloads it when a file changes. If the plugin is already installed, run `tern plugin remove quotas` before linking.

| File | Role |
| --- | --- |
| [`host.luau`](host.luau) | Runs `omp usage` on the session's host |
| [`window.luau`](window.luau) | Reads the report, renders the bar widget and the card |
| [`settings.luau`](settings.luau) | Stores what is hidden and the selected tab, for both halves |
| [`quotas.css`](quotas.css) | Provider colors and card layout |
| [`locales/`](locales) | Texts, one file per language |

- **Add a provider**: add its omp id and name to `PROVIDERS` in `window.luau`, and its color to `quotas.css`.
- **Add a language**: copy `locales/en.toml` to `locales/<language>.toml` and translate the values.

## License

[MIT](LICENSE)
