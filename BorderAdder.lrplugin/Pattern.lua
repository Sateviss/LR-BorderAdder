-- The caption pattern language, e.g. "{date:D MMM YYYY}[, {lens}]".
--
--     {field} or {field:format}   a value
--     [ ... ]                     dropped when a field directly inside it has no value; loses its
--                                 leading separator when nothing comes before it in the caption
--     \{ \} \[ \] \\              the character itself

local Pattern = {}

local ESCAPABLE = { ['{'] = true, ['}'] = true, ['['] = true, [']'] = true, ['\\'] = true }

-- The character escaped at this byte, or nil when no escape starts here.
local function escapedAt(text, index)
	local char = text:sub(index + 1, index + 1)
	return text:sub(index, index) == '\\' and ESCAPABLE[char] and char or nil
end

-- Counts characters rather than bytes, so positions match what the user sees in Cyrillic text.
local function position(text, index)
	local _, count = text:sub(1, index):gsub('[^\128-\191]', '')
	return count
end

local function unclosed(text, index, closing)
	return string.format('The "%s" at position %d has no "%s" after it.',
		text:sub(index, index), position(text, index), closing)
end

local function stray(text, index, opening)
	local char = text:sub(index, index)
	return string.format('The "%s" at position %d has no "%s" before it; type \\%s to show it as text.',
		char, position(text, index), opening, char)
end

-- Reads the field whose "{" is at start. Returns it and the index after its "}", or nil and a message.
local function parseField(text, start, fields)
	local body = {}
	local index = start + 1
	local char = text:sub(index, index)
	while char ~= '}' do
		if char == '' or char == '{' then
			return nil, unclosed(text, start, '}')
		end
		local escaped = escapedAt(text, index)
		body[#body + 1] = escaped or char
		index = index + (escaped and 2 or 1)
		char = text:sub(index, index)
	end

	local name, format = table.concat(body):match('^([^:]*):?(.*)$')
	local field = fields[name]
	if name == '' then
		return nil, string.format('The braces at position %d have no field name in them.', position(text, start))
	elseif not field then
		return nil, string.format('There is no field called "%s" (position %d).', name, position(text, start))
	elseif format ~= '' and not field.defaultFormat then
		return nil, string.format('The field "%s" at position %d does not take a format; remove ":%s".',
			name, position(text, start), format)
	end
	return { field = name, format = format ~= '' and format or field.defaultFormat }, index + 1
end

-- fields maps each allowed name to a table; the ones that take a format have a defaultFormat.
-- Returns the parsed pattern, or nil and a sentence about what is wrong with it.
function Pattern.parse(text, fields)
	local items = {}
	local open = {} -- the groups around the current one, outermost first
	local index = 1
	while index <= #text do
		local char = text:sub(index, index)
		local escaped = escapedAt(text, index)
		if escaped then
			items[#items + 1] = escaped
			index = index + 2
		elseif char == '{' then
			local field, nextOrMessage = parseField(text, index, fields)
			if not field then
				return nil, nextOrMessage
			end
			items[#items + 1] = field
			index = nextOrMessage
		elseif char == '}' then
			return nil, stray(text, index, '{')
		elseif char == '[' then
			open[#open + 1] = { items = items, start = index }
			items = {}
			index = index + 1
		elseif char == ']' then
			local outer = table.remove(open)
			if not outer then
				return nil, stray(text, index, '[')
			end
			outer.items[#outer.items + 1] = { group = items }
			items = outer.items
			index = index + 1
		else
			items[#items + 1] = char
			index = index + 1
		end
	end
	if #open > 0 then
		return nil, unclosed(text, open[#open].start, ']')
	end
	return items
end

-- Returns nil for an optional part with a missing value.
-- Stops at the first missing value, so later fields in a dropped part are never read.
local function fill(items, valueOf, optional)
	local parts = {}
	for _, item in ipairs(items) do
		local text
		if type(item) == 'string' then
			text = item
		elseif item.group then
			text = fill(item.group, valueOf, true)
			if text and not optional and table.concat(parts) == '' then
				text = text:gsub('^[ ,;|]+', '')
			end
		else
			text = valueOf(item.field, item.format)
			if not text and optional then
				return nil
			end
		end
		parts[#parts + 1] = text or ''
	end
	return table.concat(parts)
end

-- valueOf(name, format) returns a field's text, or nil when the photo has no such value.
function Pattern.evaluate(pattern, valueOf)
	return fill(pattern, valueOf, false)
end

return Pattern
