-- Runs the bundled programs. Everything here must be called inside a Lightroom task.

local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local Process = {}

function Process.pluginFile(...)
	local path = _PLUGIN.path
	for _, name in ipairs { ... } do
		path = LrPathUtils.child(path, name)
	end
	return path
end

local MAGICK = WIN_ENV
	and Process.pluginFile('imagemagick', 'win', 'magick.exe')
	or Process.pluginFile('imagemagick', 'mac', 'bin', 'magick')

local function shellQuote(text)
	if WIN_ENV then
		return '"' .. text .. '"'
	end
	return "'" .. text:gsub("'", [['\'']]) .. "'"
end

local function readIfExists(path)
	return LrFileUtils.exists(path) and LrFileUtils.readFile(path) or ''
end

-- Runs a program with its output going to outputPath, and returns that output.
-- Raises an error starting with failure when the program reports one.
function Process.run(command, outputPath, failure)
	local quoted = {}
	for index, argument in ipairs(command) do
		quoted[index] = shellQuote(argument)
	end
	local line = table.concat(quoted, ' ') .. ' > ' .. shellQuote(outputPath) .. ' 2>&1'
	if WIN_ENV then
		-- cmd.exe strips the outermost pair of quotes.
		line = '"' .. line .. '"'
	end

	local status = LrTasks.execute(line)
	local output = readIfExists(outputPath)
	if status ~= 0 then
		error(failure .. ' (exit code ' .. tostring(status) .. '). ' .. output, 0)
	end
	return output
end

-- Quotes one argument for an ImageMagick script.
function Process.magickQuote(text)
	return "'" .. text:gsub("'", [['"'"']]) .. "'"
end

-- Runs ImageMagick commands from a script file, because a command line can't hold every character on Windows.
-- The script and its messages are written next to basePath.
function Process.magick(lines, basePath, failure)
	local scriptPath = LrPathUtils.replaceExtension(basePath, 'mgk')
	local file = assert(io.open(scriptPath, 'wb'))
	-- Lightroom keeps every core busy during an export; more threads here make both slower.
	file:write('-limit thread 1\n', table.concat(lines, '\n'), '\n-exit\n')
	file:close()
	local output = Process.run({ MAGICK, '-script', scriptPath }, LrPathUtils.replaceExtension(basePath, 'log'), failure)
	-- ImageMagick draws with another font when it can't read the chosen one, and only warns about it.
	-- RenderType is the part of ImageMagick that gives this warning, whatever the language of the message.
	if output:find('/RenderType/', 1, true) then
		error(failure .. ' with the chosen font. ' .. output, 0)
	end
	return output
end

return Process
