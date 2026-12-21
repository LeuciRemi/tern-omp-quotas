--!strict
-- quotas, host half: answers the window half's `{op = "usage"}` by running
-- `omp usage --json --redact` on THIS machine (the host the panes run on) and
-- replying with the raw output; the window half parses and formats it. One
-- code path serves the local machine and a remote one. Read-only.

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

-- Whether a run is pending; a second request while one runs shares its answer.
local waiting: { HostMessage } = {}
local running = false

local function answer_all(value: any)
	running = false
	local pending = waiting
	waiting = {}
	for _, msg in pending do
		msg:reply(value)
	end
end

local function start()
	running = true
	local last = "omp is not on this machine's PATH"
	for _, bin in BINARIES do
		if bin == "omp" or tern.fs.exists(bin) then
			local ok, err = pcall(function()
				tern.process.run({ bin, "usage", "--json", "--redact" }, { timeout_ms = TIMEOUT_MS }, function(result: ProcessResult, _)
					answer_all({ status = result.status, timed_out = result.timed_out, stdout = result.stdout })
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
