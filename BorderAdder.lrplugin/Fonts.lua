-- The fonts a caption can use: the bundled one and those installed on this computer.

local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'

local Process = require 'Process'
local Sfnt = require 'Sfnt'

local Fonts = {}

-- Matches the name inside the bundled file.
Fonts.DEFAULT = 'Courier New'

local BUNDLED = Process.pluginFile('COUR.TTF')
local EXTENSIONS = { ttf = true, otf = true, ttc = true, otc = true }

local function folders()
	local home = LrPathUtils.getStandardFilePath('home')
	if WIN_ENV then
		return {
			-- Windows and the user's folder are normally on the same drive.
			home:sub(1, 2) .. '\\Windows\\Fonts',
			home .. '\\AppData\\Local\\Microsoft\\Windows\\Fonts',
		}
	end
	return { home .. '/Library/Fonts', '/Library/Fonts', '/System/Library/Fonts' }
end

local function addFile(found, path)
	local file = io.open(path, 'rb')
	if not file then
		return
	end
	-- A damaged font is left out of the list; it shouldn't hide the others.
	local success, fonts = pcall(Sfnt.fonts, file)
	file:close()
	for _, font in ipairs(success and fonts or {}) do
		-- macOS hides fonts whose names start with a dot, because they are for its own use.
		if not found[font.name] and font.name:sub(1, 1) ~= '.' then
			found[font.name] = { path = path, offset = font.offset }
		end
	end
end

-- Returns a table of font name -> { path, offset }.
local function find()
	local found = {}
	addFile(found, BUNDLED)
	for _, folder in ipairs(folders()) do
		if LrFileUtils.exists(folder) then
			for path in LrFileUtils.recursiveFiles(folder) do
				if EXTENSIONS[(LrPathUtils.extension(path) or ''):lower()] then
					addFile(found, path)
				end
			end
		end
	end
	return found
end

-- Returns the names in alphabetical order.
function Fonts.names()
	local names = {}
	for name in pairs(find()) do
		names[#names + 1] = name
	end
	table.sort(names, function(a, b) return a:lower() < b:lower() end)
	return names
end

-- Returns the path of a file ImageMagick can use for this font, or nil if it isn't installed.
-- ImageMagick only sees the first font of a collection, so others are copied into workFolder.
function Fonts.prepare(name, workFolder)
	local font = find()[name]
	if not font or not font.offset then
		return font and font.path
	end
	local path = LrPathUtils.child(workFolder, 'font.ttf')
	local input, output = assert(io.open(font.path, 'rb')), assert(io.open(path, 'wb'))
	Sfnt.extract(input, font.offset, output)
	input:close()
	output:close()
	return path
end

return Fonts
