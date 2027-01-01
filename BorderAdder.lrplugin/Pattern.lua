-- The caption pattern language, e.g. "{date:D MMM YYYY}[, {lens}]".
--
--     {field} or {field:format}   a value
--     {field:tag}                 a value, for a field that needs to know which tag to read
--     [ ... ]                     dropped when a field directly inside it has no value; loses its
--                                 leading separator when nothing comes before it in the caption
--     **bold** *italic* ***both***
--     \{ \} \[ \] \* \\           the character itself

local Pattern = {}

local ESCAPABLE = { ['{'] = true, ['}'] = true, ['['] = true, [']'] = true, ['*'] = true, ['\\'] = true }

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

local function unclosed(text, index, opening, closing)
	return string.format('The "%s" at position %d has no "%s" after it.',
		opening, position(text, index), closing)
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
			return nil, unclosed(text, start, '{', '}')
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
	elseif field.takesTag then
		if not format:match(field.takesTag.pattern) then
			return nil, string.format('The field "%s" at position %d needs a tag name, such as {%s:%s}.',
				name, position(text, start), name, field.takesTag.example)
		end
	elseif format ~= '' and not field.defaultFormat then
		return nil, string.format('The field "%s" at position %d does not take a format; remove ":%s".',
			name, position(text, start), format)
	end
	return { field = name, format = format ~= '' and format or field.defaultFormat }, index + 1
end

local function styleName(bold, italic)
	return bold and italic and 'bold italic' or bold and 'bold' or italic and 'italic' or 'plain'
end

-- Returns a message if a marker is open at one end of a part and not at the other. The arguments tell
-- where each marker was opened, or are nil.
local function unevenMarker(text, atStart, atEnd)
	for _, marker in ipairs { { 'bold', '**' }, { 'italic', '*' } } do
		local name, sign = marker[1], marker[2]
		if atStart[name] ~= atEnd[name] then
			return unclosed(text, atEnd[name] or atStart[name], sign, sign)
		end
	end
end

-- fields maps each allowed name to a table; the ones that take a format have a defaultFormat, and the
-- ones that need a tag have takesTag, with a pattern for it and an example.
-- Returns the parsed pattern, or nil and a sentence about what is wrong with it.
function Pattern.parse(text, fields)
	local items = {}
	local open = {} -- the groups around the current one, outermost first
	local markers = {} -- where the current bold and italic text start
	local index = 1

	local function add(item)
		item.style = styleName(markers.bold, markers.italic)
		items[#items + 1] = item
	end

	while index <= #text do
		local char = text:sub(index, index)
		local escaped = escapedAt(text, index)
		if escaped then
			add { text = escaped }
			index = index + 2
		elseif char == '{' then
			local field, nextOrMessage = parseField(text, index, fields)
			if not field then
				return nil, nextOrMessage
			end
			add(field)
			index = nextOrMessage
		elseif char == '}' then
			return nil, stray(text, index, '{')
		elseif char == '*' then
			local stars = text:match('^%*%*?%*?', index)
			local bold, italic = markers.bold, markers.italic
			if #stars >= 2 then
				bold = not bold and index or nil
			end
			if #stars ~= 2 then
				italic = not italic and index or nil
			end
			markers = { bold = bold, italic = italic }
			index = index + #stars
		elseif char == '[' then
			open[#open + 1] = { items = items, start = index, markers = markers }
			items = {}
			index = index + 1
		elseif char == ']' then
			local outer = table.remove(open)
			if not outer then
				return nil, stray(text, index, '[')
			end
			local problem = unevenMarker(text, outer.markers, markers)
			if problem then
				return nil, problem .. ' Close it in the same [ ] part.'
			end
			outer.items[#outer.items + 1] = { group = items }
			items = outer.items
			index = index + 1
		else
			add { text = char }
			index = index + 1
		end
	end
	if #open > 0 then
		return nil, unclosed(text, open[#open].start, '[', ']')
	end
	local problem = unevenMarker(text, {}, markers)
	if problem then
		return nil, problem .. ' Type \\* to show it as text.'
	end
	return items
end

-- Whether nothing has been written yet.
local function isEmpty(runs)
	for _, run in ipairs(runs) do
		if run.text ~= '' then
			return false
		end
	end
	return true
end

-- Removes the separator that a caption would otherwise start with.
local function trimStart(runs)
	for _, run in ipairs(runs) do
		run.text = run.text:gsub('^[ ,;|]+', '')
		if run.text ~= '' then
			return
		end
	end
end

-- Returns a list of { text, style }, or nil for an optional part with a missing value.
-- Stops at the first missing value, so later fields in a dropped part are never read.
local function fill(items, valueOf, optional)
	local runs = {}
	for _, item in ipairs(items) do
		if item.group then
			local inner = fill(item.group, valueOf, true) or {}
			if not optional and isEmpty(runs) then
				trimStart(inner)
			end
			for _, run in ipairs(inner) do
				runs[#runs + 1] = run
			end
		else
			local text = item.text or valueOf(item.field, item.format)
			if not text and optional then
				return nil
			end
			runs[#runs + 1] = { text = text or '', style = item.style }
		end
	end
	return runs
end

-- valueOf(name, format) returns a field's text, or nil when the photo has no such value.
-- Returns the caption as a list of { text, style }, where neighbours have different styles.
-- A style is 'plain', 'bold', 'italic' or 'bold italic'.
function Pattern.evaluate(pattern, valueOf)
	local runs = {}
	for _, run in ipairs(fill(pattern, valueOf, false)) do
		local last = runs[#runs]
		if last and last.style == run.style then
			last.text = last.text .. run.text
		elseif run.text ~= '' then
			runs[#runs + 1] = run
		end
	end
	return runs
end

-- The text of an evaluated caption, without its styles.
function Pattern.plainText(runs)
	local texts = {}
	for index, run in ipairs(runs) do
		texts[index] = run.text
	end
	return table.concat(texts)
end

-- Adds the styles that the pattern uses to the table styles, as keys.
function Pattern.collectStyles(pattern, styles)
	for _, item in ipairs(pattern) do
		if item.group then
			Pattern.collectStyles(item.group, styles)
		else
			styles[item.style] = true
		end
	end
end

return Pattern
