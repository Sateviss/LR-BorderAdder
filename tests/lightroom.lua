-- Stand-ins for the parts of Lightroom the plugin uses, so its modules load outside Lightroom.
-- Run the tests from the folder that contains BorderAdder.lrplugin.

local WINDOWS = package.config:sub(1, 1) == '\\'
local SEPARATOR = WINDOWS and '\\' or '/'
local HOME = os.getenv(WINDOWS and 'USERPROFILE' or 'HOME')
-- Lightroom doesn't offer this function to plug-ins.
os.getenv = nil

local Lightroom = {
	selectedPhotos = {},
	messages = {},
	executed = {},
}

_PLUGIN = { path = 'BorderAdder.lrplugin' }
WIN_ENV = WINDOWS
package.path = _PLUGIN.path .. '/?.lua;' .. package.path

local function readFile(path)
	local file = assert(io.open(path, 'rb'))
	local content = file:read('*a')
	file:close()
	return content
end

-- Runs a command that is written differently for each system, and returns whether it worked.
local function shell(windows, mac, ...)
	local result = os.execute((WINDOWS and windows or mac):format(...))
	return result == true or result == 0
end

-- File operations that really happen. The plain stand-ins below leave the disk alone.
Lightroom.realFiles = {
	createAllDirectories = function(path) return shell('mkdir "%s"', 'mkdir -p "%s"', path) end,
	copy = function(from, to) return shell('copy /y "%s" "%s" >nul', 'cp "%s" "%s"', from, to) end,
	delete = function(path)
		return os.remove(path) or shell('rmdir /s /q "%s"', 'rm -r "%s"', path)
	end,
	files = function(folder)
		return io.popen((WINDOWS and 'dir /b /a-d "%s" 2>nul' or 'ls "%s"'):format(folder)):lines()
	end,
}

-- The time moves only when the plug-in sleeps.
local now = 0

-- Lightroom refuses to read metadata outside a task, so the stand-ins do too.
local taskDepth = 0

function Lightroom.inTask(action, ...)
	taskDepth = taskDepth + 1
	local results = { pcall(action, ...) }
	taskDepth = taskDepth - 1
	if not results[1] then
		error(results[2], 0)
	end
	-- Lua 5.1 and later versions keep this function in different places.
	return (unpack or table.unpack)(results, 2)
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
	LrDate = { currentTime = function() return now end },
	LrDialogs = {
		message = function(title, text) table.insert(Lightroom.messages, { title = title, text = text }) end,
	},
	LrErrors = {
		throwUserError = function(message) error(message, 0) end,
	},
	LrFileUtils = {
		readFile = readFile,
		exists = function(path)
			local file = io.open(path, 'rb')
			if file then
				file:close()
				return true
			end
			return shell('if not exist "%s" exit 1', 'test -e "%s"', path)
		end,
		chooseUniqueFileName = function(path) return path end,
		createAllDirectories = function() return true end,
		delete = function() return true end,
		copy = function() return true end,
		files = function() return function() end end,
		recursiveFiles = function(folder)
			local command = WINDOWS and 'dir /s /b /a-d "%s" 2>nul' or 'find "%s" -type f 2>/dev/null'
			return io.popen(command:format(folder)):lines()
		end,
	},
	LrPathUtils = {
		child = function(folder, name) return folder .. SEPARATOR .. name end,
		removeExtension = function(path) return (path:gsub('%.[^./\\]*$', '')) end,
		addExtension = function(path, extension) return path .. '.' .. extension end,
		replaceExtension = function(path, extension) return (path:gsub('%.[^./\\]*$', '')) .. '.' .. extension end,
		getStandardFilePath = function(name) return name == 'home' and HOME or '/nonexistent' end,
		leafName = function(path) return path:match('[^/\\]*$') end,
		extension = function(path) return path:match('%.([^./\\]*)$') end,
	},
	LrShell = { revealInShell = function() end },
	LrTasks = {
		pcall = pcall,
		startAsyncTask = function(task) table.insert(pendingTasks, task) end,
		sleep = function(seconds)
			now = now + seconds
			Lightroom.runPendingTasks()
		end,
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
