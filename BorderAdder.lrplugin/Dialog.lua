-- The "Border and caption" section of the Export dialog.

local LrApplication = import 'LrApplication'
local LrBinding = import 'LrBinding'
local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrShell = import 'LrShell'
local LrTasks = import 'LrTasks'
local LrView = import 'LrView'

local Fields = require 'Fields'
local Fonts = require 'Fonts'
local LensGuess = require 'LensGuess'
local Names = require 'Names'
local Pattern = require 'Pattern'

local Dialog = {}

local PATTERN_WIDTH = 45

local function showFields()
	local lines = {
		'{field} is replaced by the photo\'s value. A part in [ ] is left out when a value in it is missing.',
		'**Two stars** make text bold, *one star* makes it italic.',
		'To show { } [ ] * or \\ as text, put \\ in front.',
		'',
	}
	for _, field in ipairs(Fields.list) do
		lines[#lines + 1] = '{' .. field.name .. (field.takesTag and ':Tag' or '') .. '}  ' .. field.help
	end
	LrDialogs.message('Caption fields', table.concat(lines, '\n'), 'info')
end

-- Loads what the preview needs from the first selected photo, once, because metadata can only be
-- read inside a task. Returns a function that turns a pattern into its preview.
local function startPreview(propertyTable, namesPath, manualLensesPath)
	local photo, names, manualLenses
	local status = 'Reading the selected photo...'

	-- Bindings watch this key, so changing it redraws the previews.
	propertyTable.previewLoaded = false
	LrTasks.startAsyncTask(function()
		local success, message = LrTasks.pcall(function()
			local selected = LrApplication.activeCatalog():getTargetPhotos()[1]
			if selected then
				local problem
				names, problem = Names.parse(LrFileUtils.readFile(namesPath), Fields.byName)
				if not names then
					error(problem, 0)
				end
				manualLenses = LensGuess.readLenses(manualLensesPath)
				photo = Fields.snapshot(selected)
			end
		end)
		status = success and 'Select a photo to see a preview.' or 'No preview: ' .. tostring(message)
		propertyTable.previewLoaded = true
	end)

	return function(text, unknownLens)
		local pattern, problem = Pattern.parse(text or '', Fields.byName)
		if not pattern then
			return problem
		elseif not photo then
			return status
		end
		local valueOf = Fields.reader(photo, {
			names = names,
			unknownLens = unknownLens,
			-- These need the exported picture, which doesn't exist yet.
			exif = function(tag) return '(' .. tag .. ' read on export)' end,
			xmp = function(name) return '(' .. name .. ' read on export)' end,
			guess = function() return LensGuess.applies(photo, manualLenses) and '(lens guessed on export)' end,
		})
		-- An unknown lens raises an error that says what to do, which is the right thing to show here.
		local success, captionOrProblem = pcall(Pattern.evaluate, pattern, valueOf)
		return success and Pattern.plainText(captionOrProblem) or captionOrProblem
	end
end

-- Fills the font menu in the background, because reading every installed font takes a moment.
local function startFontList(propertyTable)
	local function item(name)
		return { title = name, value = name }
	end
	propertyTable.fontItems = { item(propertyTable.font) }
	LrTasks.startAsyncTask(function()
		local items, listed = {}, false
		for _, name in ipairs(Fonts.names()) do
			items[#items + 1] = item(name)
			listed = listed or name == propertyTable.font
		end
		if not listed then
			table.insert(items, 1, { title = propertyTable.font .. ' (not installed)', value = propertyTable.font })
		end
		propertyTable.fontItems = items
	end)
end

function Dialog.section(f, propertyTable, namesPath, manualLensesPath)
	local bind = LrView.bind
	local labelWidth = LrView.share 'borderAdderLabelWidth'
	startFontList(propertyTable)
	local preview = startPreview(propertyTable, namesPath, manualLensesPath)

	local function label(title)
		return f:static_text { title = title, alignment = 'right', width = labelWidth }
	end

	local function percentRow(title, key, max)
		return f:row {
			label(title),
			f:edit_field { value = bind(key), min = 0, max = max, precision = 2, width_in_chars = 6 },
			f:static_text { title = '% of the longer side' },
		}
	end

	local function patternRow(title, key)
		return f:row {
			label(title),
			f:edit_field { value = bind(key), immediate = true, width_in_chars = PATTERN_WIDTH },
		}
	end

	local function previewRow(key)
		return f:row {
			label 'Preview:',
			f:static_text {
				title = bind {
					keys = { key, 'unknownLens', 'previewLoaded' },
					operation = function(_, values, fromTable)
						if not fromTable then
							return LrBinding.kUnsupportedDirection
						end
						return preview(values[key], values.unknownLens)
					end,
				},
				width_in_chars = PATTERN_WIDTH,
				height_in_lines = 2,
			},
		}
	end

	local function showFileButton(name, path)
		return f:push_button {
			title = 'Show ' .. name,
			action = function() LrShell.revealInShell(path) end,
		}
	end

	local lensRow = {
		label 'Lens not in the list:',
		f:popup_menu {
			value = bind 'unknownLens',
			items = {
				{ title = "Don't export the photo", value = 'skip' },
				{ title = 'Use its full name', value = 'fullName' },
				{ title = 'Leave it out', value = 'omit' },
			},
		},
		showFileButton('names.txt', namesPath),
	}
	if LensGuess.isIncluded() then
		lensRow[#lensRow + 1] = showFileButton('manual-lenses.txt', manualLensesPath)
	end

	return {
		title = 'Border and caption',
		bind_to_object = propertyTable,
		spacing = f:control_spacing(),

		f:row {
			label 'Shape:',
			f:popup_menu {
				value = bind 'shape',
				items = {
					{ title = 'Original', value = 'original' },
					{ title = 'Square', value = 'square' },
				},
			},
		},
		patternRow('Top left text:', 'topLeftText'),
		previewRow 'topLeftText',
		patternRow('Top right text:', 'topRightText'),
		previewRow 'topRightText',
		patternRow('Bottom left text:', 'leftText'),
		previewRow 'leftText',
		patternRow('Bottom right text:', 'rightText'),
		previewRow 'rightText',
		f:row {
			label '',
			f:push_button { title = 'Show available fields', action = showFields },
		},
		f:row(lensRow),
		f:row {
			label 'Font:',
			f:popup_menu { value = bind 'font', items = bind 'fontItems', width_in_chars = 30 },
		},
		percentRow('Border:', 'borderPercent', 50),
		percentRow('Text size:', 'textPercent', 10),
		percentRow('Text from edge:', 'textOffsetPercent', 50),
	}
end

return Dialog
