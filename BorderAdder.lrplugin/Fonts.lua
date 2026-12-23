-- The fonts a caption can use: the bundled one and those installed on this computer.

local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'

local Process = require 'Process'
local Sfnt = require 'Sfnt'

local Fonts = {}

-- Matches the name inside the bundled file.
Fonts.DEFAULT = 'Courier New'

local BUNDLED = Process.pluginFile('COUR.TTF')
-- The lightest weight that counts as bold, and the usual one.
local SEMIBOLD, BOLD = 600, 700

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
			font.path = path
			found[font.name] = font
		end
	end
end

-- Returns a table of font name -> what Sfnt.fonts returns, with the path of its file.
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

-- Returns the font of the same family that comes closest to the style, or nil if the family has none.
local function variant(found, base, style)
	if style == 'plain' then
		return base
	end
	local italic = base.italic or style:find('italic') ~= nil
	local bold = style:find('bold') ~= nil
	local wanted = bold and BOLD or base.weight
	local lightest = bold and math.max(SEMIBOLD, base.weight) or 0

	local best
	for _, font in pairs(found) do
		if font.family == base.family and font.width == base.width and font.italic == italic
			and font.weight >= lightest then
			local distance = math.abs(font.weight - wanted)
			-- The name settles ties, so that every export picks the same font.
			if not best or distance < best.distance or distance == best.distance and font.name < best.font.name then
				best = { font = font, distance = distance }
			end
		end
	end
	return best and best.font
end

-- ImageMagick only sees the first font of a collection, so others are copied into workFolder.
local function usableFile(font, style, workFolder)
	if not font.offset then
		return font.path
	end
	local path = LrPathUtils.child(workFolder, 'font ' .. style .. '.ttf')
	local input, output = assert(io.open(font.path, 'rb')), assert(io.open(path, 'wb'))
	Sfnt.extract(input, font.offset, output)
	input:close()
	output:close()
	return path
end

-- styles has the needed styles as keys; plain is always included.
-- Returns a table of style -> path of a font file for ImageMagick, or nil and what is wrong.
function Fonts.prepare(name, styles, workFolder)
	local found = find()
	local base = found[name]
	if not base then
		return nil, string.format('The font "%s" is not installed on this computer.', tostring(name))
	end
	local paths = { plain = usableFile(base, 'plain', workFolder) }
	for style in pairs(styles) do
		local font = variant(found, base, style)
		if not font then
			return nil, string.format('The font "%s" has no %s style on this computer.', name, style)
		end
		paths[style] = usableFile(font, style, workFolder)
	end
	return paths
end

return Fonts
