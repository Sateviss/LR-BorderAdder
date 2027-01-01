-- Exports tests/sample.jpg with the bundled programs for this system.
-- From the folder that contains BorderAdder.lrplugin: texlua tests/programs.lua
-- Add without-lens-guess to test the version that has no lens estimator.

package.path = 'tests/?.lua;' .. package.path
local Lightroom = require 'lightroom'

local Filter = require 'BorderAdderFilter'
local Fonts = require 'Fonts'
local LensGuess = require 'LensGuess'
local Pattern = require 'Pattern'
local Process = require 'Process'
local Renderer = require 'Renderer'

local WITH_GUESS = arg[1] ~= 'without-lens-guess'
local WIDTH, HEIGHT = 900, 600
local FOCAL = 24
local FONTS_TO_TRY = 12

local files = Lightroom.modules.LrFileUtils
local paths = Lightroom.modules.LrPathUtils
for name, operation in pairs(Lightroom.realFiles) do
	files[name] = operation
end

-- User names, and so temporary folders, can hold characters that mean something to the shell.
local folder = paths.child('tests', "it's a test & (more)")
if files.exists(folder) then
	files.delete(folder)
end
files.createAllDirectories(folder)
local standardPath = paths.getStandardFilePath
paths.getStandardFilePath = function(name)
	return name == 'temp' and folder or standardPath(name)
end

local function check(name, passed, detail)
	print((passed and 'ok      ' or 'FAILED  ') .. name .. ': ' .. tostring(detail))
	if not passed then
		os.exit(1)
	end
end

local function photo(values)
	values.croppedDimensions = { width = WIDTH, height = HEIGHT }
	values.dateTimeOriginalISO8601 = '2025-06-14T18:05:00'
	return Lightroom.photo(values)
end

local captions = {}
local render = Renderer.render
Renderer.render = function(job)
	captions[#captions + 1] = Pattern.plainText(job.rightText)
	render(job)
end

-- Adds XMP segments to a JPEG file, which start with the given texts.
local function addSegments(path, segments)
	local content = files.readFile(path)
	local file = assert(io.open(path, 'wb'))
	file:write(content:sub(1, 2))
	for _, data in ipairs(segments) do
		local length = #data + 2
		file:write('\255\225', string.char(math.floor(length / 256), length % 256), data)
	end
	file:write(content:sub(3))
	file:close()
end

-- Exports the sample once and returns the bordered file and its right caption.
local function export(values, settings, segments)
	local output = paths.child(folder, 'out' .. #captions .. '.jpg')
	local all = { LR_format = 'JPEG', LR_jpeg_quality = 0.9 }
	for _, field in ipairs(Filter.exportPresetFields) do
		all[field.key] = field.default
	end
	for key, value in pairs(settings or {}) do
		all[key] = value
	end

	local cleanUp, problem
	local context = { addCleanupHandler = function(_, handler) cleanUp = handler end }
	local filterContext = { propertyTable = all }
	function filterContext:renditions(options)
		local finished = false
		return function()
			if finished then
				return nil
			end
			finished = true
			local rendition = { photo = photo(values), destinationPath = output }
			local rendered = options.filterSettings(rendition, {})
			assert(files.copy(paths.child('tests', 'sample.jpg'), rendered))
			addSegments(rendered, segments or {})
			return { photo = rendition.photo, waitForRender = function() return true, rendered end }, {
				destinationPath = output,
				renditionIsDone = function(_, success, message) problem = not success and message or nil end,
			}
		end
	end
	Lightroom.inTask(Filter.postProcessRenderedPhotos, context, filterContext)
	cleanUp()
	if problem then
		check('export', false, problem)
	end
	return output, captions[#captions]
end

-- Returns the image's width and height, and how dark the darkest pixels above and below the photo are, from 0 to 1.
local function measure(path)
	-- The part of the border that is sure to hold no pixel of the photo.
	local strip = string.format('%dx%d+0+0', WIDTH, WIDTH * 0.03 - 4)
	local output = Lightroom.inTask(Process.magick, {
		'-read ' .. Process.magickQuote(path),
		"-format '%w %h ' -write info:-",
		"-format '%[fx:1-minima] '",
		"( +clone -gravity North -crop " .. strip .. " +repage -write info:- +delete )",
		"( +clone -gravity South -crop " .. strip .. " +repage -write info:- +delete )",
	}, path, 'ImageMagick could not read the result')
	local width, height, top, bottom = output:match('(%d+) (%d+) ([%d.e+-]+) ([%d.e+-]+)')
	return tonumber(width), tonumber(height), tonumber(top), tonumber(bottom)
end

local function checkImage(name, path, width, height, hasTopText)
	local actualWidth, actualHeight, top, bottom = measure(path)
	check(name, actualWidth == width and actualHeight == height and bottom > 0.5 and (top > 0.5) == (hasTopText or false),
		string.format('%s x %s, ink at the top %s, at the bottom %s', tostring(actualWidth), tostring(actualHeight),
			tostring(top), tostring(bottom)))
end

local input = paths.child(folder, 'sample.jpg')
files.copy(paths.child('tests', 'sample.jpg'), input)
check('lens guess is ' .. (WITH_GUESS and 'included' or 'left out'), LensGuess.isIncluded() == WITH_GUESS,
	LensGuess.isIncluded())
if WITH_GUESS then
	local estimate = Lightroom.inTask(LensGuess.estimate, photo {}, input)
	check('estimated focal length', estimate and math.abs(estimate / FOCAL - 1) < 0.15, estimate)
end

local path, caption = export { lens = '----', shutterSpeed = 1 / 1500 }
check('caption of a manual lens',
	caption == (WITH_GUESS and '14 Jun 2025, Viltrox 24mm, 1/1500s' or '14 Jun 2025, 1/1500s'), caption)
checkImage('original shape', path, WIDTH + 54, HEIGHT + 54)

path, caption = export({ lens = 'E PZ 16-50mm F3.5-5.6 OSS', focalLength = 24 },
	{ shape = 'square', leftText = [[50% & "quoted" it's \\ Тверь]] })
check('caption of a known lens', caption == '14 Jun 2025, Sony 16-50', caption)
checkImage('square shape and special characters', path, WIDTH + 54, WIDTH + 54)

path = export({ focalLength = 24, title = 'Room' }, { topLeftText = '{title}', topRightText = '{focal} mm' })
checkImage('text at the top', path, WIDTH + 54, HEIGHT + 54, true)

path, caption = export({ focalLength = 24, title = '*Room*' },
	{ topLeftText = '**{title}** & ***"it\'s"***', rightText = '**{focal}** mm, *50%*' })
check('styled caption', caption == '24 mm, 50%', caption)
checkImage('bold and italic', path, WIDTH + 54, HEIGHT + 54, true)

path, caption = export({ focalLength = 24 },
	{ rightText = '{exif:FocalPlaneXResolution}, {exif:focalplaneresolutionunit}[, {exif:WhiteBalance}]' })
check('EXIF tags', caption == '382.98, 3', caption)
checkImage('EXIF tags', path, WIDTH + 54, HEIGHT + 54)

local function xmp(body)
	return '<x:xmpmeta><rdf:RDF><rdf:Description>' .. body .. '</rdf:Description></rdf:RDF></x:xmpmeta>'
end
local long = xmp('<a:Long>' .. ('x'):rep(300) .. '</a:Long><a:Last>end</a:Last>')
local extension = 'http://ns.adobe.com/xmp/extension/\0' .. ('0'):rep(40)
path, caption = export({ focalLength = 24 }, { rightText = '{xmp:spektrafilm:Film}[, {xmp:a:Last}][, {xmp:a:None}]' }, {
	'http://ns.adobe.com/xap/1.0/\0' .. xmp '<spektrafilm:Film>Kodak Gold 200</spektrafilm:Film>',
	extension .. long:sub(1, 200), extension .. long:sub(201),
})
check('XMP properties', caption == 'Kodak Gold 200, end', caption)
checkImage('XMP properties', path, WIDTH + 54, HEIGHT + 54)
_, caption = export({ focalLength = 24 }, { rightText = 'a[, {xmp:a:None}]' })
check('photo without XMP', caption == 'a', caption)

local names = Fonts.names()
check('installed fonts', #names > 1, #names)
for index = 1, FONTS_TO_TRY do
	local name = names[math.ceil(index * #names / FONTS_TO_TRY)]
	local bordered = export({ focalLength = 24 }, { font = name })
	checkImage('font ' .. name, bordered, WIDTH + 54, HEIGHT + 54)
end

-- Returns whether a caption can be drawn with the font file at this path, and the message if not.
local function drawWithFont(fontPath)
	local plain = { { text = 'Text', style = 'plain' } }
	return pcall(Lightroom.inTask, render, {
		input = input, output = paths.child(folder, 'font.jpg'), shape = 'original', quality = 90,
		borderPercent = 3, textPercent = 1.5, textOffsetPercent = 0.75, fontPaths = { plain = fontPath },
		topLeftText = plain, topRightText = {}, leftText = plain, rightText = {},
	})
end

-- On Windows the separator before "new" makes a code as well.
local oddFont = paths.child(folder, "new 100%w & it's.ttf")
files.copy(Lightroom.inTask(Fonts.prepare, Fonts.DEFAULT, {}, folder).plain, oddFont)
local drawn, message = drawWithFont(oddFont)
check('font path with special characters', drawn, message)
drawn, message = drawWithFont(paths.child(folder, 'missing.ttf'))
check('unreadable font is an error', not drawn and message:find('with the chosen font', 1, true), message)

files.delete(folder)
print('All checks passed.')
