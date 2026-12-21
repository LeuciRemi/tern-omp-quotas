# omp quotas for Tern

A [Tern](https://stencil.so/tern) plugin that shows your coding agent usage limits in the widget bar, as reported by [omp](https://omp.sh) (`omp usage`): Claude, Codex, GitHub Copilot and any other provider omp tracks.

<img src="docs/card.png" alt="The quotas card: one colored section per provider with each usage window, its meter, reset time and pace" width="340">

- **Bar widget**: the share used of each window you chose, per provider (`Claude 23 % · 5 % · Copilot 21 %`). It takes Tern's warning tone from 75 % used and its error tone from 90 %, and shows `⚠` after a provider with an account problem.
- **Card**: hover or click the widget for one section per provider, in its color, with its plan. Each window shows its share used with a meter, when it resets and its pace: how fast you use it compared with the time elapsed, and when it would run out if that happens before the reset.
- **Eyes**: the eye on a provider's heading hides it from the bar; the eye on a window hides only that window (for example Claude's Fable weekly window). Hidden providers and windows stay in the card. The choice is kept per machine.
- **Account problems**: expired or disabled accounts, accounts without usage data and reached limits are listed under their provider.
- **Remote hosts**: usage is read on the host of the session you are looking at, so an SSH-attached host shows its own omp accounts.

The plugin is read-only: it only runs `omp usage --json --redact`, which hides account emails and ids.

## Requirements

- Tern with plugin support (developed and tested with Tern 1.0.1).
- omp on every machine whose usage you want to see, logged in to your providers. The plugin looks for `omp` on the `PATH`, then in `~/.local/bin`, `~/.bun/bin`, `~/.local/share/tern/omp/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.

## Install

Run this in a Tern pane:

```sh
tern plugin install github.com/LeuciRemi/tern-omp-quotas
```

Then add the **omp quotas** widget to the bar: command palette › **Edit widgets…**. The widget places itself at the right end of the bar.

For a remote host attached to your Tern window, also install the plugin in a pane on that host: its host half runs `omp` there.

## Use

- The usage refreshes every 5 minutes, when you switch to a session on another host, with the card's **Refresh** button and with **Quotas: refresh** in the command palette.
- Click an eye in the card to hide or show a provider or a window in the bar.

## Customize

Provider colors and the card layout live in `quotas.css`. Each card row has a `data-id`: `eye:<provider>` for a provider heading, then `<provider>:w<n>` for a window, `:r<n>` its reset, `:p<n>` its pace, `:a<n>` an account and `:f<n>` a warning. For example, to color a provider omp reports as `opencode-go`:

```css
.wgc[data-widget='quotas/quotas'] .wgc-plugin-row[data-id='eye:opencode-go'],
.wgc[data-widget='quotas/quotas'] .wgc-plugin-row[data-id^='opencode-go:'] {
	--q: #c678dd;
}
```

## Languages

The plugin follows Tern's language: English and French (`locales/`).

## License

[MIT](LICENSE)
