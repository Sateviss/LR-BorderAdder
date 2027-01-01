-- Reads XMP properties from the exported photo, for the {xmp:...} field.

local Xmp = {}

local PACKET = 'http://ns.adobe.com/xap/1.0/\0'
-- XMP that doesn't fit in one segment of a JPEG continues in others. Each starts with an ID of 32 characters,
-- the total length and the offset.
local EXTENSION = 'http://ns.adobe.com/xmp/extension/\0'
local EXTENSION_HEADER = 32 + 4 + 4

local APP1, START_OF_SCAN = 0xE1, 0xDA

local ENTITIES = { amp = '&', lt = '<', gt = '>', quot = '"', apos = "'" }
local LISTS = { ['rdf:Alt'] = true, ['rdf:Bag'] = true, ['rdf:Seq'] = true }

local function decode(text)
	-- Line breaks and tabs in attributes are written as numbers; a caption shows them as spaces.
	return (text:gsub('&#x0*[9ADad];', ' '):gsub('&(%a+);', ENTITIES))
end

-- Returns the XMP in an open JPEG file as a list of XML texts.
local function readPackets(file)
	local packets, extension = {}, {}
	file:seek('set', 2)
	while true do
		local header = file:read(4)
		if not header or #header < 4 then
			break
		end
		local marker, high, low = header:byte(2, 4)
		-- The picture itself starts here; all metadata comes before it.
		if header:byte(1) ~= 0xFF or marker == START_OF_SCAN then
			break
		end
		local data = file:read(high * 256 + low - 2) or ''
		if marker == APP1 and data:sub(1, #PACKET) == PACKET then
			packets[#packets + 1] = data:sub(#PACKET + 1)
		elseif marker == APP1 and data:sub(1, #EXTENSION) == EXTENSION then
			extension[#extension + 1] = data:sub(#EXTENSION + EXTENSION_HEADER + 1)
		end
	end
	packets[#packets + 1] = table.concat(extension)
	return packets
end

-- Adds the properties in an XMP text to the table, as name in lower case -> value. The entries of a list are
-- joined with commas, and only the first of several languages is used. Values with parts of their own are left out.
function Xmp.parse(xml, properties)
	local open = {} -- the elements around the current one, outermost first
	local root -- how deep rdf:RDF is
	local entries

	local function add(name, value)
		name = name:lower()
		if value ~= '' and not properties[name] then
			properties[name] = value
		end
	end

	local function close()
		local depth = root and #open - root
		local element = table.remove(open)
		if depth == 4 and element.name == 'rdf:li' and LISTS[open[#open].name] then
			if open[#open].name ~= 'rdf:Alt' or #entries == 0 then
				entries[#entries + 1] = decode(element.text)
			end
		elseif depth == 2 then
			add(element.name, #entries > 0 and table.concat(entries, ', ')
				or not element.hasParts and decode(element.text) or '')
		end
	end

	local index = 1
	while true do
		local start = xml:find('<', index, true)
		if not start then
			break
		end
		if open[#open] then
			open[#open].text = open[#open].text .. xml:sub(index, start - 1)
		end
		local slash, name, after = xml:match('^<(/?)([%w_:.-]+)()', start)
		if not name then
			-- A comment or an instruction such as <?xpacket?>.
			index = (xml:find('>', start, true) or #xml) + 1
		else
			if slash == '' then
				if open[#open] then
					open[#open].hasParts = true
				end
				open[#open + 1] = { name = name, text = '' }
				if name == 'rdf:RDF' then
					root = #open
				elseif root and #open - root == 2 then
					entries = {}
				end
			end
			while true do
				local key, _, value, rest = xml:match('^%s*([%w_:.-]+)%s*=%s*(["\'])(.-)%2()', after)
				if not key then
					break
				end
				after = rest
				-- Simple properties can be attributes of the description that holds the others.
				if root and #open - root == 1 and key:find(':', 1, true) and not key:find('^xmlns:')
					and not key:find('^rdf:') then
					add(key, decode(value))
				end
			end
			local ending, rest = xml:match('^%s*(/?)>()', after)
			if not ending then
				break
			end
			index = rest
			if (slash == '/' or ending == '/') and #open > 0 then
				close()
			end
		end
	end
end

-- Returns a function that gives a property's value, or nil if the photo doesn't have it.
-- The photo is read on first use and only once.
function Xmp.reader(imagePath)
	local properties
	return function(name)
		if not properties then
			properties = {}
			local file = assert(io.open(imagePath, 'rb'))
			local packets = readPackets(file)
			file:close()
			for _, packet in ipairs(packets) do
				Xmp.parse(packet, properties)
			end
		end
		return properties[name:lower()]
	end
end

return Xmp
