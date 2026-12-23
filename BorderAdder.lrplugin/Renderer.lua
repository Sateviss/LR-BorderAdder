-- Draws the border and captions with the bundled ImageMagick.

local LrFileUtils = import 'LrFileUtils'

local Process = require 'Process'

local Renderer = {}

local quote = Process.magickQuote

-- Makes ImageMagick draw the text exactly as typed instead of expanding its own codes.
local function literal(text)
	return (text:gsub('\\', '\\\\'):gsub('%%', '%%%%'):gsub('&', '&amp;'):gsub('^@', '\\@'))
end

-- ImageMagick expects a decimal point even where the system uses a comma.
local function number(value)
	return (tostring(value):gsub(',', '.'))
end

-- A whole number of pixels, as a percentage of the image's longer side.
local function ofLongSide(percent)
	return "'%[fx:int(max(w,h)*" .. number(percent) .. "/100)]'"
end

local function drawing(job)
	local lines = {
		'-read ' .. quote(job.input),
		"-set option:resolution '%x'",
		"-background '#ffffff' -bordercolor '#ffffff' -compose Copy",
		'-set option:margin ' .. ofLongSide(job.borderPercent),
		"-border '%[margin]'",
	}
	if job.shape == 'square' then
		lines[#lines + 1] = "-gravity Center -extent '%[fx:max(w,h)]x%[fx:max(w,h)]'"
	end

	-- At 72 dpi, one point is one pixel.
	lines[#lines + 1] = '-font ' .. quote(job.fontPath) .. " -fill '#000000' -density 72"
	lines[#lines + 1] = '-pointsize ' .. ofLongSide(job.textPercent)
	lines[#lines + 1] = '-set option:textx ' .. ofLongSide(job.borderPercent)
	lines[#lines + 1] = '-set option:texty ' .. ofLongSide(job.textOffsetPercent)
	local texts = {
		NorthWest = job.topLeftText, NorthEast = job.topRightText,
		SouthWest = job.leftText, SouthEast = job.rightText,
	}
	for gravity, text in pairs(texts) do
		if text ~= '' then
			lines[#lines + 1] = '-gravity ' .. gravity .. " -annotate '+%[textx]+%[texty]' " .. quote(literal(text))
		end
	end

	lines[#lines + 1] = "-density '%[resolution]' -quality " .. job.quality
	lines[#lines + 1] = '-write ' .. quote(job.output)
	return lines
end

-- Must run inside a Lightroom task. Raises an error if the image could not be drawn.
function Renderer.render(job)
	local failure = 'ImageMagick could not add the border'
	local messages = Process.magick(drawing(job), job.output, failure)
	if not LrFileUtils.exists(job.output) then
		error(failure .. '. ' .. messages, 0)
	end
end

return Renderer
