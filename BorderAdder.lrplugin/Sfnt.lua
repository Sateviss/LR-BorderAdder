-- Reads TrueType and OpenType font files, including collections that hold several fonts.

local Sfnt = {}

-- A font without any of these holds only pictures, such as emoji.
local OUTLINE_TABLES = { 'glyf', 'CFF ', 'CFF2' }

-- Many installed fonts cover only one non-Latin script. A caption needs at least these.
local NEEDED = 'AZaz09'

local FAMILY, FULL_NAME, TYPOGRAPHIC_FAMILY = 1, 4, 16
local WINDOWS, WINDOWS_ENGLISH = 3, 0x409
local MAC, MAC_ENGLISH = 1, 0

local function u16(data, index)
	local a, b = data:byte(index, index + 1)
	return a * 256 + b
end

local function u32(data, index)
	return u16(data, index) * 65536 + u16(data, index + 2)
end

local function bytes32(number)
	return string.char(math.floor(number / 16777216) % 256, math.floor(number / 65536) % 256,
		math.floor(number / 256) % 256, number % 256)
end

local function readAt(file, offset, length)
	file:seek('set', offset)
	local data = file:read(length)
	assert(data and #data == length, 'the font file is damaged')
	return data
end

local function utf8(code)
	if code < 0x80 then
		return string.char(code)
	elseif code < 0x800 then
		return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
	end
	return string.char(0xE0 + math.floor(code / 0x1000), 0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
end

local function fromUtf16(data)
	local characters = {}
	for index = 1, #data - 1, 2 do
		characters[#characters + 1] = utf8(u16(data, index))
	end
	return table.concat(characters)
end

-- Returns the font's kind and its tables, in file order.
local function readTables(file, offset)
	local header = readAt(file, offset, 12)
	local count = u16(header, 5)
	local directory = readAt(file, offset + 12, count * 16)
	local tables = {}
	for index = 0, count - 1 do
		local at = index * 16 + 1
		local entry = {
			tag = directory:sub(at, at + 3),
			checksum = directory:sub(at + 4, at + 7),
			offset = u32(directory, at + 8),
			length = u32(directory, at + 12),
		}
		tables[#tables + 1] = entry
		tables[entry.tag] = entry
	end
	return header, tables
end

local function hasOutlines(tables)
	for _, tag in ipairs(OUTLINE_TABLES) do
		if tables[tag] then
			return true
		end
	end
	return false
end

-- Each of these returns whether the character map at this place in the data has a character.
local MAP_FORMATS = {
	[4] = function(data, at, code)
		local size = u16(data, at + 6)
		for index = 0, size - 2, 2 do
			if code <= u16(data, at + 14 + index) then
				return code >= u16(data, at + 16 + size + index)
			end
		end
		return false
	end,
	[12] = function(data, at, code)
		for index = 0, u32(data, at + 12) - 1 do
			local group = at + 16 + index * 12
			if code <= u32(data, group + 4) then
				return code >= u32(data, group)
			end
		end
		return false
	end,
}

local function coversLatin(file, tables)
	if not tables.cmap then
		return false
	end
	local data = readAt(file, tables.cmap.offset, tables.cmap.length)
	for index = 0, u16(data, 3) - 1 do
		local entry = 5 + index * 8
		local platform, encoding = u16(data, entry), u16(data, entry + 2)
		local at = u32(data, entry + 4) + 1
		local has = MAP_FORMATS[u16(data, at)]
		-- Encoding 0 on Windows is for symbol fonts, whose characters aren't letters.
		if has and platform ~= MAC and not (platform == WINDOWS and encoding == 0) then
			local complete = true
			for position = 1, #NEEDED do
				complete = complete and has(data, at, NEEDED:byte(position))
			end
			if complete then
				return true
			end
		end
	end
	return false
end

-- Returns the font's English names by their number, such as FULL_NAME.
local function readNames(file, tables)
	if not tables.name then
		return {}
	end
	local data = readAt(file, tables.name.offset, tables.name.length)
	local strings = u16(data, 5)
	local names, macNames = {}, {}
	for index = 0, u16(data, 3) - 1 do
		local at = 7 + index * 12
		local platform, language, number = u16(data, at), u16(data, at + 4), u16(data, at + 6)
		if number == FAMILY or number == FULL_NAME or number == TYPOGRAPHIC_FAMILY then
			local start = strings + u16(data, at + 10) + 1
			local text = data:sub(start, start + u16(data, at + 8) - 1)
			if platform == WINDOWS and language == WINDOWS_ENGLISH then
				names[number] = fromUtf16(text)
			elseif platform == MAC and language == MAC_ENGLISH and not text:find('[\128-\255]') then
				macNames[number] = text
			end
		end
	end
	return setmetatable(names, { __index = macNames })
end

-- Returns the font's weight (400 is regular, 700 is bold), its width class and whether it is slanted.
local function readStyle(file, tables)
	if tables['OS/2'] then
		local data = readAt(file, tables['OS/2'].offset, 64)
		local selection = u16(data, 63)
		local italic, oblique = selection % 2 == 1, math.floor(selection / 512) % 2 == 1
		return u16(data, 5), u16(data, 7), italic or oblique
	end
	local macStyle = u16(readAt(file, tables.head.offset, 46), 45)
	return macStyle % 2 == 1 and 700 or 400, 5, math.floor(macStyle / 2) % 2 == 1
end

-- Returns the fonts in an open file that can draw a caption, as a list of
-- { name, family, weight, width, italic, offset }.
-- offset is nil when the file holds a single font.
function Sfnt.fonts(file)
	local offsets = {}
	local start = readAt(file, 0, 12)
	local isCollection = start:sub(1, 4) == 'ttcf'
	if isCollection then
		local count = u32(start, 9)
		local list = readAt(file, 12, count * 4)
		for index = 0, count - 1 do
			offsets[#offsets + 1] = u32(list, index * 4 + 1)
		end
	else
		offsets[1] = 0
	end

	local fonts = {}
	for _, offset in ipairs(offsets) do
		local _, tables = readTables(file, offset)
		local names = hasOutlines(tables) and coversLatin(file, tables) and readNames(file, tables) or {}
		local name = names[FULL_NAME]
		if name and name ~= '' then
			local weight, width, italic = readStyle(file, tables)
			fonts[#fonts + 1] = {
				name = name,
				family = names[TYPOGRAPHIC_FAMILY] or names[FAMILY],
				weight = weight, width = width, italic = italic,
				offset = isCollection and offset or nil,
			}
		end
	end
	return fonts
end

-- Copies one font of a collection into a file of its own.
function Sfnt.extract(file, offset, output)
	local header, tables = readTables(file, offset)
	output:write(header)
	local position = 12 + #tables * 16
	for _, entry in ipairs(tables) do
		output:write(entry.tag, entry.checksum, bytes32(position), bytes32(entry.length))
		position = position + entry.length + -entry.length % 4
	end
	for _, entry in ipairs(tables) do
		output:write(readAt(file, entry.offset, entry.length), string.rep('\0', -entry.length % 4))
	end
end

return Sfnt
