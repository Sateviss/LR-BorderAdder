-- Finds the short lens name for the caption.

local Names = require 'Names'

local Lens = {}

-- What Sony cameras write when the lens has no electronics.
local NO_LENS = '----'

-- The name Lightroom shows, or nil when the photo doesn't say which lens was used.
function Lens.fullName(photo)
	local name = Names.trim(photo:getFormattedMetadata('lens') or '')
	if name == '' or name == NO_LENS then
		return nil
	end
	return name
end

-- Returns the short lens name, or nil to leave the lens out. Options:
--     names        from Names.parse
--     unknownLens  for a lens that isn't in names: 'skip' raises an error, 'fullName' or 'omit'
--     guess        optional function(photo) for a photo without lens information; returns a name or nil
function Lens.forPhoto(photo, options)
	local fullName = Lens.fullName(photo)
	if not fullName then
		return options.guess and options.guess(photo) or nil
	end

	local short = Names.find(options.names, 'lens', fullName)
	if short then
		return short ~= '' and short or nil
	elseif options.unknownLens == 'fullName' then
		return fullName
	elseif options.unknownLens == 'omit' then
		return nil
	end
	error('Unknown lens "' .. fullName .. '". Add it to names.txt in the BorderAdder plug-in folder.', 0)
end

return Lens
