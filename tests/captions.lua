-- Compares the default right caption with the original Python script's caption for real photos.
-- From the folder that contains BorderAdder.lrplugin: texlua tests/captions.lua
-- Only reads the photos. Does nothing on a computer that doesn't have them.

local PICTURES = os.getenv('HOME') .. '/Pictures'

package.path = 'tests/?.lua;' .. package.path
local Lightroom = require 'lightroom'

local Fields = require 'Fields'
local Names = require 'Names'
local Pattern = require 'Pattern'
local Filter = require 'BorderAdderFilter'

local SCRIPT_FOLDER = PICTURES .. '/WindowsPictures/BorderAdder'
local PYTHON = SCRIPT_FOLDER .. '/venv_mac/bin/python'
local PHOTO_FOLDERS = { SCRIPT_FOLDER .. '/BorderAdderOutput', PICTURES .. '/Lightroom Export' }

local function quote(text)
	return "'" .. text:gsub("'", [['\'']]) .. "'"
end

local function run(command)
	local result = os.execute(command)
	return result == true or result == 0
end

for _, path in ipairs { SCRIPT_FOLDER .. '/addBorder.py', PYTHON, PHOTO_FOLDERS[1], PHOTO_FOLDERS[2] } do
	if not run('test -e ' .. quote(path)) then
		print('Skipped: ' .. path .. ' is missing.')
		os.exit(0)
	end
end

local defaults = {}
for _, field in ipairs(Filter.exportPresetFields) do
	defaults[field.key] = field.default
end
local pattern = assert(Pattern.parse(defaults.rightText, Fields.byName))
local names = assert(Names.parse(import('LrFileUtils').readFile('BorderAdder.lrplugin/names.txt'), Fields.byName))

-- Lightroom stores the exposure time as a logarithm with six decimals.
local function asLightroomStores(seconds)
	local logarithm = -math.log(seconds) / math.log(2)
	return 2 ^ -(math.floor(logarithm * 1e6 + 0.5) / 1e6)
end

local function newCaption(date, lens, exposure, fNumber)
	local seconds = tonumber(exposure)
	local photo = Lightroom.photo {
		dateTimeOriginalISO8601 = date ~= '' and date or nil,
		lens = lens,
		shutterSpeed = seconds and seconds > 0 and asLightroomStores(seconds) or nil,
		aperture = tonumber(fNumber),
	}
	local valueOf = Fields.reader(photo, { names = names, unknownLens = defaults.unknownLens })
	return pcall(Lightroom.inTask, function() return Pattern.plainText(Pattern.evaluate(pattern, valueOf)) end)
end

local listPath = os.tmpname()
local listed = run(table.concat({ quote(PYTHON), 'tests/captions.py', quote(SCRIPT_FOLDER), quote(listPath),
	quote(PHOTO_FOLDERS[1]), quote(PHOTO_FOLDERS[2]) }, ' '))

local counts = { caption = 0, error = 0, incomplete = 0 }
local differences = 0
for line in io.lines(listPath) do
	local path, kind, original, date, lens, exposure, fNumber =
		line:match('^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$')
	assert(path, 'unexpected line: ' .. line)
	counts[kind] = counts[kind] + 1
	local success, caption = newCaption(date, lens, exposure, fNumber)
	-- Where the original stopped with an error, the plugin must refuse the photo as well.
	local same
	if kind == 'caption' then
		same = success and caption == original
	else
		same = kind == 'error' and not success
	end
	if not same then
		differences = differences + 1
		print(string.format('%s\n  original: %s (%s)\n  plugin:   %s', path, original, kind, tostring(caption)))
	end
end
os.remove(listPath)

print(string.format('%d captions, %d refused by the original, %d incomplete in the original; %d differences',
	counts.caption, counts.error, counts.incomplete, differences))
os.exit(listed and differences == 0 and 0 or 1)
