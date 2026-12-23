-- Reads EXIF tags from the exported photo, for the {exif:...} field.

local LrPathUtils = import 'LrPathUtils'

local Process = require 'Process'

local Exif = {}

-- Returns a table of tag name in lower case -> value as ImageMagick writes it.
function Exif.parse(output)
	local tags = {}
	for line in output:gmatch('[^\r\n]+') do
		local tag, value = line:match('^exif:([^=]+)=(.*)$')
		if tag then
			tags[tag:lower()] = value
		end
	end
	return tags
end

-- Returns a function that gives a tag's value, or nil if the photo doesn't have it.
-- The photo is read on first use and only once.
function Exif.reader(imagePath)
	local tags
	return function(tag)
		if not tags then
			tags = Exif.parse(Process.magick({
				'-ping -read ' .. Process.magickQuote(imagePath),
				"-format '%[EXIF:*]' -write info:-",
			}, LrPathUtils.removeExtension(imagePath) .. '-exif.txt', 'ImageMagick could not read the EXIF data'))
		end
		return tags[tag:lower()]
	end
end

-- EXIF stores most numbers as fractions. Writes 56/10 as 5.6 and 10/450 as 1/45, and x/0, which means
-- "not known", as nothing.
local function formatFraction(over, under)
	over, under = tonumber(over), tonumber(under)
	if under == 0 then
		return ''
	elseif over > 0 and over < under and under % over == 0 then
		return string.format('1/%d', under / over)
	end
	return (string.format('%.2f', over / under):gsub('0+$', ''):gsub('[.,]$', ''))
end

function Exif.format(value)
	-- One fraction, or several with commas between them.
	if (value .. ','):gsub('%-?%d+/%d+, *', '') == '' then
		return (value:gsub('(%-?%d+)/(%d+)', formatFraction))
	end
	return value
end

return Exif
