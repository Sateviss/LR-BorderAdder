-- Decides when a photo that Lightroom has rendered may be saved.
--
-- Lightroom renders ahead of the plug-in, and doesn't tell an export filter that the export was stopped: it only
-- stops rendering. So while photos remain to be rendered, each one that Lightroom finishes allows one to be saved.

local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local RenderQueue = {}
RenderQueue.__index = RenderQueue

local SECONDS_BETWEEN_CHECKS = 0.1
-- After this long without a newly rendered photo, the export counts as stopped.
RenderQueue.PATIENCE = 120

-- folder is where Lightroom saves the rendered photos.
function RenderQueue.new(folder)
	return setmetatable({
		folder = folder,
		-- The file names of photos still to be rendered, and the name for each destination.
		unrendered = {},
		names = {},
		rendered = 0,
		-- How many photos were rendered when the last one was allowed to be saved.
		renderedAtSave = 0,
		lastActivity = LrDate.currentTime(),
	}, RenderQueue)
end

-- Registers a photo that Lightroom is going to render to this path.
function RenderQueue:add(rendition, path)
	local name = LrPathUtils.leafName(path)
	self.names[rendition.destinationPath] = name
	self.unrendered[name] = true
end

function RenderQueue:markRendered(name)
	if name and self.unrendered[name] then
		self.unrendered[name] = nil
		self.rendered = self.rendered + 1
		self.lastActivity = LrDate.currentTime()
	end
end

function RenderQueue:findRendered()
	for path in LrFileUtils.files(self.folder) do
		self:markRendered(LrPathUtils.leafName(path))
	end
end

function RenderQueue:maySave()
	return next(self.unrendered) == nil or self.rendered > self.renderedAtSave
end

-- Waits until the photo may be saved. Returns true and the path of the rendered file, or false and what is wrong.
function RenderQueue:wait(source, target)
	if self.saving then
		-- The time spent on saving the last photo says nothing about Lightroom.
		self.saving = false
		self.lastActivity = LrDate.currentTime()
	end

	-- After a stop, waitForRender never returns for a photo that isn't rendered, so it gets a task of its own.
	local result
	LrTasks.startAsyncTask(function()
		local worked, success, pathOrMessage = LrTasks.pcall(function() return source:waitForRender() end)
		if worked then
			result = { success = success, pathOrMessage = pathOrMessage }
		else
			result = { success = false, pathOrMessage = success }
		end
	end)

	while true do
		LrTasks.sleep(SECONDS_BETWEEN_CHECKS)
		self:findRendered()
		if result then
			-- A photo that failed has no file, but Lightroom is done with it.
			self:markRendered(self.names[target.destinationPath])
			if not result.success then
				return false, result.pathOrMessage
			elseif self:maySave() then
				self.renderedAtSave = self.rendered
				self.saving = true
				return true, result.pathOrMessage
			end
		end
		if LrDate.currentTime() - self.lastActivity > RenderQueue.PATIENCE then
			return false, string.format('The export was stopped, or Lightroom needs more than %d seconds to render a photo.',
				RenderQueue.PATIENCE)
		end
	end
end

return RenderQueue
