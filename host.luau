--!strict
-- quotas, host half: answers the window half's `{op = "usage"}` by running
-- `omp usage --json --redact` on THIS machine (the host the panes run on) and
-- replying with the raw output; the window half parses and formats it. One
-- code path serves the local machine and a remote one. The answer carries this
-- machine's display choices too, and `{op = "set", edit}` changes one, so that
-- a window showing this machine from another one follows them. Read-only
-- towards omp.

local settings = require("./settings")

local HOME = tern.getenv("HOME") or ""
-- `omp` by name first, then where it usually lives: a daemon started by
-- systemd or launchd often has a short PATH.
local BINARIES = {
	"omp",
	HOME .. "/.local/bin/omp",
	HOME .. "/.bun/bin/omp",
	HOME .. "/.local/share/tern/omp/bin/omp",
	"/opt/homebrew/bin/omp",
	"/usr/local/bin/omp",
}
local TIMEOUT_MS = 30 * 1000
-- The window half shows the reason on a card row, which holds 200 characters.
local MAX_REASON = 120

-- Whether a run is pending; a second request while one runs shares its answer.
local waiting: { HostMessage } = {}
local running = false

local function answer_all(value: any)
	running = false
	value.settings = settings.read()
	local pending = waiting
	waiting = {}
	for _, msg in pending do
		msg:reply(value)
	end
end

-- Why omp failed, from its stderr: the first "error: …" or "TypeError: …" line
-- (its usage help or a stack follows it), else the last line. Nil when it said
-- nothing.
local function reason(stderr: string): string?
	local why: string? = nil
	for raw in string.gmatch(stderr, "[^\r\n]+") do
		local plain = string.gsub(raw, "\27%[[%d;]*m", "")
		local line = string.match(plain, "^%s*(.-)%s*$") :: string
		if line ~= "" then
			why = line
			if string.find(string.lower(line), "^%a*error:") then
				break
			end
		end
	end
	if why and #why > MAX_REASON then
		-- Cut before a character, not inside its UTF-8 bytes.
		local cut = MAX_REASON
		while cut > 0 and bit32.band(string.byte(why, cut + 1), 0xC0) == 0x80 do
			cut -= 1
		end
		why = string.sub(why, 1, cut) .. "…"
	end
	return why
end

local function start()
	running = true
	local last = "omp is not on this machine's PATH"
	for _, bin in BINARIES do
		if bin == "omp" or tern.fs.exists(bin) then
			local ok, err = pcall(function()
				tern.process.run({ bin, "usage", "--json", "--redact" }, { timeout_ms = TIMEOUT_MS }, function(result: ProcessResult, _)
					answer_all({
						status = result.status,
						timed_out = result.timed_out,
						stdout = result.stdout,
						why = if result.status ~= 0 then reason(result.stderr) else nil,
					})
				end)
			end)
			if ok then
				return
			end
			last = tostring(err)
		end
	end
	answer_all({ error = last })
end

tern.on("message", function(ev: HostMessage, _cx: EffectCx): any
	local request = ev.data
	if type(request) == "table" and request.op == "set" then
		return { settings = settings.save(request.edit) }
	end
	if type(request) ~= "table" or request.op ~= "usage" then
		return { error = "unknown request" }
	end
	table.insert(waiting, ev)
	if not running then
		start()
	end
	-- nil: the answer comes later, with `ev:reply`.
	return nil
end)
