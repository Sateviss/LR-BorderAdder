-- Exports tests/sample.jpg with the bundled programs for this system.
-- From the folder that contains BorderAdder.lrplugin: texlua tests/programs.lua

package.path = 'tests/?.lua;' .. package.path
local Lightroom = require 'lightroom'

local Filter = require 'BorderAdderFilter'
local Fonts = require 'Fonts'
local LensGuess = require 'LensGuess'
local Process = require 'Process'
local Renderer = require 'Renderer'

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
	captions[#captions + 1] = job.rightText
	render(job)
end

-- Exports the sample once and returns the bordered file and its right caption.
local function export(values, settings)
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
			local rendered = options.filterSettings(nil, {})
			assert(files.copy(paths.child('tests', 'sample.jpg'), rendered))
			return { photo = photo(values), waitForRender = function() return true, rendered end }, {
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

-- Returns the image's width and height, and how dark the darkest pixel under the photo is, from 0 to 1.
local function measure(path, border)
	local output = Lightroom.inTask(Process.magick, {
		'-read ' .. Process.magickQuote(path),
		"-format '%w %h ' -write info:-",
		string.format('-gravity South -crop %dx%d+0+0 +repage', WIDTH, border - 4),
		"-format '%[fx:1-minima]\\n' -write info:-",
	}, path, 'ImageMagick could not read the result')
	local width, height, ink = output:match('(%d+) (%d+) ([%d.e+-]+)')
	return tonumber(width), tonumber(height), tonumber(ink)
end

local function checkImage(name, path, width, height)
	local actualWidth, actualHeight, ink = measure(path, WIDTH * 0.03)
	check(name, actualWidth == width and actualHeight == height and ink > 0.5,
		string.format('%s x %s, ink %s', tostring(actualWidth), tostring(actualHeight), tostring(ink)))
end

local input = paths.child(folder, 'sample.jpg')
files.copy(paths.child('tests', 'sample.jpg'), input)
local estimate = Lightroom.inTask(LensGuess.estimate, photo {}, input)
check('estimated focal length', estimate and math.abs(estimate / FOCAL - 1) < 0.15, estimate)

local path, caption = export { lens = '----', shutterSpeed = 1 / 1500 }
check('caption of a manual lens', caption == '14 Jun 2025, Viltrox 24mm, 1/1500s', caption)
checkImage('original shape', path, WIDTH + 54, HEIGHT + 54)

path, caption = export({ lens = 'E PZ 16-50mm F3.5-5.6 OSS', focalLength = 24 },
	{ shape = 'square', leftText = [[50% & "quoted" it's \\ Тверь]] })
check('caption of a known lens', caption == '14 Jun 2025, Sony 16-50', caption)
checkImage('square shape and special characters', path, WIDTH + 54, WIDTH + 54)

local names = Fonts.names()
check('installed fonts', #names > 1, #names)
for index = 1, FONTS_TO_TRY do
	local name = names[math.ceil(index * #names / FONTS_TO_TRY)]
	local bordered = export({ focalLength = 24 }, { font = name })
	checkImage('font ' .. name, bordered, WIDTH + 54, HEIGHT + 54)
end

files.delete(folder)
print('All checks passed.')
