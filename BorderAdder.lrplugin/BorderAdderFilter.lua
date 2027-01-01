-- The "Border and caption" step in Lightroom's Export dialog.

local LrErrors = import 'LrErrors'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local Dialog = require 'Dialog'
local Exif = require 'Exif'
local Fields = require 'Fields'
local Fonts = require 'Fonts'
local LensGuess = require 'LensGuess'
local Names = require 'Names'
local Pattern = require 'Pattern'
local Renderer = require 'Renderer'
local RenderQueue = require 'RenderQueue'
local Xmp = require 'Xmp'

local NAMES_PATH = LrPathUtils.child(_PLUGIN.path, 'names.txt')
local MANUAL_LENSES_PATH = LrPathUtils.child(_PLUGIN.path, 'manual-lenses.txt')

-- The settings that hold a caption, and what messages call them.
local CAPTIONS = {
	{ key = 'topLeftText', title = 'The top left text' },
	{ key = 'topRightText', title = 'The top right text' },
	{ key = 'leftText', title = 'The bottom left text' },
	{ key = 'rightText', title = 'The bottom right text' },
}

local exportPresetFields = {
	{ key = 'shape', default = 'original' },
	{ key = 'topLeftText', default = '' },
	{ key = 'topRightText', default = '' },
	{ key = 'leftText', default = 'example.com/photography' },
	{ key = 'rightText', default = '{date}[, {lens}][, {shutter}s][, f{aperture}]' },
	{ key = 'unknownLens', default = 'skip' },
	{ key = 'font', default = Fonts.DEFAULT },
	{ key = 'borderPercent', default = 3 },
	{ key = 'textPercent', default = 1.5 },
	{ key = 'textOffsetPercent', default = 0.75 },
}

local function sectionForFilterInDialog(f, propertyTable)
	return Dialog.section(f, propertyTable, NAMES_PATH, MANUAL_LENSES_PATH)
end

local function checkSettings(settings)
	if settings.LR_format ~= 'JPEG' then
		LrErrors.throwUserError('BorderAdder only works with JPEG exports. Set Image Format to JPEG under File Settings.')
	end
	if settings.LR_jpeg_useLimitSize then
		LrErrors.throwUserError('BorderAdder cannot keep to a file size limit. Turn off Limit File Size under File Settings.')
	end
end

-- Returns a table of setting -> pattern.
local function parsePatterns(settings)
	local patterns = {}
	for _, caption in ipairs(CAPTIONS) do
		local pattern, problem = Pattern.parse(settings[caption.key] or '', Fields.byName)
		if not pattern then
			LrErrors.throwUserError(caption.title .. ' cannot be used. ' .. problem
				.. ' Correct it under Border and caption in the Export dialog.')
		end
		patterns[caption.key] = pattern
	end
	return patterns
end

local function readNames()
	local names, problem = Names.parse(LrFileUtils.readFile(NAMES_PATH), Fields.byName)
	if not names then
		LrErrors.throwUserError(problem .. ' Correct it in the BorderAdder plug-in folder.')
	end
	return names
end

-- job holds what stays the same for every photo of the export.
local function addBorder(photo, renderedPath, destinationPath, job)
	if photo:getRawMetadata('isVideo') then
		error('BorderAdder only works with photos.', 0)
	end

	local settings = job.settings
	local valueOf = Fields.reader(photo, {
		names = job.names,
		unknownLens = settings.unknownLens,
		exif = Exif.reader(renderedPath),
		xmp = Xmp.reader(renderedPath),
		guess = function() return LensGuess.forPhoto(photo, renderedPath, job.manualLenses) end,
	})

	local borderedPath = LrPathUtils.addExtension(LrPathUtils.removeExtension(renderedPath) .. '-bordered', 'jpg')
	local drawing = {
		input = renderedPath,
		output = borderedPath,
		shape = settings.shape,
		borderPercent = settings.borderPercent,
		fontPaths = job.fontPaths,
		textPercent = settings.textPercent,
		textOffsetPercent = settings.textOffsetPercent,
		quality = math.floor(settings.LR_jpeg_quality * 100 + 0.5),
	}
	for key, pattern in pairs(job.patterns) do
		drawing[key] = Pattern.evaluate(pattern, valueOf)
	end
	Renderer.render(drawing)

	-- By now Lightroom has settled what to do about existing files, so one still here is to be replaced.
	if LrFileUtils.exists(destinationPath) then
		LrFileUtils.delete(destinationPath)
	end
	local copied, message = LrFileUtils.copy(borderedPath, destinationPath)
	if not copied then
		error('Could not save ' .. destinationPath .. ': ' .. tostring(message), 0)
	end
	LrFileUtils.delete(renderedPath)
	LrFileUtils.delete(borderedPath)
end

local function postProcessRenderedPhotos(functionContext, filterContext)
	local settings = filterContext.propertyTable
	checkSettings(settings)
	local job = {
		settings = settings,
		patterns = parsePatterns(settings),
		names = readNames(),
		manualLenses = LensGuess.readLenses(MANUAL_LENSES_PATH),
	}

	local workFolder = LrFileUtils.chooseUniqueFileName(
		LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'), 'BorderAdder'))
	LrFileUtils.createAllDirectories(workFolder)
	functionContext:addCleanupHandler(function() LrFileUtils.delete(workFolder) end)

	local styles = {}
	for _, pattern in pairs(job.patterns) do
		Pattern.collectStyles(pattern, styles)
	end
	local problem
	job.fontPaths, problem = Fonts.prepare(settings.font, styles, workFolder)
	if not job.fontPaths then
		LrErrors.throwUserError(problem .. ' Choose another one under Border and caption in the Export dialog.')
	end

	local queue = RenderQueue.new(workFolder)
	local count = 0
	local renditionOptions = {
		filterSettings = function(rendition, exportSettings)
			-- The photo is saved as JPEG twice, so the first save is at full quality.
			-- The quality chosen in the dialog applies to the bordered file.
			exportSettings.LR_jpeg_quality = 1
			count = count + 1
			local path = LrPathUtils.child(workFolder, count .. '.jpg')
			-- Videos aren't rendered to this path.
			if not rendition.photo:getRawMetadata('isVideo') then
				queue:add(rendition, path)
			end
			return path
		end,
	}

	for sourceRendition, renditionToSatisfy in filterContext:renditions(renditionOptions) do
		local success, pathOrMessage = queue:wait(sourceRendition, renditionToSatisfy)
		if success then
			success, pathOrMessage = LrTasks.pcall(addBorder, sourceRendition.photo, pathOrMessage,
				renditionToSatisfy.destinationPath, job)
		end
		renditionToSatisfy:renditionIsDone(success, not success and tostring(pathOrMessage) or nil)
	end
end

return {
	exportPresetFields = exportPresetFields,
	sectionForFilterInDialog = sectionForFilterInDialog,
	postProcessRenderedPhotos = postProcessRenderedPhotos,
}
