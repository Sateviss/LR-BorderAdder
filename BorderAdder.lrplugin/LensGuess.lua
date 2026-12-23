-- Guesses which manual lens took a photo, from how much of the scene the picture shows.

local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'

local Process = require 'Process'

local LensGuess = {}

local ESTIMATOR = WIN_ENV
	and Process.pluginFile('lens-estimator', 'win', 'focal.exe')
	or Process.pluginFile('lens-estimator', 'mac', 'focal')
local MODEL = Process.pluginFile('lens-estimator', 'litecalib_vits.onnx')

-- What the model expects: about this many pixels, sides in multiples of 14, and no longer than 2:1.
-- Of a longer photo it sees the middle.
local MODEL_PIXELS = 102400
local MODEL_STEP = 14
local MODEL_MAX_ASPECT = 2

-- How estimates scatter around the true focal length, as the mean and spread of ln(estimate / true).
-- Measured on 235 photos with known focal lengths. Long lenses are often estimated too short.
local ERROR_WIDE = { focal = 24.2, mean = 0.026, spread = 0.157 }
local ERROR_LONG = { focal = 52.6, mean = -0.165, spread = 0.282 }

-- A lens is used only if it is this likely compared with the others in the list...
local MIN_PROBABILITY = 0.85
-- ...and the estimate is within this many spreads of what the lens usually gives.
local MAX_SPREADS = 2.5

-- EXIF units of the sensor resolution, in mm.
local RESOLUTION_UNITS = { ['2'] = 25.4, ['3'] = 10 }

local function round(number)
	return math.floor(number + 0.5)
end

-- The plug-in also comes in a small version without the lens estimator and the list of manual lenses.
function LensGuess.isIncluded()
	return LrFileUtils.exists(MODEL) ~= false
end

-- Returns a list of { name, focal }.
function LensGuess.parseLenses(text)
	local lenses = {}
	for line in text:gmatch('[^\r\n]+') do
		if not line:match('^[ \t]*#') then
			local name, focal = line:match('^[ \t]*(.-)[ \t]*=[ \t]*([%d.]+)')
			focal = tonumber(focal)
			if focal and focal > 0 and name ~= '' then
				lenses[#lenses + 1] = { name = name, focal = focal }
			end
		end
	end
	return lenses
end

-- Returns the lenses to choose from, which are none in the version that can't guess.
function LensGuess.readLenses(path)
	return LensGuess.isIncluded() and LensGuess.parseLenses(LrFileUtils.readFile(path)) or {}
end

-- A camera that recorded the focal length had a lens it could talk to, so it wasn't a manual one.
function LensGuess.applies(photo, lenses)
	return #lenses > 0 and (photo:getRawMetadata('focalLength') or 0) == 0
end

local function errorModel(focal)
	local position = math.log(focal / ERROR_WIDE.focal) / math.log(ERROR_LONG.focal / ERROR_WIDE.focal)
	position = math.max(0, math.min(1, position))
	return ERROR_WIDE.mean + position * (ERROR_LONG.mean - ERROR_WIDE.mean),
		ERROR_WIDE.spread + position * (ERROR_LONG.spread - ERROR_WIDE.spread)
end

-- Returns the name of the lens that best explains the estimated focal length, or nil if none does so well.
function LensGuess.bestFit(estimate, lenses)
	local total, best = 0, nil
	for _, lens in ipairs(lenses) do
		local mean, spread = errorModel(lens.focal)
		local spreads = math.abs(math.log(estimate / lens.focal) - mean) / spread
		local likelihood = math.exp(-spreads * spreads / 2) / spread
		total = total + likelihood
		if not best or likelihood > best.likelihood then
			best = { name = lens.name, likelihood = likelihood, spreads = spreads }
		end
	end
	if best and best.spreads <= MAX_SPREADS and best.likelihood / total >= MIN_PROBABILITY then
		return best.name
	end
end

-- Returns the image's width and height, and the size of one sensor pixel in mm (nil if EXIF doesn't say).
local function readImage(imagePath, basePath)
	local output = Process.magick({
		'-ping -read ' .. Process.magickQuote(imagePath),
		"-format '%w %h %[EXIF:FocalPlaneXResolution] %[EXIF:FocalPlaneResolutionUnit]\\n' -write info:-",
	}, basePath, 'ImageMagick could not read the photo')
	local width, height, over, under, unit = output:match('(%d+) (%d+) (%d+)/(%d+) (%d)')
	if not width or tonumber(over) == 0 or not RESOLUTION_UNITS[unit] then
		return nil
	end
	return tonumber(width), tonumber(height), RESOLUTION_UNITS[unit] * tonumber(under) / tonumber(over)
end

-- Returns the estimated focal length in mm, or nil when the photo can't be judged.
function LensGuess.estimate(photo, imagePath)
	local basePath = LrPathUtils.removeExtension(imagePath) .. '-lens.rgb'
	local width, height, pixelSize = readImage(imagePath, basePath)
	if not width then
		return nil
	end

	-- The size the model sees, and the centred part of the photo with exactly that shape.
	local aspect = math.max(1 / MODEL_MAX_ASPECT, math.min(MODEL_MAX_ASPECT, width / height))
	local modelWidth = round(math.sqrt(MODEL_PIXELS * aspect) / MODEL_STEP) * MODEL_STEP
	local modelHeight = round(math.sqrt(MODEL_PIXELS / aspect) / MODEL_STEP) * MODEL_STEP
	local scale = math.min(width / modelWidth, height / modelHeight)
	local partWidth, partHeight = round(modelWidth * scale), round(modelHeight * scale)
	Process.magick({
		'-read ' .. Process.magickQuote(imagePath),
		string.format('-gravity Center -crop %dx%d+0+0 +repage', partWidth, partHeight),
		string.format("-filter Catrom -resize '%dx%d!' -colorspace sRGB -alpha off -depth 8", modelWidth, modelHeight),
		'-write ' .. Process.magickQuote('rgb:' .. basePath),
	}, basePath, 'ImageMagick could not prepare the photo for the lens guess')

	local output = Process.run({ ESTIMATOR, MODEL, basePath, tostring(modelWidth), tostring(modelHeight) },
		LrPathUtils.replaceExtension(basePath, 'txt'), 'The lens estimator failed')
	local focalPixels = tonumber(output:match('focal_px=([%d.]+)'))
	if not focalPixels then
		return nil
	end

	-- Back to pixels of the original photo: undo the model's resize, then the export's.
	local cropped = photo:getRawMetadata('croppedDimensions')
	local exportScale = math.max(cropped.width, cropped.height) / math.max(width, height)
	return focalPixels * scale * exportScale * pixelSize
end

-- imagePath is the exported photo before the border is added. Returns a lens name or nil.
function LensGuess.forPhoto(photo, imagePath, lenses)
	if not LensGuess.applies(photo, lenses) then
		return nil
	end
	local estimate = LensGuess.estimate(photo, imagePath)
	return estimate and LensGuess.bestFit(estimate, lenses)
end

return LensGuess
