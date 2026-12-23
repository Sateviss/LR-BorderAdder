-- Reads names.txt, which gives the values of caption fields nicer names.

local Names = {}

-- Lists the spaces itself because %s can match half of a Cyrillic letter in some locales.
function Names.trim(text)
	return (text:gsub('^[ \t]+', ''):gsub('[ \t]+$', ''))
end

-- fields is a table with the known field names as keys.
-- Returns a table of field name -> value -> nicer name ('' leaves the value out of the caption),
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
			if not fields[heading] then
				return nil, string.format('names.txt has a heading for a field called "%s" on line %d, but there is no such field.',
					heading, lineNumber)
			end
			names[heading] = names[heading] or {}
			section = names[heading]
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

-- Returns the nicer name for a field's value, or nil if the list has none.
function Names.find(names, field, value)
	return names[field] and names[field][value]
end

return Names
