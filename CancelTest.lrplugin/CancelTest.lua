-- Logs everything an export filter can see while an export runs, to find what changes when it is stopped.
-- Photos are copied unchanged, slowly, so that Lightroom gets ahead of the filter.

local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local SECONDS_PER_PHOTO = 4
local SECONDS_BETWEEN_CHECKS = 0.25
local LOG_PATH = LrPathUtils.child(_PLUGIN.path, 'log.txt')

local function openLog()
	local file = assert(io.open(LOG_PATH, 'a'))
	local start = LrDate.currentTime()
	file:write('\n===== new export =====\n')
	return function(...)
		local parts = {}
		for index = 1, select('#', ...) do
			parts[index] = tostring((select(index, ...)))
		end
		file:write(string.format('%7.2f  ', LrDate.currentTime() - start), table.concat(parts, ' '), '\n')
		file:flush()
	end
end

-- Logs the fields of an object, and those its metatable offers.
local function describe(log, name, object)
	log(name, 'is a', type(object))
	local function list(title, target)
		local success, problem = LrTasks.pcall(function()
			for key, value in pairs(target) do
				log('   ', title, key, '=', type(value) == 'string' and '(text)' or value)
			end
		end)
		if not success then
			log('   ', title, 'cannot be listed:', problem)
		end
	end
	list('field', object)
	local success, meta = LrTasks.pcall(function() return getmetatable(object) end)
	if success and type(meta) == 'table' then
		list('meta', meta)
		if type(meta.__index) == 'table' then
			list('index', meta.__index)
		end
	else
		log('    metatable:', meta)
	end
end

local function read(object, key)
	local success, value = LrTasks.pcall(function() return object[key] end)
	return success and tostring(value) or 'error: ' .. tostring(value)
end

local function postProcessRenderedPhotos(functionContext, filterContext)
	local log = openLog()
	local workFolder = LrFileUtils.chooseUniqueFileName(
		LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'), 'CancelTest'))
	LrFileUtils.createAllDirectories(workFolder)

	local running = true
	functionContext:addCleanupHandler(function()
		log('cleanup handler called')
		running = false
		LrFileUtils.delete(workFolder)
	end)

	local session = filterContext.sourceExportSession
	describe(log, 'functionContext', functionContext)
	describe(log, 'filterContext', filterContext)
	describe(log, 'sourceExportSession', session)

	local sources, targets = {}, filterContext.renditionsToSatisfy or {}
	log('photos in the export:', #targets)

	local renditions = filterContext:renditions {
		filterSettings = function(rendition)
			sources[#sources + 1] = rendition
			return LrPathUtils.child(workFolder, #sources .. '.jpg')
		end,
	}
	log('photos passed to filterSettings:', #sources)
	if sources[1] then
		describe(log, 'source rendition', sources[1])
	end
	if targets[1] then
		describe(log, 'target rendition', targets[1])
	end

	-- Logs each value only when it changes.
	LrTasks.startAsyncTask(function()
		local last = {}
		local function watch(name, value)
			if last[name] ~= value then
				log('WATCH', name, ':', last[name], '->', value)
				last[name] = value
			end
		end
		while running do
			local waiting = 0
			for index = 1, #sources do
				if LrFileUtils.exists(LrPathUtils.child(workFolder, index .. '.jpg')) then
					waiting = waiting + 1
				end
			end
			watch('rendered files waiting', waiting)
			for index, rendition in ipairs(sources) do
				watch('source ' .. index .. ' wasSkipped', read(rendition, 'wasSkipped'))
			end
			for index, rendition in ipairs(targets) do
				watch('target ' .. index .. ' wasSkipped', read(rendition, 'wasSkipped'))
			end
			LrTasks.sleep(SECONDS_BETWEEN_CHECKS)
		end
		log('watcher ended')
	end)

	-- Shows whether the photos Lightroom hasn't rendered yet are given up at once when the export is stopped.
	for index, rendition in ipairs(sources) do
		LrTasks.startAsyncTask(function()
			local success, rendered, message = LrTasks.pcall(function() return rendition:waitForRender() end)
			log('EARLY WAIT', index, 'call worked:', success, 'rendered:', rendered, 'message:', message)
		end)
	end

	local count = 0
	for source, target in renditions do
		count = count + 1
		log('LOOP', count, 'started')
		local rendered, path = source:waitForRender()
		log('LOOP', count, 'rendered:', rendered, 'message:', path)
		local message = not rendered and tostring(path) or nil
		if rendered then
			LrTasks.sleep(SECONDS_PER_PHOTO)
			local copied, problem = LrFileUtils.copy(path, target.destinationPath)
			LrFileUtils.delete(path)
			rendered = copied and true or false
			message = not copied and tostring(problem) or nil
			log('LOOP', count, 'copied:', copied, problem)
		end
		log('LOOP', count, 'renditionIsDone:', LrTasks.pcall(function()
			return target:renditionIsDone(rendered, message)
		end))
	end
	log('loop ended after', count, 'photos')
end

return {
	exportPresetFields = {},
	sectionForFilterInDialog = function(f)
		return {
			title = 'Cancel test',
			f:static_text { title = 'Copies each photo slowly and writes log.txt in the plug-in folder.' },
		}
	end,
	postProcessRenderedPhotos = postProcessRenderedPhotos,
}
