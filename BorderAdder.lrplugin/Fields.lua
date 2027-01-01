-- The fields a caption pattern can use, and how each is read from a photo and written as text.

local Exif = require 'Exif'
local Lens = require 'Lens'
local Names = require 'Names'

local Fields = {}

local MONTHS = {
	'January', 'February', 'March', 'April', 'May', 'June',
	'July', 'August', 'September', 'October', 'November', 'December',
}

local function round(number)
	return math.floor(number + 0.5)
end

local function hour12(date)
	return (date.hour - 1) % 12 + 1
end

local function digits(count, value)
	return string.format('%0' .. count .. 'd', value)
end

-- Longest first, so that MMMM is not read as MM twice.
local DATE_TOKENS = {
	{ 'YYYY', 'year', function(date) return digits(4, date.year) end },
	{ 'MMMM', 'month', function(date) return MONTHS[date.month] end },
	{ 'MMM', 'month', function(date) return MONTHS[date.month]:sub(1, 3) end },
	{ 'YY', 'year', function(date) return digits(2, date.year % 100) end },
	{ 'MM', 'month', function(date) return digits(2, date.month) end },
	{ 'DD', 'day', function(date) return digits(2, date.day) end },
	{ 'HH', 'hour', function(date) return digits(2, date.hour) end },
	{ 'hh', 'hour', function(date) return digits(2, hour12(date)) end },
	{ 'mm', 'minute', function(date) return digits(2, date.minute) end },
	{ 'ss', 'second', function(date) return digits(2, date.second) end },
	{ 'M', 'month', function(date) return digits(1, date.month) end },
	{ 'D', 'day', function(date) return digits(1, date.day) end },
	{ 'H', 'hour', function(date) return digits(1, date.hour) end },
	{ 'h', 'hour', function(date) return digits(1, hour12(date)) end },
	{ 'A', 'hour', function(date) return date.hour < 12 and 'AM' or 'PM' end },
}

local function dateTokenAt(format, index)
	for _, token in ipairs(DATE_TOKENS) do
		if format:sub(index, index + #token[1] - 1) == token[1] then
			return token[1], token[2], token[3]
		end
	end
end

-- The camera's own clock time; a time zone at the end is ignored.
local function parseDate(iso8601)
	local year, month, day = iso8601:match('^(%d+)-(%d+)-(%d+)')
	if not year or not MONTHS[tonumber(month)] then
		return nil
	end
	local hour, minute, second = iso8601:match('T(%d+):(%d+):?(%d*)')
	return {
		year = tonumber(year), month = tonumber(month), day = tonumber(day),
		hour = tonumber(hour), minute = tonumber(minute), second = tonumber(second),
	}
end

-- Returns nil if the format asks for something the date doesn't have, such as the time.
local function formatDate(iso8601, format)
	local date = parseDate(iso8601)
	if not date then
		return nil
	end
	local parts = {}
	local index = 1
	while index <= #format do
		local quoted = format:match("^'([^']*)'", index)
		local token, component, write = dateTokenAt(format, index)
		if quoted then
			parts[#parts + 1] = quoted
			index = index + #quoted + 2
		elseif token then
			if not date[component] then
				return nil
			end
			parts[#parts + 1] = write(date)
			index = index + #token
		else
			parts[#parts + 1] = format:sub(index, index)
			index = index + 1
		end
	end
	return table.concat(parts)
end

-- Lightroom stores exposure times as rounded logarithms, so 1/4000 arrives as 1/3999.999.
local function formatShutter(seconds)
	if seconds <= 0 then
		return nil
	end
	local perSecond = 1 / seconds
	local nearest = round(perSecond)
	if seconds < 1 and (perSecond >= 4 or math.abs(perSecond - nearest) < 0.05) then
		return string.format('1/%d', nearest)
	end
	return (string.format('%.1f', seconds):gsub('[.,]0$', ''))
end

local function formatAperture(fNumber)
	return fNumber > 0 and string.format('%.1f', fNumber) or nil
end

-- For values where cameras and Lightroom write 0 to mean "not known".
local function formatWhole(number)
	return number > 0 and string.format('%d', round(number)) or nil
end

local function formatBias(stops)
	local tenths = round(stops * 10)
	if tenths == 0 then
		return '0'
	end
	return (string.format('%+.1f', tenths / 10):gsub('[.,]0$', ''))
end

-- A caption is a single line, so line breaks in a value become spaces.
local function formatText(text)
	return (text:gsub('[ \t\r\n]+', ' '):gsub('^ ', ''):gsub(' $', ''))
end

local function formatExif(value)
	return formatText(Exif.format(value))
end

local function readExif(_, options, tag)
	return options.exif(tag)
end

local function readXmp(_, options, property)
	return options.xmp(property)
end

local function formatFileName(fileName)
	return fileName:match('^(.+)%.[^.]*$') or fileName
end

-- raw and formatted are keys for Lightroom's getRawMetadata and getFormattedMetadata.
-- read replaces the plain lookup of that key, and usesNames says that it looks in names.txt by itself.
-- A field with a defaultFormat accepts a format. One with takesTag needs a tag name in its place,
-- which has to match the pattern.
Fields.list = {
	{ name = 'date', raw = 'dateTimeOriginalISO8601', write = formatDate, defaultFormat = 'D MMM YYYY',
		help = 'capture date, or {date:HH:mm} and so on' },
	{ name = 'lens', formatted = 'lens', read = Lens.forPhoto, usesNames = true, write = formatText,
		help = 'short lens name, or a manual lens that fits the picture' },
	{ name = 'lensfull', formatted = 'lens', read = Lens.fullName, write = formatText,
		help = 'lens name as Lightroom shows it' },
	{ name = 'camera', formatted = 'cameraModel', write = formatText, help = 'camera model' },
	{ name = 'make', formatted = 'cameraMake', write = formatText, help = 'camera maker' },
	{ name = 'shutter', raw = 'shutterSpeed', write = formatShutter, help = 'seconds, like 1/1500' },
	{ name = 'aperture', raw = 'aperture', write = formatAperture, help = 'f-number, like 4.5' },
	{ name = 'iso', raw = 'isoSpeedRating', write = formatWhole, help = 'like 400' },
	{ name = 'focal', raw = 'focalLength', write = formatWhole, help = 'focal length in mm' },
	{ name = 'focal35', raw = 'focalLength35mm', write = formatWhole, help = '35 mm equivalent in mm' },
	{ name = 'bias', raw = 'exposureBias', write = formatBias, help = 'exposure compensation, like +0.7' },
	{ name = 'title', formatted = 'title', write = formatText, help = 'title' },
	{ name = 'caption', formatted = 'caption', write = formatText, help = 'caption' },
	{ name = 'copyright', formatted = 'copyright', write = formatText, help = 'copyright text' },
	{ name = 'creator', formatted = 'creator', write = formatText, help = 'creator' },
	{ name = 'filename', formatted = 'fileName', write = formatFileName, help = 'file name without extension' },
	{ name = 'location', formatted = 'location', write = formatText, help = 'place within the city' },
	{ name = 'city', formatted = 'city', write = formatText, help = 'city' },
	{ name = 'state', formatted = 'stateProvince', write = formatText, help = 'state or province' },
	{ name = 'country', formatted = 'country', write = formatText, help = 'country' },
	{ name = 'rating', raw = 'rating', write = formatWhole, help = 'number of stars' },
	{ name = 'exif', read = readExif, write = formatExif,
		takesTag = { pattern = '^[%w.]+$', example = 'WhiteBalance' },
		help = 'any EXIF tag, like {exif:WhiteBalance}' },
	{ name = 'xmp', read = readXmp, write = formatText,
		takesTag = { pattern = '^[%w_.-]+:[%w_.-]+$', example = 'dc:subject' },
		help = 'any XMP property, like {xmp:dc:subject}' },
}

Fields.byName = {}
for _, field in ipairs(Fields.list) do
	Fields.byName[field.name] = field
end

local function read(field, photo, options, tag)
	if field.read then
		return field.read(photo, options, tag)
	elseif field.raw then
		return photo:getRawMetadata(field.raw)
	end
	return photo:getFormattedMetadata(field.formatted)
end

-- Returns the valueOf function for Pattern.evaluate. options are those of Lens.forPhoto, and
--     exif  function(tag) that returns an EXIF tag's value or nil
--     xmp   function(name) that returns an XMP property's value or nil
-- Each field is read on first use and only once, because finding the lens may be slow.
function Fields.reader(photo, options)
	local values = {}
	return function(name, format)
		local field = Fields.byName[name]
		local tag = field.takesTag and format or nil
		local key = Names.key(name, tag)
		if values[key] == nil then
			values[key] = read(field, photo, options, tag) or false
		end
		local text = values[key] and field.write(values[key], format)
		if text and not field.usesNames then
			text = Names.find(options.names, key, text) or text
		end
		return text and text ~= '' and text or nil
	end
end

-- Reads everything the fields need from Lightroom, and returns a stand-in for the photo that answers without waiting.
function Fields.snapshot(photo)
	local raw, formatted = {}, {}
	for _, field in ipairs(Fields.list) do
		if field.raw then
			raw[field.raw] = photo:getRawMetadata(field.raw)
		elseif field.formatted then
			formatted[field.formatted] = photo:getFormattedMetadata(field.formatted)
		end
	end
	return {
		getRawMetadata = function(_, key) return raw[key] end,
		getFormattedMetadata = function(_, key) return formatted[key] end,
	}
end

return Fields
