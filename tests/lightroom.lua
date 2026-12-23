-- Stand-ins for the parts of Lightroom the plugin uses, so its modules load outside Lightroom.
-- Run the tests from the folder that contains BorderAdder.lrplugin.

local HOME = os.getenv('HOME')
-- Lightroom doesn't offer this function to plug-ins.
os.getenv = nil

local Lightroom = {
	selectedPhotos = {},
	messages = {},
	executed = {},
}

_PLUGIN = { path = 'BorderAdder.lrplugin' }
WIN_ENV = false
package.path = _PLUGIN.path .. '/?.lua;' .. package.path

local function readFile(path)
	local file = assert(io.open(path, 'rb'))
	local content = file:read('*a')
	file:close()
	return content
end

-- Lightroom refuses to read metadata outside a task, so the stand-ins do too.
local taskDepth = 0

function Lightroom.inTask(action, ...)
	taskDepth = taskDepth + 1
	local results = { pcall(action, ...) }
	taskDepth = taskDepth - 1
	if not results[1] then
		error(results[2], 0)
	end
	return unpack and unpack(results, 2) or table.unpack(results, 2)
end

local pendingTasks = {}

function Lightroom.runPendingTasks()
	local tasks = pendingTasks
	pendingTasks = {}
	for _, task in ipairs(tasks) do
		Lightroom.inTask(task)
	end
end

local RAW_KEYS = {
	aperture = true, croppedDimensions = true, dateTimeOriginalISO8601 = true, exposureBias = true, focalLength = true,
	focalLength35mm = true, isoSpeedRating = true, isVideo = true, rating = true, shutterSpeed = true,
}
local FORMATTED_KEYS = {
	cameraMake = true, cameraModel = true, caption = true, city = true, copyright = true, country = true,
	creator = true, fileName = true, lens = true, location = true, stateProvince = true, title = true,
}

-- values holds metadata by Lightroom's key. photo.reads counts how often each key was read.
function Lightroom.photo(values)
	local photo = { reads = {}, readCount = 0 }
	local function reader(allowed, kind)
		return function(self, key)
			assert(self == photo, 'metadata must be read with a colon')
			assert(allowed[key], 'not a ' .. kind .. ' metadata key: ' .. tostring(key))
			assert(taskDepth > 0, 'metadata can only be read inside a task')
			photo.reads[key] = (photo.reads[key] or 0) + 1
			photo.readCount = photo.readCount + 1
			return values[key]
		end
	end
	photo.getRawMetadata = reader(RAW_KEYS, 'raw')
	photo.getFormattedMetadata = reader(FORMATTED_KEYS, 'formatted')
	return photo
end

local modules = {
	LrApplication = {
		activeCatalog = function()
			return { getTargetPhotos = function() return Lightroom.selectedPhotos end }
		end,
	},
	LrBinding = { kUnsupportedDirection = {} },
	LrDialogs = {
		message = function(title, text) table.insert(Lightroom.messages, { title = title, text = text }) end,
	},
	LrErrors = {
		throwUserError = function(message) error(message, 0) end,
	},
	LrFileUtils = {
		readFile = readFile,
		exists = function(path)
			if os.execute("test -d '" .. path .. "'") then return true end
			local file = io.open(path, 'rb')
			if file then file:close() end
			return file ~= nil
		end,
		chooseUniqueFileName = function(path) return path end,
		createAllDirectories = function() return true end,
		delete = function() return true end,
		copy = function() return true end,
		recursiveFiles = function(folder)
			local list = io.popen("find '" .. folder .. "' -type f 2>/dev/null")
			return list:lines()
		end,
	},
	LrPathUtils = {
		child = function(folder, name) return folder .. '/' .. name end,
		removeExtension = function(path) return (path:gsub('%.[^./]*$', '')) end,
		addExtension = function(path, extension) return path .. '.' .. extension end,
		replaceExtension = function(path, extension) return (path:gsub('%.[^./]*$', '')) .. '.' .. extension end,
		getStandardFilePath = function(name) return name == 'home' and HOME or '/nonexistent' end,
		extension = function(path) return path:match('%.([^./]*)$') end,
	},
	LrShell = { revealInShell = function() end },
	LrTasks = {
		pcall = pcall,
		startAsyncTask = function(task) table.insert(pendingTasks, task) end,
		execute = function(command)
			table.insert(Lightroom.executed, command)
			local result, _, code = os.execute(command)
			return code or result
		end,
	},
	LrView = {
		bind = function(binding) return { binding = binding } end,
		share = function(name) return { share = name } end,
	},
}

function import(name)
	return assert(modules[name], 'no stand-in for ' .. name)
end

Lightroom.modules = modules

-- A view factory whose views are plain tables: { kind = 'static_text', title = ... }.
Lightroom.viewFactory = setmetatable({
	control_spacing = function() return 8 end,
}, {
	__index = function(_, kind)
		return function(_, view)
			view.kind = kind
			return view
		end
	end,
})

return Lightroom
