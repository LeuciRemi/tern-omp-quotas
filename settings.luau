--!strict
-- The display choices kept on one machine in `tern.kv`: "hidden", the list of
-- what the bar leaves out (provider ids and window keys), and "tab", the card's
-- selected tab. Both halves use this: the window half for its own machine, the
-- host half for windows that show this machine from another one.

export type Settings = { hidden: { [string]: boolean }, tab: string? }
-- One choice: `id` hidden or not, or the selected tab.
export type Edit = { id: string?, hidden: boolean?, tab: string? }

local settings = {}

function settings.read(): Settings
	local hidden: { [string]: boolean } = {}
	local stored = tern.kv.get("hidden")
	if type(stored) == "table" then
		for _, id in stored do
			if type(id) == "string" then
				hidden[id] = true
			end
		end
	end
	local tab = tern.kv.get("tab")
	return { hidden = hidden, tab = if type(tab) == "string" then tab else nil }
end

-- `s` with `edit` made, stored nowhere.
function settings.with(s: Settings, edit: Edit): Settings
	local hidden = table.clone(s.hidden)
	if edit.id then
		hidden[edit.id] = if edit.hidden then true else nil
	end
	return { hidden = hidden, tab = edit.tab or s.tab }
end

-- Makes `edit` on this machine; returns all its choices.
function settings.save(edit: Edit): Settings
	local s = settings.with(settings.read(), edit)
	if edit.id then
		local list: { string } = {}
		for id in s.hidden do
			table.insert(list, id)
		end
		table.sort(list)
		tern.kv.set("hidden", if #list > 0 then list else nil)
	end
	if edit.tab then
		tern.kv.set("tab", edit.tab)
	end
	return s
end

return settings
