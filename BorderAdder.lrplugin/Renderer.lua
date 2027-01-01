-- Draws the border and captions with the bundled ImageMagick.

local LrFileUtils = import 'LrFileUtils'

local Process = require 'Process'

local Renderer = {}

local quote = Process.magickQuote

-- Makes ImageMagick draw the text exactly as typed instead of expanding its own codes.
local function literal(text)
	return (text:gsub('\\', '\\\\'):gsub('%%', '%%%%'):gsub('&', '&amp;'):gsub('^@', '\\@'))
end

-- ImageMagick expands its codes in font paths too, and the backslashes of Windows look like codes.
local function fontOption(path)
	return '-font ' .. quote(literal(path))
end

-- ImageMagick expects a decimal point even where the system uses a comma.
local function number(value)
	return (tostring(value):gsub(',', '.'))
end

-- A whole number of pixels, as a percentage of the image's longer side.
local function ofLongSide(percent)
	return "'%[fx:int(max(w,h)*" .. number(percent) .. "/100)]'"
end

-- Where each caption goes. ImageMagick measures positions from the corner that gravity names. The top ones
-- are measured from the bottom too, because from the top it lines up the ink instead of the base line.
local CORNERS = {
	{ key = 'topLeftText', top = true },
	{ key = 'topRightText', top = true, right = true },
	{ key = 'leftText', gravity = 'SouthWest' },
	{ key = 'rightText', gravity = 'SouthEast', right = true },
}

-- At 72 dpi, one point is one pixel.
local TEXT_SETTINGS = "-fill '#000000' -density 72"

local function isPlain(runs)
	return #runs == 1 and runs[1].style == 'plain'
end

-- The text size in pixels, worked out like the drawing commands do.
local function textSize(job)
	local output = Process.magick({
		'-ping -read ' .. quote(job.input),
		"-format 'size %w %h\\n' -write info:-",
	}, job.output, 'ImageMagick could not read the photo')
	local width, height = output:match('size (%d+) (%d+)')
	local longSide = math.max(tonumber(width), tonumber(height))
	-- The size is a share of the finished picture, which has a border on both sides.
	longSide = longSide + 2 * math.floor(longSide * job.borderPercent / 100)
	return math.floor(longSide * job.textPercent / 100)
end

-- ImageMagick leaves out spaces at the start of a text, so they move to the end of the text before it.
-- Returns a new list of { text, style }.
local function moveSpaces(runs)
	local moved = {}
	for _, run in ipairs(runs) do
		local spaces, text = run.text:match('^( *)(.*)$')
		if #moved > 0 then
			moved[#moved].text = moved[#moved].text .. spaces
		end
		if text ~= '' then
			moved[#moved + 1] = { text = text, style = run.style }
		end
	end
	return moved
end

-- Measures runs of text at the size they will have in the picture, by drawing them and finding the ink.
-- Returns a list of their widths, and a table of style -> { drop, height }: how far the base line is above
-- the place ImageMagick is told to draw at, and how tall a capital letter is.
local function measure(job, runs)
	local size = textSize(job)
	local lines = { TEXT_SETTINGS .. ' -pointsize ' .. size }
	local function draw(style, text, result)
		-- No letter is wider than twice its height, and the edges leave room for overhanging parts.
		lines[#lines + 1] = string.format(
			"( -size %dx%d xc:white %s -gravity SouthWest -annotate +%d+%d %s -trim -format '%s\\n' -write info:- +delete )",
			(#text + 2) * size * 2, size * 4, fontOption(job.fontPaths[style]), size, size, quote(literal(text)), result)
	end

	for index, run in ipairs(runs) do
		-- The last letter shows where the next text starts, and the first keeps spaces from being left out.
		draw(run.style, 'H' .. run.text .. 'H', 'run ' .. index .. ' %[fx:page.x+w]')
	end
	for style in pairs(job.fontPaths) do
		draw(style, 'HH', 'letters ' .. style .. ' %[fx:page.x+w]')
		-- H stands on the base line.
		draw(style, 'H', 'drop ' .. style .. ' %[fx:page.height-page.y-h]\\nheight ' .. style .. ' %h')
	end

	local output = Process.magick(lines, job.output, 'ImageMagick could not measure the captions')
	local function result(name)
		return tonumber(output:match(name .. ' (%d+)'))
	end
	local widths, styles = {}, {}
	for index, run in ipairs(runs) do
		widths[index] = result('run ' .. index) - result('letters ' .. run.style)
	end
	for style in pairs(job.fontPaths) do
		styles[style] = { drop = result('drop ' .. style) - size, height = result('height ' .. style) }
	end
	return widths, styles
end

-- Adds the commands for a caption at the top, or one with several styles.
local function drawRuns(lines, job, corner)
	local runs = moveSpaces(job[corner.key])
	local widths, styles = measure(job, runs)
	local total = 0
	for _, width in ipairs(widths) do
		total = total + width
	end
	local start = corner.right and 'w-%[textx]-' .. total or '%[textx]'
	-- The base line of all runs is where it is for plain text. At the top, capital letters are as far from
	-- the edge as the base line is at the bottom.
	local plain = styles.plain
	local base = corner.top and 'h-%[texty]-' .. plain.drop + plain.height or '%[texty]+' .. plain.drop
	local before = 0
	for index, run in ipairs(runs) do
		lines[#lines + 1] = string.format("%s -gravity SouthWest -annotate '+%%[fx:%s+%d]+%%[fx:%s-%d]' %s",
			fontOption(job.fontPaths[run.style]), start, before, base, styles[run.style].drop, quote(literal(run.text)))
		before = before + widths[index]
	end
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

	lines[#lines + 1] = TEXT_SETTINGS
	lines[#lines + 1] = '-pointsize ' .. ofLongSide(job.textPercent)
	lines[#lines + 1] = '-set option:textx ' .. ofLongSide(job.borderPercent)
	lines[#lines + 1] = '-set option:texty ' .. ofLongSide(job.textOffsetPercent)
	for _, corner in ipairs(CORNERS) do
		local runs = job[corner.key]
		if corner.gravity and isPlain(runs) then
			lines[#lines + 1] = fontOption(job.fontPaths.plain) .. ' -gravity ' .. corner.gravity
				.. " -annotate '+%[textx]+%[texty]' " .. quote(literal(runs[1].text))
		elseif #runs > 0 then
			drawRuns(lines, job, corner)
		end
	end

	lines[#lines + 1] = "-density '%[resolution]' -quality " .. job.quality
	lines[#lines + 1] = '-write ' .. quote(job.output)
	return lines
end

-- Must run inside a Lightroom task. Raises an error if the image could not be drawn.
-- job has the settings, fontPaths from Fonts.prepare and the four captions from Pattern.evaluate.
function Renderer.render(job)
	local failure = 'ImageMagick could not add the border'
	local messages = Process.magick(drawing(job), job.output, failure)
	if not LrFileUtils.exists(job.output) then
		error(failure .. '. ' .. messages, 0)
	end
end

return Renderer
