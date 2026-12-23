--!strict
-- quotas, window half: the "Quotas omp" widget. It asks the host half of the
-- CURRENT host (`cx.hosts:send`, the same path for the local machine and a
-- remote one) to run `omp usage --json --redact`, every 5 minutes, on a host
-- switch and on demand, then shows per provider the share used of each window
-- the bar shows (tone: warn from 75 %, error from 90 %). The hover card has
-- one section per provider, tinted by quotas.css through the row ids
-- (`<provider>:w<n>` window, `:r<n>` reset, `:p<n>` pace, `:a<n>` account,
-- `:f<n>` flag): its plan as a pill, every window with its share used, a
-- meter, its reset time and its pace (usage against elapsed time, and whether
-- the window runs out before it resets), disabled and expired accounts
-- flagged, and an eye button per provider and per window that hides or shows it in
-- the bar (it stays in the card). These choices and the card's selected tab are
-- those of the host shown (settings.luau): a remote host sends its own with its
-- usage, and a change made here is saved there.
-- Read-only: nothing is written to omp.

local settings = require("./settings")

local t = tern.i18n.t
local POLL_MS = 5 * 60 * 1000
-- A host half has this long to answer before the host counts as unavailable.
local ASK_TIMEOUT_MS = 45 * 1000
-- Switching back to a host re-polls it when its data is older than this.
local STALE_SECS = 60
-- A host half may not be ready right after a (re)load: retry a few times soon.
local RETRIES, RETRY_MS = 3, 10 * 1000
local WARN, BAD = 0.75, 0.90
-- A card keeps its first 32 rows; pace rows go first when there are more.
local MAX_ROWS = 32
-- Pace is noise until this share of the window has elapsed.
local MIN_ELAPSED = 0.05
-- Numbers older than this read as stale: the bar greys, the card says how old;
-- for one provider's numbers alone, a warning under it says so.
local STALE_WARN_SECS = 15 * 60
-- A tabs row holds 6 buttons: "All" and 5 providers, or 4 and "More".
local MAX_TABS = 6

-- The providers omp reports, in the card's order, with their display names;
-- any other provider follows, under its id. quotas.css colors them by id.
local PROVIDERS: { { id: string, label: string } } = {
	{ id = "anthropic", label = "Claude" },
	{ id = "github-copilot", label = "Copilot" },
	{ id = "openai-codex", label = "Codex" },
	{ id = "openai", label = "OpenAI" },
	{ id = "google-gemini-cli", label = "Gemini" },
	{ id = "google-antigravity", label = "Antigravity" },
	{ id = "cursor", label = "Cursor" },
	{ id = "xai", label = "Grok" },
	{ id = "xai-oauth", label = "Grok" },
	{ id = "kimi-code", label = "Kimi" },
	{ id = "kimi-code-global", label = "Kimi Global" },
	{ id = "minimax-code", label = "MiniMax" },
	{ id = "alibaba-token-plan", label = "Qwen" },
	{ id = "zai", label = "Z.ai" },
	{ id = "zai-coding-plan", label = "Z.ai Coding" },
	{ id = "opencode-go", label = "OpenCode Go" },
	{ id = "muse-code", label = "Muse" },
	{ id = "devin", label = "Devin" },
	{ id = "factory-droid", label = "Factory" },
	{ id = "synthetic", label = "Synthetic" },
	{ id = "stencil", label = "omp pass" },
	{ id = "google-ai-ultra", label = "Google AI Ultra" },
	{ id = "kiro", label = "Kiro" },
	{ id = "cline-pass", label = "ClinePass" },
	{ id = "commandcode", label = "Command Code" },
	{ id = "charm-hyper", label = "Charm Hyper" },
	{ id = "umans", label = "Umans" },
	{ id = "venice", label = "Venice" },
	{ id = "ollama", label = "Ollama" },
	{ id = "ollama-cloud", label = "Ollama Cloud" },
}
local LABELS: { [string]: string } = {}
local RANK: { [string]: number } = {}
for i, p in PROVIDERS do
	LABELS[p.id] = p.label
	RANK[p.id] = i
end

type Window = {
	label: string,
	id: string,
	used: number,
	amount: string?,
	resets: number?, -- ms
	duration: number?, -- ms
}
type Account = { name: string, plan: string?, windows: { Window } }
type Flag = { text: string, tone: string }
type Provider = {
	id: string,
	label: string,
	accounts: { Account },
	flags: { Flag },
	metered: boolean, -- whether any of its accounts has a window
	saved: number, -- saved resets not spent yet, across its accounts
	saved_expires: number?, -- when the first of them expires (unix secs)
}

-- What one host answered. `unavailable` means no quotas host half answered
-- there (plugin not installed, host gone): no stale data is kept then.
type HostData = {
	providers: { Provider },
	fetched: number?,
	problem: string?,
	unavailable: boolean,
	loading: boolean,
	retries: number, -- quick retries left after an unanswered request
	retrying: boolean, -- a quick retry is due: still starting up, not unavailable
	settings: settings.Settings?, -- its display choices; nil from a host half before 0.4.0
	saving: number, -- changes to them it has not confirmed yet
}
type HostRef = { id: number, name: string, kind: string }

-- Per host id; and the host the window shows now.
local data: { [number]: HostData } = {}
local current: HostRef? = nil
local tick: TimerHandle? = nil
-- Card rows of eye buttons are `EYE .. <provider id>`.
local EYE = "eye:"
-- The hide key of each window row the card last showed, by row id; a window's
-- eye button reports only its row.
local window_rows: { [string]: string } = {}

-- A window's hide key, the same for every account of the provider and across
-- refreshes: "anthropic/7d/Claude 7 Day (Fable)". Never a provider id (has "/").
local function window_key(p: Provider, w: Window): string
	return p.id .. "/" .. w.id .. "/" .. w.label
end

local function data_for(id: number): HostData
	local d = data[id]
	if d == nil then
		d = {
			providers = {},
			fetched = nil,
			problem = nil,
			unavailable = false,
			loading = false,
			retries = RETRIES,
			retrying = false,
			settings = nil,
			saving = 0,
		}
		data[id] = d
	end
	return d
end

-- The display choices `host` shows with: its own. This machine's are read from
-- the store, which its other windows and remote ones change too; they also
-- serve a remote host whose host half does not send any.
local function settings_of(host: HostRef, d: HostData): settings.Settings
	return if host.kind ~= "local" and d.settings then d.settings else settings.read()
end

local function label_of(id: string): string
	return LABELS[id] or id
end

local function tone_of(fraction: number): string?
	if fraction >= BAD then
		return "error"
	elseif fraction >= WARN then
		return "warn"
	end
	return nil
end

local function pct(fraction: number): string
	return tern.i18n.number(fraction, { percent = true, decimals = 0 })
end

-- A duration ahead: "12 min", "4 h 33", "3 d 20 h". `tern.i18n.ago` only
-- describes the past, so the future gets its own keys.
local function span(secs: number): string
	if secs < 3600 then
		return t("span.min", { count = math.max(1, secs // 60) })
	elseif secs < 86400 then
		return t("span.hm", { h = secs // 3600, m = string.format("%02d", (secs % 3600) // 60) })
	end
	return t("span.dh", { d = secs // 86400, h = (secs % 86400) // 3600 })
end

-- "resets in 4 h 33 · 22:32", "resets in 6 d 10 h · Mon 28 05:00".
local function reset_text(ms: number?): string
	if ms == nil then
		return t("reset.unknown")
	end
	local at = ms // 1000
	local secs = at - os.time()
	if secs <= 0 then
		return t("reset.done")
	end
	local when = os.date("%H:%M", at) :: string
	if secs >= 86400 then
		when = t("reset.date", { wd = t("weekday." .. os.date("%w", at)), day = os.date("%d", at), time = when })
	end
	return t("reset.at", { rel = span(secs), when = when })
end

-- A day of the year in the locale's own order: "3 Jan", "03/01".
local function day_text(at: number): string
	return t("date.day", {
		d = tostring(tonumber(os.date("%d", at))),
		dd = os.date("%d", at),
		mm = os.date("%m", at),
		month = t("month." .. os.date("%m", at)),
	})
end

-- A UTC date and time as unix seconds. Tern's `os.time` reads its fields as
-- local time, so this counts the days itself (years starting in March); month 0
-- is the previous December.
local function utc_time(y: number, mo: number, d: number, h: number, mi: number, s: number): number
	if mo <= 2 then
		y -= 1
		mo += 12
	end
	local days = 365 * y + y // 4 - y // 100 + y // 400 + (153 * (mo - 3) + 2) // 5 + d - 719469
	return days * 86400 + h * 3600 + mi * 60 + s
end

-- The window's length in seconds: omp's `durationMs`, else for a monthly
-- window the calendar month (UTC) before its reset.
local function length_of(w: Window): number?
	if w.duration then
		return w.duration // 1000
	end
	if w.id == "monthly" and w.resets then
		local at = w.resets // 1000
		local d = os.date("!*t", at) :: any
		return at - utc_time(d.year, d.month - 1, d.day, d.hour, d.min, d.sec)
	end
	return nil
end

-- "1.4× pace · empty in ~3 d 20 h": usage against the elapsed share of the
-- window, only when it runs ahead (above 1×, so the window runs out before it
-- resets). Nil otherwise, and when it means nothing (unknown length or reset,
-- window spent or barely started).
local function pace_of(w: Window): string?
	local length = length_of(w)
	if length == nil or w.resets == nil or w.used <= 0 or w.used >= 1 then
		return nil
	end
	local left = (w.resets :: number) // 1000 - os.time()
	local elapsed = length - left
	if left <= 0 or elapsed < length * MIN_ELAPSED then
		return nil
	end
	local empty = (1 - w.used) * elapsed / w.used
	if empty >= left then
		return nil
	end
	local pace = tern.i18n.number(w.used * length / elapsed, { decimals = 1 })
	return t("pace.empty", { pace = pace, span = span(empty) })
end

-- A UTC ISO 8601 time ("2026-12-26T06:29:18.36Z") as unix seconds, or nil.
local function iso_time(s: any): number?
	if type(s) ~= "string" then
		return nil
	end
	local y, mo, d, h, mi, sec = string.match(s, "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	if y == nil then
		return nil
	end
	local function n(digits: any): number
		return tonumber(digits) :: number
	end
	return utc_time(n(y), n(mo), n(d), n(h), n(mi), n(sec))
end

-- The credit statuses omp's `availableCount` counts: a reset that can't be
-- spent right now ("unavailable", "paused") is still in the bank.
local BANKED: { [string]: boolean } = { available = true, unavailable = true, paused = true }

-- Adds the saved resets of `report` (`resetCredits`: Codex's banked resets,
-- Claude's Fable reset) to `p`: how many, and when the first one expires.
local function add_saved(p: Provider, report: any)
	local rc = report.resetCredits
	if type(rc) ~= "table" then
		return
	end
	p.saved += tonumber(rc.availableCount) or 0
	for _, c in (if type(rc.credits) == "table" then rc.credits else {}) do
		if type(c) == "table" and BANKED[c.status] then
			local at = iso_time(c.expiresAt)
			if at and (p.saved_expires == nil or at < (p.saved_expires :: number)) then
				p.saved_expires = at
			end
		end
	end
end

-- "Weekly window", "Weekly window · Fable" for a limit labelled "… (Fable)".
local function window_name(w: Window): string
	local name = t("wname." .. w.id, { default = w.label })
	local qualifier = string.match(w.label, "%((.-)%)")
	if qualifier then
		name = t("wname.qualified", { name = name, q = qualifier })
	end
	return name
end

-- "plus" -> "Plus"; omp reports plans in their provider's case.
local function plan_label(plan: string?): string?
	if plan == nil or plan == "" then
		return nil
	end
	return string.upper(string.sub(plan, 1, 1)) .. string.sub(plan, 2)
end

local function find(list: { Provider }, id: string): Provider
	for _, p in list do
		if p.id == id then
			return p
		end
	end
	local p: Provider = { id = id, label = label_of(id), accounts = {}, flags = {}, metered = false, saved = 0, saved_expires = nil }
	table.insert(list, p)
	return p
end

local function windows_of(report: any): { Window }
	local out: { Window } = {}
	for _, limit in (if type(report.limits) == "table" then report.limits else {}) do
		local amount = limit.amount
		if type(amount) == "table" then
			local fraction = tonumber(amount.usedFraction)
			if fraction == nil and tonumber(amount.used) and tonumber(amount.limit) and (amount.limit :: number) > 0 then
				fraction = (amount.used :: number) / (amount.limit :: number)
			end
			if fraction then
				local unit = if type(amount.unit) == "string" then amount.unit else ""
				local detail: string? = nil
				if unit ~= "percent" and tonumber(amount.used) and tonumber(amount.limit) then
					detail = t("card.amount", {
						used = tern.i18n.number(amount.used :: number, { decimals = 0 }),
						limit = tern.i18n.number(amount.limit :: number, { decimals = 0 }),
						unit = t("unit." .. unit, { default = unit }),
					})
				end
				local window = if type(limit.window) == "table" then limit.window else {}
				table.insert(out, {
					label = if type(limit.label) == "string" then limit.label else "?",
					id = if type(window.id) == "string" then window.id else "",
					used = fraction,
					amount = detail,
					resets = tonumber(window.resetsAt),
					duration = tonumber(window.durationMs),
				})
			end
		end
	end
	return out
end

-- The providers `omp usage --json` describes, ordered, or nil when the
-- output isn't that report.
local function parse(stdout: string): { Provider }?
	local ok, data = pcall(tern.json.decode, stdout)
	if not ok or type(data) ~= "table" or type(data.reports) ~= "table" then
		return nil
	end
	local list: { Provider } = {}
	for _, report in data.reports do
		if type(report) == "table" and type(report.provider) == "string" then
			local p = find(list, report.provider)
			local meta = if type(report.metadata) == "table" then report.metadata else {}
			local n = #p.accounts + 1
			local name = if type(meta.email) == "string" then meta.email else t("card.account", { n = n })
			local plan = meta.planType or meta.subscriptionPlan or meta.plan
			local account: Account = {
				name = name,
				plan = plan_label(if type(plan) == "string" then plan else nil),
				windows = windows_of(report),
			}
			table.insert(p.accounts, account)
			p.metered = p.metered or #account.windows > 0
			if meta.limitReached == true then
				table.insert(p.flags, { text = t("flag.limit"), tone = "error" })
			end
			-- When a provider stops answering, omp keeps serving its last good
			-- report, for up to a day.
			local generated, fetched = tonumber(data.generatedAt), tonumber(report.fetchedAt)
			local age = if generated and fetched then (generated - fetched) // 1000 else 0
			if age > STALE_WARN_SECS then
				local at = os.time() - age
				local since = day_text(at) .. " " .. os.date("%H:%M", at)
				table.insert(p.flags, { text = t("flag.old", { date = since }), tone = "warn" })
			end
			add_saved(p, report)
		end
	end
	for _, c in (if type(data.disabledCredentials) == "table" then data.disabledCredentials else {}) do
		if type(c) == "table" and type(c.provider) == "string" then
			local cause = string.lower(tostring(c.cause or ""))
			local expired = string.find(cause, "expired", 1, true) or string.find(cause, "refresh", 1, true)
			local text = t(if expired then "flag.expired" else "flag.disabled")
			if tonumber(c.disabledAtMs) then
				text ..= " " .. t("flag.since", { date = day_text((c.disabledAtMs :: number) // 1000) })
			end
			table.insert(find(list, c.provider).flags, { text = text, tone = "error" })
		end
	end
	for _, c in (if type(data.accountsWithoutUsage) == "table" then data.accountsWithoutUsage else {}) do
		if type(c) == "table" and type(c.provider) == "string" then
			local text = if c.usageAuthRejected
				then t("flag.nousage_code", { code = tostring(c.usageAuthRejected) })
				else t("flag.nousage")
			table.insert(find(list, c.provider).flags, { text = text, tone = "warn" })
		end
	end
	table.sort(list, function(a: Provider, b: Provider)
		local ra, rb = RANK[a.id] or 1000, RANK[b.id] or 1000
		if ra ~= rb then
			return ra < rb
		end
		return a.id < b.id
	end)
	return list
end

-- The windows of `p` the bar shows, in the card's order.
local function shown_windows(p: Provider, hidden: { [string]: boolean }): { Window }
	local out: { Window } = {}
	if hidden[p.id] then
		return out
	end
	for _, a in p.accounts do
		for _, w in a.windows do
			if not hidden[window_key(p, w)] then
				table.insert(out, w)
			end
		end
	end
	return out
end

-- "Claude 21 % · 5 %": the share used of each window shown. With none, nil, or
-- "Claude ⚠" when an account of a provider not hidden has stopped working.
local function summary(p: Provider, windows: { Window }, hidden: { [string]: boolean }): string?
	if #windows == 0 then
		if not hidden[p.id] then
			for _, f in p.flags do
				if f.tone == "error" then
					return p.label .. " ⚠"
				end
			end
		end
		return nil
	end
	local parts: { string } = {}
	for _, w in windows do
		table.insert(parts, pct(w.used))
	end
	local text = t("segment.provider", { label = p.label, percent = table.concat(parts, " · ") })
	if #p.flags > 0 then
		text ..= " ⚠"
	end
	return text
end

-- Records the host half's answer for host `id`.
local function receive(d: HostData, answer: any, err: any)
	d.loading = false
	if err or type(answer) ~= "table" then
		-- No host half there, or it did not answer: show that, not stale data.
		d.unavailable = true
		d.retrying = d.retries > 0
		d.providers = {}
		d.fetched = nil
		d.problem = nil
		return
	end
	d.unavailable = false
	d.retrying = false
	d.retries = RETRIES
	-- While a change is on its way, this answer may predate it.
	if d.saving == 0 then
		d.settings = answer.settings
	end
	if answer.error then
		d.problem = t("problem.missing", { why = tostring(answer.error) })
	elseif answer.timed_out then
		d.problem = t("problem.timeout")
	elseif answer.status ~= 0 then
		local code = tonumber(answer.status) or -1
		-- A host half before 0.3.1 sends no reason.
		d.problem = if type(answer.why) == "string"
			then t("problem.failed_why", { code = code, why = answer.why })
			else t("problem.failed", { code = code })
	else
		local list = if type(answer.stdout) == "string" then parse(answer.stdout) else nil
		if list then
			d.providers = list
			d.fetched = os.time()
			d.problem = nil
		else
			d.problem = t("problem.format")
		end
	end
end

-- Prepares the widget again after what it shows changed.
local update: () -> ()

-- Asks the current host for its usage; one request per host at a time.
local poll: (cx: WindowCx) -> ()
function poll(cx: WindowCx)
	local host = cx.hosts:current()
	current = { id = host.id, name = host.name, kind = host.kind }
	local d = data_for(host.id)
	if d.loading then
		return
	end
	d.loading = true
	update()
	local function settle(answer: any, err: any)
		receive(d, answer, err)
		update()
		if d.retrying then
			d.retries -= 1
			tern.timer(RETRY_MS, function(cx2: WindowCx?)
				-- Only while that host is still the one shown.
				if cx2 and current and current.id == host.id then
					poll(cx2)
				end
			end)
		end
	end
	local ok, awaitable = pcall(function()
		return cx.hosts:send(host.id, { op = "usage" }, { timeout_ms = ASK_TIMEOUT_MS })
	end)
	if not ok then
		settle(nil, awaitable)
		return
	end
	awaitable:next(function(answer: any, err: any, _cx: WindowCx?)
		settle(answer, err)
	end)
end

-- Makes `edit` to the display choices of the host shown. A remote host's show
-- at once and are saved there; if it can't, its real ones are fetched again.
local function change(cx: WindowCx, edit: settings.Edit)
	local host = current
	if host == nil then
		return
	end
	local d = data_for(host.id)
	if host.kind == "local" or d.settings == nil then
		settings.save(edit)
		update()
		return
	end
	d.settings = settings.with(d.settings, edit)
	d.saving += 1
	update()
	local function settle(answer: any, cx2: WindowCx?)
		d.saving -= 1
		if type(answer) == "table" and answer.settings then
			-- Only the last answer holds every change made meanwhile.
			if d.saving == 0 then
				d.settings = answer.settings
				update()
			end
		elseif cx2 then
			cx2:toast("error", "Quotas", t("toast.not_saved", { host = host.name }))
			poll(cx2)
		end
	end
	local ok, awaitable = pcall(function()
		return cx.hosts:send(host.id, { op = "set", edit = edit })
	end)
	if not ok then
		settle(nil, cx)
		return
	end
	awaitable:next(function(answer: any, _err: any, cx2: WindowCx?)
		settle(answer, cx2)
	end)
end

local function schedule()
	if tick then
		return
	end
	tick = tern.timer(POLL_MS, function(cx: WindowCx?)
		tick = nil
		if cx then
			poll(cx)
		end
		schedule()
	end)
end

local function register()
	tern.command({
		id = "refresh",
		title = t("command.refresh"),
		icon = "gauge",
		run = function(cx: WindowCx)
			poll(cx)
			cx:toast("info", "Quotas", t("toast.refreshing"))
		end,
	})
end
register()

-- A plugin reload does not emit window_start: poll shortly after load, from a
-- timer (it hands the callback a window context).
tern.timer(200, function(cx: WindowCx?)
	if cx then
		poll(cx)
	end
end)
schedule()

tern.on("unload", function(_cx: WindowCx)
	if tick then
		tick:cancel()
		tick = nil
	end
end)

-- Whether the numbers of `d` are too old to trust at a glance.
local function stale(d: HostData): boolean
	return d.fetched ~= nil and os.time() - (d.fetched :: number) > STALE_WARN_SECS
end

-- The tabs row over the card's providers, and the providers the `stored` tab
-- shows. Tabs appear from two providers: "All", then one per provider while
-- they fit, the last tab "More" gathering the rest.
local function tabs_of(providers: { Provider }, stored: string?): (WidgetCardRow?, { Provider })
	if #providers < 2 then
		return nil, providers
	end
	local direct = if #providers <= MAX_TABS - 1 then #providers else MAX_TABS - 2
	local known: { [string]: boolean } = { all = true, more = #providers > direct }
	for i = 1, direct do
		known[providers[i].id] = true
	end
	-- The card's tab: "all", a provider id, or "more" for the providers past the
	-- tabs that fit. A stored tab these providers lack shows "all" but is kept:
	-- a later answer may have it.
	local tab = if stored and known[stored] then stored else "all"
	local actions: { WidgetCardButton } = { { id = "all", label = t("card.tab_all"), selected = tab == "all" } }
	local shown: { Provider } = {}
	for i, p in providers do
		if i <= direct then
			table.insert(actions, { id = p.id, label = p.label, selected = tab == p.id })
		end
		if tab == "all" or tab == p.id or (tab == "more" and i > direct) then
			table.insert(shown, p)
		end
	end
	if #providers > direct then
		table.insert(actions, { id = "more", label = t("card.tab_more"), selected = tab == "more" })
	end
	return { id = "tabs", tabs = true, actions = actions }, shown
end

-- The card of host data `d`: tabs over the providers, one section per
-- provider shown (heading with the plan and the eye, its saved resets, then
-- per window its share used, its reset and its pace when it runs ahead), then
-- a footer with the freshness and the refresh button, always kept.
local function card(d: HostData, host: HostRef, choices: settings.Settings): { WidgetCardRow }
	local hidden = choices.hidden
	local rows: { WidgetCardRow } = {}
	if host.kind ~= "local" then
		table.insert(rows, { heading = true, text = t("card.host", { host = host.name }) })
	end
	local tabs, providers = tabs_of(d.providers, choices.tab)
	if tabs then
		table.insert(rows, tabs)
	end
	for _, p in providers do
		local shown = not hidden[p.id]
		local plan = if #p.accounts > 0 then p.accounts[1].plan else nil
		local label = if p.metered then plan else t("card.nodata")
		if not shown then
			label = if label then label .. " · " .. t("card.hidden") else t("card.hidden")
		end
		-- The eye is pressed while the provider shows in the bar.
		table.insert(rows, {
			heading = true,
			id = EYE .. p.id,
			text = p.label,
			label = label,
			actions = { { id = "toggle", label = "👁", selected = shown } },
		})
		local n = 0
		local function add(kind: string, row: WidgetCardRow)
			n += 1
			row.id = p.id .. ":" .. kind .. n
			table.insert(rows, row)
		end
		if p.saved > 0 then
			local text = t(if p.saved == 1 then "saved.one" else "saved.other", { count = p.saved })
			if p.saved_expires then
				local date = day_text(p.saved_expires :: number)
				text ..= " · " .. t(if p.saved == 1 then "saved.expires_one" else "saved.expires_other", { date = date })
			end
			add("s", { text = "↺ " .. text, tone = "accent" })
		end
		for _, a in p.accounts do
			-- One account is the usual case: name it only among several.
			if #p.accounts > 1 then
				add("a", { text = a.name .. (if a.plan and a.plan ~= plan then " · " .. a.plan else ""), tone = "muted" })
			end
			if #a.windows == 0 then
				add("r", { text = t("card.no_window"), tone = "muted" })
			end
			local named: { [string]: number } = {}
			for _, w in a.windows do
				local name = window_name(w)
				named[name] = (named[name] or 0) + 1
			end
			for _, w in a.windows do
				local key = window_key(p, w)
				local name = window_name(w)
				-- The eye is pressed while the window shows in the bar.
				add("w", {
					-- Windows of one length (Copilot's monthly ones) go by omp's label.
					label = if named[name] > 1 then w.label else name,
					text = t("card.used", { percent = pct(w.used) }),
					tone = tone_of(w.used),
					meter = w.used,
					actions = { { id = "toggle", label = "👁", selected = not hidden[key] } },
				})
				window_rows[p.id .. ":w" .. n] = key
				local reset = reset_text(w.resets)
				if w.amount then
					reset = w.amount .. " · " .. reset
				end
				add("r", { text = reset, tone = "muted" })
				local pace = pace_of(w)
				if pace then
					add("p", { text = pace, tone = "warn" })
				end
			end
		end
		for _, f in p.flags do
			add("f", { text = "⚠ " .. f.text, tone = f.tone })
		end
	end
	local foot: { WidgetCardRow } = {}
	if d.problem then
		table.insert(foot, { heading = true, text = t("card.last_refresh") })
		table.insert(foot, { label = t("card.error"), text = d.problem, tone = "error" })
	end
	local footer = t("card.next")
	local old = stale(d)
	if old then
		footer = t("card.updated_ago", { ago = tern.i18n.ago(d.fetched :: number, { form = "prose" }) }) .. " · " .. footer
	elseif d.fetched and not d.problem then
		footer = t("card.updated", { time = os.date("%H:%M", d.fetched) }) .. " · " .. footer
	end
	table.insert(foot, {
		heading = d.problem == nil,
		id = "refresh",
		text = footer,
		tone = if old then "warn" else nil,
		actions = { { id = "refresh", label = t("card.refresh") } },
	})
	local room = MAX_ROWS - #foot
	if #rows > room then
		-- Pace is the first detail to give up: a card keeps only 32 rows.
		local kept: { WidgetCardRow } = {}
		for _, row in rows do
			if not (row.id and string.match(row.id, ":p%d+$")) then
				table.insert(kept, row)
			end
		end
		rows = kept
	end
	if #rows > room then
		local cut = #rows - room + 1
		for _ = 1, cut do
			table.remove(rows)
		end
		table.insert(rows, { text = t("card.cut", { count = cut }), tone = "muted" })
	end
	table.move(foot, 1, #foot, #rows + 1, rows)
	return rows
end

-- The widget as the bar shows it, card included; nil before the first poll.
local function build(): WidgetView?
	local host = current
	if host == nil then
		return nil
	end
	local d = data_for(host.id)
	local choices = settings_of(host, d)
	local hidden = choices.hidden
	window_rows = {}
	-- Until the first answer, and while quick retries run: the host
	-- half may still be starting.
	if d.retrying or (d.loading and d.fetched == nil and d.problem == nil and not d.unavailable) then
		return { text = t("widget.loading"), tone = "muted" }
	end
	if d.unavailable then
		return {
			text = t("widget.unavailable", { host = host.name }),
			tone = "warn",
			card = {
				{ heading = true, text = t("card.unavailable", { host = host.name }) },
				{ id = "refresh", text = t("card.unavailable_hint"), actions = { { id = "refresh", label = t("card.refresh") } } },
			},
		}
	end
	if #d.providers == 0 then
		if d.problem then
			return { text = t("segment.unknown"), tone = "warn", card = card(d, host, choices) }
		end
		return nil
	end
	-- The bar's tone is the worst of the windows it shows; a window
	-- running ahead of its pace warns before it reaches 75 %. Stale
	-- numbers grey it whatever they say.
	local parts: { string } = {}
	local tone: string? = nil
	for _, p in d.providers do
		local windows = shown_windows(p, hidden)
		local text = summary(p, windows, hidden)
		if text then
			table.insert(parts, text)
		end
		for _, w in windows do
			local wt = tone_of(w.used)
			if wt == nil and pace_of(w) then
				wt = "warn"
			end
			if wt == "error" or (wt == "warn" and tone == nil) then
				tone = wt
			end
		end
	end
	local text = table.concat(parts, " · ")
	if host.kind ~= "local" then
		text = host.name .. ": " .. text
	end
	return { text = text, tone = if stale(d) then "muted" else tone, card = card(d, host, choices) }
end

-- Tern gives `render` 4 ms, which building the card nears on a slow machine:
-- it is built here, in the 50 ms of an ordinary callback, and `render` hands
-- it over.
local view: WidgetView? = nil
function update()
	view = build()
	tern.chrome.refresh()
end

local function widget_spec(): WidgetSpec
	return {
		name = t("widget.name"),
		description = t("widget.description"),
		icon = "gauge",
		render = function(_pane: StatusPaneInfo?): WidgetView?
			return view
		end,
	}
end

tern.chrome.widget("quotas", widget_spec())

tern.on("locale", function(_ev: LocaleEvent, cx: WindowCx)
	register()
	tern.chrome.widget("quotas", widget_spec())
	-- Flags and error texts were formatted when the data arrived: fetch again.
	poll(cx)
	update()
end)

-- Showing another session may mean another host: switch to its data, and
-- fetch it when we have none or it is old.
tern.on("focus", function(_ev: FocusEvent, cx: WindowCx)
	local host = cx.hosts:current()
	if current and current.id == host.id then
		-- Its countdowns move on, and another window may have changed its choices.
		update()
		return
	end
	current = { id = host.id, name = host.name, kind = host.kind }
	local d = data_for(host.id)
	if d.fetched == nil or os.time() - d.fetched > STALE_SECS then
		poll(cx)
	end
	update()
end)

-- Hides `id` from the bar of the host shown, or shows it again.
local function toggle_hidden(cx: WindowCx, id: string)
	if current then
		local hidden = settings_of(current, data_for(current.id)).hidden
		change(cx, { id = id, hidden = not hidden[id] })
	end
end

tern.on("widget_action", function(ev: WidgetActionEvent, cx: WindowCx): boolean?
	if ev.row == "refresh" then
		poll(cx)
		return true
	end
	if ev.row == "tabs" then
		change(cx, { tab = ev.act })
		return true
	end
	if string.sub(ev.row, 1, #EYE) == EYE then
		toggle_hidden(cx, string.sub(ev.row, #EYE + 1))
		return true
	end
	local key = window_rows[ev.row]
	if key then
		toggle_hidden(cx, key)
		return true
	end
	return nil
end)
