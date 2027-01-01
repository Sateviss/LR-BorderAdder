-- Reads names.txt, which gives the values of caption fields nicer names.

local Names = {}

-- Lists the spaces itself because %s can match half of a Cyrillic letter in some locales.
function Names.trim(text)
	return (text:gsub('^[ \t]+', ''):gsub('[ \t]+$', ''))
end

-- What a field's names are listed under. Tags are the same in capitals and small letters.
function Names.key(field, tag)
	return tag and field .. ':' .. tag:lower() or field
end

-- Returns the key for a heading such as "camera" or "exif:Flash", or nil and what is wrong with it.
local function headingKey(heading, fields)
	local name, tag = heading:match('^([^:]*):(.*)$')
	local field = fields[name or heading]
	if not field or name and not field.takesTag then
		return nil, string.format('has a heading for a field called "%s"', heading), 'but there is no such field'
	elseif field.takesTag and (tag or '') == '' then
		return nil, string.format('has the heading "%s"', heading),
			string.format('but it needs a tag name, such as [%s:%s]', name or heading, field.takesTag.example)
	end
	return Names.key(name or heading, tag)
end

-- fields is a table with the known field names as keys, as for Pattern.parse.
-- Returns a table of Names.key -> value -> nicer name ('' leaves the value out of the caption),
-- or nil and a sentence that says what is wrong.
function Names.parse(text, fields)
	local names = {}
	local section
	local lineNumber = 0
	for line in (text:gsub('\r\n?', '\n') .. '\n'):gmatch('(.-)\n') do
		lineNumber = lineNumber + 1
		line = Names.trim(line)
		local heading = line:match('^%[([^%]=]*)%]$')
		local value, name = line:match('^(.-)=(.*)$')
		if line == '' or line:sub(1, 1) == '#' then
			-- Nothing to read.
		elseif heading then
			local key, mistake, reason = headingKey(heading, fields)
			if not key then
				return nil, string.format('names.txt %s on line %d, %s.', mistake, lineNumber, reason)
			end
			names[key] = names[key] or {}
			section = names[key]
		elseif not value then
			return nil, string.format('Line %d of names.txt has no = sign.', lineNumber)
		elseif not section then
			return nil, string.format('Line %d of names.txt needs a heading such as [lens] above it.', lineNumber)
		else
			section[Names.trim(value)] = Names.trim(name)
		end
	end
	return names
end

-- Returns the nicer name for a value, or nil if the list has none.
function Names.find(names, key, value)
	return names[key] and names[key][value]
end

return Names
