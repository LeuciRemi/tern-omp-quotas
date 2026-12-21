# omp quotas for Tern

A [Tern](https://stencil.so/tern) plugin that shows your coding agent usage limits in the widget bar, as reported by [omp](https://omp.sh) (`omp usage`): Claude, Codex, GitHub Copilot and any other provider omp tracks.

<img src="docs/card.png" alt="The quotas card: tabs over the providers, then one colored section per provider with its plan, its saved resets and each usage window with its meter and reset time" width="340">

- **Bar widget**: the share used of each window you chose, per provider (`Claude 23 % · 5 % · Copilot 21 %`). It takes Tern's warning tone from 75 % used, or earlier when a window runs ahead of its pace, and its error tone from 90 %. It shows `⚠` after a provider with an account problem, and fades when its numbers are more than 15 minutes old.
- **Card**: hover or click the widget for tabs (All, then one per provider, the last ones under More when they don't fit) over one section per provider, in its color, with its plan. Each window shows its share used with a meter and when it resets. When a window is used faster than its time runs out, a pace line says how fast and when it would run dry (`1.4× pace · empty in ~3 d 20 h`). The footer says when the numbers were read, in the warning tone once they are stale.
- **Saved resets**: resets omp reports as banked (Codex's saved resets, Claude's Fable reset) are counted under their provider with the date the first one expires.
- **Eyes**: the eye on a provider's heading hides it from the bar; the eye on a window hides only that window (for example Claude's Fable weekly window). Hidden providers and windows stay in the card. The choice is kept per machine.
- **Account problems**: expired or disabled accounts, accounts without usage data and reached limits are listed under their provider. So are numbers omp could not refresh for more than 15 minutes: it keeps serving a provider's last report when the provider stops answering.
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

Provider names and colors cover Claude, Copilot, Codex, OpenAI, Gemini, Antigravity, Cursor, Grok, Kimi, MiniMax, Qwen, Z.ai, OpenCode Go, Muse, Devin, Factory and Synthetic. The omp pass, Kimi Global, Google AI Ultra, Kiro, ClinePass, Command Code, Charm Hyper, Umans, Venice and Ollama show under their name in a neutral color, and any other provider under its omp id.

Colors and the card layout live in `quotas.css`. Each card row has a `data-id`: `eye:<provider>` for a provider heading, then `<provider>:w<n>` for a window, `:r<n>` its reset, `:p<n>` its pace, `:s<n>` its saved resets, `:a<n>` an account and `:f<n>` a warning; the tabs row is `tabs`. For example, to give a provider another color:

```css
.wgc[data-widget='quotas/quotas'] .wgc-plugin-row:is([data-id='eye:opencode-go'], [data-id^='opencode-go:']) {
	--q: #c678dd;
}
```

## Languages

The plugin follows Tern's language: English and French (`locales/`).

## License

[MIT](LICENSE)
