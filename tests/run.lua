-- Unit tests. From the folder that contains BorderAdder.lrplugin: texlua tests/run.lua

package.path = 'tests/?.lua;' .. package.path
local Lightroom = require 'lightroom'

local Exif = require 'Exif'
local Xmp = require 'Xmp'
local Fields = require 'Fields'
local LensGuess = require 'LensGuess'
local Names = require 'Names'
local Pattern = require 'Pattern'
local Renderer = require 'Renderer'
local Fonts = require 'Fonts'
local RenderQueue = require 'RenderQueue'
local Filter = require 'BorderAdderFilter'

-- Whether the plug-in is the version that guesses lenses. The tests cover both.
local guessIncluded = true
LensGuess.isIncluded = function() return guessIncluded end

local passed, failed = 0, 0

local function check(name, actual, expected)
	if actual == expected then
		passed = passed + 1
	else
		failed = failed + 1
		print(string.format('FAILED %s\n  expected: %s\n  actual:   %s', name, tostring(expected), tostring(actual)))
	end
end

local function contains(name, text, part)
	check(name .. ' (contains "' .. part .. '")', tostring(text):find(part, 1, true) ~= nil, true)
end

local NAMES = assert(Names.parse('# comment = no\n[lens]\n Long Lens = Short \nQuiet Lens =\r\nКириллица Р = Р х\n'
	.. ' [camera] \r\nILCE-1 = Sony = One\nILCE-2 =\nShort = wrong\n\n[rating]\n5 = five stars\n[date]\n1 Jan 2000 = millennium\n'
	.. '[lensfull]\nLate Lens = Later\n[lens]\nLate Lens = Late', Fields.byName))

local function caption(pattern, values, options)
	local parsed = assert(Pattern.parse(pattern, Fields.byName))
	local photo = Lightroom.photo(values or {})
	options = options or {}
	options.names = options.names or NAMES
	options.unknownLens = options.unknownLens or 'skip'
	return Pattern.plainText(Lightroom.inTask(Pattern.evaluate, parsed, Fields.reader(photo, options))), photo
end

local function problem(pattern)
	local parsed, message = Pattern.parse(pattern, Fields.byName)
	return parsed == nil and message or 'no error'
end

-- The language, with made-up fields.
do
	local fields = { a = {}, b = {}, none = {}, f = { defaultFormat = 'default' } }
	local values = { a = 'A', b = 'B' }
	local function run(pattern)
		return Pattern.plainText(Pattern.evaluate(assert(Pattern.parse(pattern, fields)), function(name, format)
			return name == 'f' and '<' .. format .. '>' or values[name]
		end))
	end
	-- Writes each run as its text and the first letters of its style, like "A:p B:bi".
	local function styled(pattern)
		local parts = {}
		for index, item in ipairs(Pattern.evaluate(assert(Pattern.parse(pattern, fields)), function(name)
			return values[name]
		end)) do
			parts[index] = item.text .. ':' .. item.style:gsub('(%a)%a* ?', '%1')
		end
		return table.concat(parts, '|')
	end
	check('empty', run '', '')
	check('literal', run 'plain, 100% & text', 'plain, 100% & text')
	check('Cyrillic literal', run 'Фото {a}', 'Фото A')
	check('fields', run '{a}-{b}', 'A-B')
	check('missing outside a group', run 'x{none}y', 'xy')
	check('group kept', run '{a}[, {b}]', 'A, B')
	check('group dropped', run '{a}[, {none}]', 'A')
	check('no leading separator after a missing start', run '{none}[, {none}][, {a}][, {b}]', 'A, B')
	check('no leading separator from a nested group', run '{none}[[, {a}]]', 'A')
	check('nested separator kept after text', run '{a}[[, {b}]]', 'A, B')
	check('separator of a group with no fields before it kept', run 'x[, {a}]', 'x, A')
	check('one missing field drops the group', run '[{a} {none} {b}]', '')
	check('group without fields', run '[plain]', 'plain')
	check('empty group', run 'x[]y', 'xy')
	check('dropped inner group keeps the outer', run '[{a}[ {none}]!]', 'A!')
	check('dropped outer group drops the inner', run '[{none}[{a}]]', '')
	check('group with only a dropped group', run '[x[{none}]]', 'x')
	check('deep nesting', run '[[[{a}]]]', 'A')
	check('escapes', run [[\{a\} \[b\] \\]], [[{a} [b] \]])
	check('escaped backslash before a field', run [[\\{a}]], [[\A]])
	check('literal backslashes', run [[C:\dir\n \]], [[C:\dir\n \]])
	check('default format', run '{f}', '<default>')
	check('format splits at the first colon', run '{f:HH:mm}', '<HH:mm>')
	check('empty format is the default', run '{f:}', '<default>')
	check('brackets in a format', run '{f:[x]}', '<[x]>')
	check('escaped brace in a format', run [[{f:\}x}]], '<}x>')

	check('no styles', styled 'x {a}', 'x A:p')
	check('nothing', styled '{none}', '')
	check('bold', styled '**{a}**', 'A:b')
	check('styles', styled 'x **{a}** *y* ***z***', 'x :p|A:b| :p|y:i| :p|z:bi')
	check('italic inside bold', styled '**a *b* c**', 'a :b|b:bi| c:b')
	check('both end together', styled '**a *b***', 'a :b|b:bi')
	check('italic, then bold', styled '*a***b**', 'a:i|b:b')
	check('style around a part', styled '{a}**[, {b}]**', 'A:p|, B:b')
	check('style inside a part', styled '{a}[, **{b}**]', 'A, :p|B:b')
	check('dropped part', styled '{a}[, **{none}**] x', 'A x:p')
	check('no leading separator in styled text', styled '{none}[**, ***{a}*]', 'A:i')
	check('escaped star', styled [[\*{a}\* **\***]], '*A* :p|*:b')
	values.a = '*A* **'
	check('stars in a value are text', styled '*{a}*', '*A* **:i')

	values.a = [[{b} [x] \{ %1 %d]]
	check('values are not parsed again', run '[{a}]', [[{b} [x] \{ %1 %d]])
end

-- Errors.
check('unknown field', problem 'ab {foo}', 'There is no field called "foo" (position 4).')
check('position counts characters', problem 'Фото {foo}', 'There is no field called "foo" (position 6).')
check('names are case-sensitive', problem '{Date}', 'There is no field called "Date" (position 1).')
check('percent in a name', problem '{%d}', 'There is no field called "%d" (position 1).')
check('no name', problem 'x{}', 'The braces at position 2 have no field name in them.')
check('unclosed brace', problem 'x {iso', 'The "{" at position 3 has no "}" after it.')
check('brace inside a brace', problem '{iso {lens}', 'The "{" at position 1 has no "}" after it.')
check('unclosed bracket', problem '[a] [b', 'The "[" at position 5 has no "]" after it.')
check('unclosed brace in a bracket', problem '[{iso]', 'The "{" at position 2 has no "}" after it.')
check('stray brace', problem 'x}', 'The "}" at position 2 has no "{" before it; type \\} to show it as text.')
check('unclosed bold', problem 'x **{iso}*', 'The "**" at position 3 has no "**" after it. Type \\* to show it as text.')
check('unclosed italic', problem '*', 'The "*" at position 1 has no "*" after it. Type \\* to show it as text.')
check('bold that ends outside its part', problem '[**{iso}]**',
	'The "**" at position 2 has no "**" after it. Close it in the same [ ] part.')
check('italic that ends inside a part', problem '*x[{iso}*]',
	'The "*" at position 1 has no "*" after it. Close it in the same [ ] part.')
check('stray bracket', problem '[a]]', 'The "]" at position 4 has no "[" before it; type \\] to show it as text.')
check('format on a plain field', problem '{iso:000}', 'The field "iso" at position 1 does not take a format; remove ":000".')

-- Dates.
do
	local function date(format, value)
		return (caption('{date' .. (format and ':' .. format or '') .. '}',
			{ dateTimeOriginalISO8601 = value or '2025-06-04T15:07:09+03:00' }))
	end
	check('default date', date(), '4 Jun 2025')
	check('YYYY YY', date 'YYYY YY', '2025 25')
	check('months', date 'MMMM MMM MM M', 'June Jun 06 6')
	check('days', date 'DD D', '04 4')
	check('hours', date 'HH H hh h A', '15 15 03 3 PM')
	check('minutes and seconds', date 'HH:mm:ss', '15:07:09')
	check('compact', date 'YYYYMMDD', '20250604')
	check('quoted text', date "D 'of' MMMM 'YYYY'", '4 of June YYYY')
	check('unpaired quote', date "MMM 'YY", "Jun '25")
	check('Cyrillic in a format', date 'YYYY г.', '2025 г.')
	check('midnight', date('h A H HH', '2025-06-04T00:07:09'), '12 AM 0 00')
	check('noon', date('h A', '2025-06-04T12:07:09'), '12 PM')
	check('fraction of a second', date('ss', '2025-06-04T12:07:09.123Z'), '09')
	check('no time zone conversion', date('D HH', '2025-06-04T23:30:00-11:00'), '4 23')
	check('no seconds', date('HH:mm', '2025-06-04T23:30'), '23:30')
	check('date without a time', date('D MMM', '2025-06-04'), '4 Jun')
	check('time from a date without one', date('HH:mm', '2025-06-04'), '')
	check('broken date', date(nil, '0000-00-00T00:00:00'), '')
	local months = { 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September',
		'October', 'November', 'December' }
	for number, name in ipairs(months) do
		check(name, date('MMMM MMM', string.format('2025-%02d-01T00:00:00', number)), name .. ' ' .. name:sub(1, 3))
	end
end

-- Fields.
do
	local values = {
		cameraModel = 'ILCE-6400', cameraMake = 'SONY', lens = 'Long Lens', isoSpeedRating = 400,
		focalLength = 20.7, focalLength35mm = 31.05, title = ' Two\nlines ', caption = 'Caption',
		copyright = '© Me', creator = 'Имя', fileName = 'DSC01234.edit.ARW', location = 'Park', city = 'Tver',
		stateProvince = 'Tver Oblast', country = 'Russia', rating = 3, shutterSpeed = 1 / 1500, aperture = 4.5,
		exposureBias = -0.666667, dateTimeOriginalISO8601 = '2025-06-14T10:00:00',
	}
	local expected = {
		date = '14 Jun 2025', lens = 'Short', lensfull = 'Long Lens', camera = 'ILCE-6400', make = 'SONY',
		shutter = '1/1500', aperture = '4.5', iso = '400', focal = '21', focal35 = '31', bias = '-0.7',
		title = 'Two lines', caption = 'Caption', copyright = '© Me', creator = 'Имя', filename = 'DSC01234.edit',
		location = 'Park', city = 'Tver', state = 'Tver Oblast', country = 'Russia', rating = '3',
	}
	for _, field in ipairs(Fields.list) do
		if not field.takesTag then
			check('field ' .. field.name, caption('{' .. field.name .. '}', values), expected[field.name])
			check('missing ' .. field.name, caption('x[{' .. field.name .. '}]'), 'x')
			expected[field.name] = nil
		end
	end
	check('every expected field exists', next(expected), nil)

	local function one(field, key, value)
		return (caption('[{' .. field .. '}]', { [key] = value }))
	end
	for value, text in pairs {
		[1 / 3999.999] = '1/4000', [1 / 60] = '1/60', [0.25] = '1/4', [1 / 3] = '1/3', [0.5] = '1/2',
		[0.4] = '0.4', [0.8] = '0.8', [1] = '1', [1.3] = '1.3', [2.5] = '2.5', [30] = '30', [0] = '',
	} do
		check('shutter ' .. value, one('shutter', 'shutterSpeed', value), text)
	end
	for value, text in pairs { [2] = '2.0', [1.8] = '1.8', [11] = '11.0', [0] = '' } do
		check('aperture ' .. value, one('aperture', 'aperture', value), text)
	end
	for value, text in pairs { [0] = '0', [0.333333] = '+0.3', [1] = '+1', [-2] = '-2', [-0.01] = '0', [1.7] = '+1.7' } do
		check('bias ' .. value, one('bias', 'exposureBias', value), text)
	end
	check('focal 0', one('focal', 'focalLength', 0), '')
	check('rating 0', one('rating', 'rating', 0), '')
	check('blank title', one('title', 'title', ' \n'), '')
	check('file name without extension', one('filename', 'fileName', 'scan'), 'scan')
	check('title with pattern characters', one('title', 'title', [[100% [a] {b} \ %1]]), [[100% [a] {b} \ %1]])
end

-- XMP properties.
do
	local properties = {}
	Xmp.parse([[<?xpacket begin="" id="x"?><x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="r">
		<rdf:Description rdf:about="" xmlns:a="u" a:Attribute="x &gt;&#xA;'y'" a:Rating = '3'>
			<dc:subject><rdf:Bag><rdf:li>one</rdf:li><rdf:li>two &amp;lt;</rdf:li></rdf:Bag></dc:subject>
			<dc:title><rdf:Alt><rdf:li xml:lang="x-default">First</rdf:li><rdf:li xml:lang="nl">Eerste</rdf:li></rdf:Alt></dc:title>
			<a:Parts rdf:parseType="Resource"><a:Inner>hidden</a:Inner></a:Parts>
			<a:From st:id="1"/>
		</rdf:Description><!-- note -->
		<rdf:Description rdf:about=""><spektrafilm:Film>Kodak Gold 200</spektrafilm:Film><a:Rating>4</a:Rating></rdf:Description>
		</rdf:RDF></x:xmpmeta>]], properties)
	local function xmp(pattern, names)
		local options = { xmp = function(name) return properties[name:lower()] end }
		options.names = assert(Names.parse(names or '', Fields.byName))
		return Pattern.plainText(Pattern.evaluate(assert(Pattern.parse(pattern, Fields.byName)), Fields.reader(nil, options)))
	end
	check('XMP element', xmp '{xmp:spektrafilm:Film}', 'Kodak Gold 200')
	check('XMP name in small letters', xmp '{xmp:spektrafilm:film}', 'Kodak Gold 200')
	check('XMP attributes', xmp '{xmp:a:Attribute} {xmp:a:Rating}', "x > 'y' 3")
	check('XMP list', xmp '{xmp:dc:subject}', 'one, two &lt;')
	check('XMP languages', xmp '{xmp:dc:title}', 'First')
	check('XMP values that are left out', xmp 'a[, {xmp:a:Parts}][, {xmp:a:Inner}][, {xmp:a:From}][, {xmp:rdf:about}]', 'a')
	check('XMP with a nicer name', xmp('{xmp:spektrafilm:Film}', '[xmp:spektrafilm:Film]\nKodak Gold 200 = Gold'), 'Gold')
	for _, pattern in ipairs { 'a {xmp}', 'a {xmp:Film}', 'a {xmp:a:}', 'a {xmp:a:b:c}' } do
		local parsed, message = Pattern.parse(pattern, Fields.byName)
		check('XMP name in ' .. pattern, parsed, nil)
		check('message for ' .. pattern, message, 'The field "xmp" at position 3 needs a tag name, such as {xmp:dc:subject}.')
	end
	local broken = {}
	for _, text in ipairs { '', '<', '<a', '</a>', '<rdf:RDF><rdf:Description a:b="1', '<rdf:RDF></rdf:RDF></b></c>' } do
		Xmp.parse(text, broken)
	end
	check('broken XMP', next(broken), nil)
end

-- EXIF tags.
do
	local tags = Exif.parse('exif:Make=SONY\r\nexif:FNumber=56/10\nexif:Artist=A = Б\nmagick: a warning\nexif:Flash=16\n'
		.. 'exif:Software= \nexif:WhiteBalance=0\n')
	local function exif(pattern, names)
		local options = { exif = function(tag) return tags[tag:lower()] end }
		options.names = names and assert(Names.parse(names, Fields.byName))
		return (caption(pattern, {}, options))
	end
	check('EXIF text', exif '{exif:Make}', 'SONY')
	check('EXIF tag in small letters', exif '{exif:make}', 'SONY')
	check('EXIF text with an equals sign', exif '{exif:Artist}', 'A = Б')
	check('two EXIF tags', exif '{exif:FNumber}, {exif:Flash}', '5.6, 16')
	check('missing EXIF tag', exif 'a[, {exif:Nope}]', 'a')
	check('blank EXIF tag', exif 'a[, {exif:Software}]', 'a')
	check('EXIF tag with a nicer name', exif('{exif:WhiteBalance}, {exif:Flash}', '[exif:whitebalance]\n0 = Auto\n16 = no'), 'Auto, 16')
	check('EXIF tag kept out', exif('a[, {exif:Flash}]', '[exif:Flash]\n16 ='), 'a')

	for value, text in pairs {
		['41/1'] = '41', ['56/10'] = '5.6', ['1/45'] = '1/45', ['10/450'] = '1/45', ['-1/2'] = '-0.5', ['0/10'] = '0',
		['3351/640'] = '5.24', ['100/1'] = '100', ['25/10'] = '2.5', ['0/0'] = '', ['16/1, 50/1, 7/2, 28/5'] = '16, 50, 3.5, 5.6',
		['52/1,30/1,0/1'] = '52,30,0', ['1/2 a'] = '1/2 a', ['2025:07:15 06:54:50'] = '2025:07:15 06:54:50', [''] = '',
	} do
		check('EXIF value ' .. value, Exif.format(value), text)
	end

	for _, pattern in ipairs { 'a {exif}', 'a {exif:}', 'a {exif:White Balance}', "a {exif:x'}" } do
		check('tag name in ' .. pattern, problem(pattern),
			'The field "exif" at position 3 needs a tag name, such as {exif:WhiteBalance}.')
	end
end

-- Lenses.
do
	check('listed lens', caption('{lens}', { lens = ' Long Lens ' }), 'Short')
	check('Cyrillic lens', caption('{lens}', { lens = 'Кириллица Р' }), 'Р х')
	check('lens kept out', caption('a[, {lens}]', { lens = 'Quiet Lens' }), 'a')
	check('unknown, full name', caption('{lens}', { lens = 'New' }, { unknownLens = 'fullName' }), 'New')
	check('unknown, omitted', caption('a[, {lens}]', { lens = 'New' }, { unknownLens = 'omit' }), 'a')
	local success, message = pcall(caption, '{lens}', { lens = 'New' })
	check('unknown, skipped', success, false)
	check('unknown lens message', message,
		'Unknown lens "New". Add it to names.txt in the BorderAdder plug-in folder.')

	local guessedFor, guesses = nil, 0
	local function guess(photo)
		guessedFor, guesses = photo, guesses + 1
		return 'Helios'
	end
	for _, name in ipairs { '', '----', ' ---- ' } do
		check('no guess for "' .. name .. '"', caption('a[, {lens}]', { lens = name }), 'a')
		check('guess for "' .. name .. '"', caption('{lens}', { lens = name }, { guess = guess }), 'Helios')
		check('full name for "' .. name .. '"', caption('a[{lensfull}]', { lens = name }, { guess = guess }), 'a')
	end
	guesses = 0
	local text, photo = caption('{lens} {lens}', {}, { guess = guess })
	check('guess used twice', text, 'Helios Helios')
	check('guessed once', guesses, 1)
	check('guess gets the photo', guessedFor, photo)
	check('guess without an answer', caption('a[, {lens}]', {}, { guess = function() end }), 'a')
	guesses = 0
	caption('{lens}', { lens = 'Long Lens' }, { guess = guess })
	check('no guess when the lens is known', guesses, 0)

end

-- Nicer names.
do
	check('camera', caption('{camera}', { cameraModel = 'ILCE-1' }), 'Sony = One')
	check('camera kept out', caption('a[, {camera}]', { cameraModel = 'ILCE-2' }), 'a')
	check('camera not in the list', caption('{camera}', { cameraModel = 'ILCE-3' }), 'ILCE-3')
	check('number', caption('{rating}', { rating = 5 }), 'five stars')
	check('number not in the list', caption('{rating}', { rating = 4 }), '4')
	check('date', caption('{date}', { dateTimeOriginalISO8601 = '2000-01-01' }), 'millennium')
	check('heading used twice', caption('{lens}', { lens = 'Late Lens' }), 'Late')
	check('each field has its own names', caption('{lens}, {lensfull}', { lens = 'Late Lens' }), 'Late, Later')
	check('other fields keep their value', caption('{make}', { cameraMake = 'ILCE-1' }), 'ILCE-1')
	check('a guessed lens is used as it is', caption('{lens}', {}, { guess = function() return 'Long Lens' end }), 'Long Lens')

	local function wrong(text)
		local names, message = Names.parse(text, Fields.byName)
		return names == nil and message or 'no error'
	end
	check('unknown heading', wrong '# x\n\n[lense]\na = b',
		'names.txt has a heading for a field called "lense" on line 3, but there is no such field.')
	check('heading without a tag', wrong '[exif]',
		'names.txt has the heading "exif" on line 1, but it needs a tag name, such as [exif:WhiteBalance].')
	check('tag for a field without tags', wrong '[camera:x]',
		'names.txt has a heading for a field called "camera:x" on line 1, but there is no such field.')
	check('no heading', wrong 'a = b', 'Line 1 of names.txt needs a heading such as [lens] above it.')
	check('no equals sign', wrong '[lens]\r\nab', 'Line 2 of names.txt has no = sign.')
	check('brackets in a name', assert(Names.parse('[lens]\n[a] = [b]', Fields.byName)).lens['[a]'], '[b]')
	check('empty file', next(assert(Names.parse('', Fields.byName))), nil)

	local file = assert(Names.parse(import('LrFileUtils').readFile('BorderAdder.lrplugin/names.txt'), Fields.byName))
	check('shipped lens', file.lens['30mm F1.4 DC DN | Contemporary 016'], 'Sigma 30')
	check('shipped camera', file.camera['ILCE-6600'], 'Sony a6600')
	check('shipped white balance', file['exif:whitebalance']['0'], 'Auto WB')
	check('placeholder is not in the file', file.lens['----'], nil)
end

-- Manual lenses.
do
	local readFile = import('LrFileUtils').readFile
	local lenses = LensGuess.parseLenses(readFile('BorderAdder.lrplugin/manual-lenses.txt'))
	check('shipped manual lenses', #lenses, 2)
	check('manual lens name', lenses[1].name, 'Helios 44-3')
	check('manual lens focal length', lenses[1].focal, 58)
	local odd = LensGuess.parseLenses(' # a = 5\n  Ж = 7.5 mm\r\nno number =\n= 5\nzero = 0\n')
	check('only complete lines count', #odd, 1)
	check('decimal focal length', odd[1].name .. odd[1].focal, 'Ж7.5')

	for estimate, name in pairs {
		[10] = false, [14] = false, [18] = 'Viltrox 24mm', [24] = 'Viltrox 24mm', [28] = 'Viltrox 24mm',
		[32] = false, [37] = 'Helios 44-3', [58] = 'Helios 44-3', [95] = 'Helios 44-3', [200] = false,
	} do
		check('best fit for ' .. estimate, LensGuess.bestFit(estimate, lenses) or false, name)
	end
	check('no lenses, no fit', LensGuess.bestFit(24, {}), nil)
	check('a single lens still has to fit', LensGuess.bestFit(24, { lenses[1] }), nil)

	local function applies(values, list)
		return Lightroom.inTask(LensGuess.applies, Lightroom.photo(values), list or lenses)
	end
	check('no focal length', applies {}, true)
	check('focal length 0', applies { focalLength = 0 }, true)
	check('known focal length', applies { focalLength = 4.5 }, false)
	check('empty list', applies({}, {}), false)

	check('lenses with the guess', #LensGuess.readLenses('BorderAdder.lrplugin/manual-lenses.txt'), 2)
	guessIncluded = false
	check('no lenses without the guess', #LensGuess.readLenses('/nonexistent/manual-lenses.txt'), 0)
	guessIncluded = true
end

-- Fonts.
do
	local names = Fonts.names()
	local listed = {}
	for index, name in ipairs(names) do
		check('font listed once: ' .. name, listed[name], nil)
		listed[name] = true
		if index > 1 and names[index - 1]:lower() > name:lower() then check('font order', name, names[index - 1]) end
		if name:sub(1, 1) == '.' then check('hidden font', name, nil) end
	end
	check('default font is listed', listed[Fonts.DEFAULT], true)
	local styles = { bold = true, italic = true, ['bold italic'] = true }
	local paths = assert(Fonts.prepare(Fonts.DEFAULT, styles, '/nonexistent'))
	local different = {}
	for _, style in ipairs { 'plain', 'bold', 'italic', 'bold italic' } do
		check('default font has a file for ' .. style, paths[style] ~= nil, true)
		check('its own file for ' .. style, different[paths[style]], nil)
		different[paths[style]] = true
	end
	local none, message = Fonts.prepare('No Such Font', {}, '/nonexistent')
	check('font that is not installed', none, nil)
	check('message for it', message, 'The font "No Such Font" is not installed on this computer.')
	none, message = Fonts.prepare('Impact', styles, '/nonexistent')
	check('font without an italic style', none, nil)
	contains('message for it', message, 'The font "Impact" has no ')
	print(#names .. ' fonts found')
end

-- Lazy reading.
do
	local _, photo = caption('plain', { title = 'T' })
	check('nothing read for plain text', photo.readCount, 0)
	_, photo = caption('{title} {title} {date:YYYY} {date:MM}', { title = 'T' })
	check('title read once', photo.reads.title, 1)
	check('missing date read once', photo.reads.dateTimeOriginalISO8601, 1)
	check('nothing else read', photo.readCount, 2)
	_, photo = caption('[{title} {lens}]', { lens = 'New' })
	check('dropped part stops reading', photo.reads.lens, nil)
end

-- Preset defaults.
local defaults = {}
for _, field in ipairs(Filter.exportPresetFields) do
	defaults[field.key] = field.default
end
check('default top left text', defaults.topLeftText, '')
check('default top right text', defaults.topRightText, '')
check('default left text', defaults.leftText, 'example.com/photography')
check('default right text', defaults.rightText, '{date}[, {lens}][, {shutter}s][, f{aperture}]')
check('default unknown lens', defaults.unknownLens, 'skip')

-- The export.
local function settingsWith(changes)
	local settings = { LR_format = 'JPEG', LR_jpeg_quality = 0.9 }
	for key, value in pairs(defaults) do settings[key] = value end
	for key, value in pairs(changes) do settings[key] = value end
	return settings
end

do
	local jobs, renditionsStarted, results
	local render = Renderer.render
	Renderer.render = function(job) table.insert(jobs, job) end

	local function export(changes, photos)
		jobs, renditionsStarted, results = {}, 0, {}
		local function target()
			return {
				destinationPath = '/nonexistent/out.jpg',
				renditionIsDone = function(_, success, message)
					table.insert(results, { success = success, message = message })
				end,
			}
		end
		local filterContext = { propertyTable = settingsWith(changes), renditionsToSatisfy = {} }
		for index in ipairs(photos) do filterContext.renditionsToSatisfy[index] = target() end
		function filterContext:renditions()
			renditionsStarted = renditionsStarted + 1
			local index = 0
			return function()
				index = index + 1
				local photo = photos[index]
				if photo then
					return { photo = photo, waitForRender = function() return true, '/nonexistent/1.jpg' end }, target()
				end
			end
		end
		local functionContext = { addCleanupHandler = function() end }
		return pcall(Lightroom.inTask, Filter.postProcessRenderedPhotos, functionContext, filterContext)
	end

	-- Returns the message shown for an export that can't start, after checking that Lightroom can end it.
	local function refusal(name, changes)
		local photo = Lightroom.photo { title = 'T' }
		Lightroom.messages = {}
		check(name .. ' raises no error', export(changes, { photo, photo }), true)
		check(name .. ' renders nothing', renditionsStarted + #jobs + photo.readCount, 0)
		check(name .. ' ends every photo', #results, 2)
		check(name .. ' shows one message', #Lightroom.messages, 1)
		local message = Lightroom.messages[1] and Lightroom.messages[1].text
		for _, result in ipairs(results) do
			check(name .. ' fails the photo', result.success, false)
			check(name .. ' gives the reason', result.message, message)
		end
		Lightroom.messages = {}
		return message
	end

	local values = { lens = '30mm F1.4 DC DN | Contemporary 016', shutterSpeed = 1 / 1500, aperture = 4.5,
		dateTimeOriginalISO8601 = '2025-06-14T10:00:00', title = 'T' }
	check('default export', export({}, { Lightroom.photo(values) }), true)
	check('default left caption', Pattern.plainText(jobs[1].leftText), 'example.com/photography')
	check('default right caption', Pattern.plainText(jobs[1].rightText), '14 Jun 2025, Sigma 30, 1/1500s, f4.5')
	check('quality', jobs[1].quality, 90)

	export({ leftText = '{title}', rightText = '' }, { Lightroom.photo(values) })
	check('left pattern', Pattern.plainText(jobs[1].leftText), 'T')
	check('empty right text', Pattern.plainText(jobs[1].rightText), '')
	check('no top left text', Pattern.plainText(jobs[1].topLeftText), '')
	export({ topLeftText = '{title}', topRightText = 'ISO [{iso}]' }, { Lightroom.photo(values) })
	check('top left pattern', Pattern.plainText(jobs[1].topLeftText), 'T')
	check('top right pattern', Pattern.plainText(jobs[1].topRightText), 'ISO ')

	local known, unknown = Lightroom.photo(values), Lightroom.photo { lens = 'New' }
	export({}, { unknown, known })
	check('unknown lens fails its photo', results[1].success, false)
	contains('unknown lens is reported', results[1].message, 'Unknown lens "New"')
	check('the next photo is still exported', results[2].success, true)
	check('only the known one is drawn', #jobs, 1)
	export({ unknownLens = 'fullName' }, { unknown })
	check('unknown lens setting reaches the caption', Pattern.plainText(jobs[1].rightText), 'New')

	for key, title in pairs {
		topLeftText = 'The top left text', topRightText = 'The top right text',
		leftText = 'The bottom left text', rightText = 'The bottom right text',
	} do
		contains('invalid ' .. key, refusal('invalid ' .. key, { [key] = '{date' }), title .. ' cannot be used. The "{" at position 1 has no "}" after it.')
	end
	contains('missing font', refusal('missing font', { font = 'No Such Font' }), 'The font "No Such Font" is not installed')
	export({}, { Lightroom.photo(values) })
	check('font reaches the drawing', jobs[1].fontPaths.plain, Fonts.prepare(Fonts.DEFAULT, {}, '/nonexistent').plain)
	check('only the needed styles', next(jobs[1].fontPaths, 'plain'), nil)
	export({ topLeftText = '[**{title}**]' }, { Lightroom.photo(values) })
	check('needed style is prepared', jobs[1].fontPaths.bold ~= nil, true)
	contains('PNG', refusal('PNG', { LR_format = 'PNG' }), 'only works with JPEG')
	contains('size limit', refusal('size limit', { LR_jpeg_useLimitSize = true }), 'file size limit')
	Renderer.render = render
end

-- Saving while Lightroom renders.
do
	local tasks, files, dates = import 'LrTasks', import 'LrFileUtils', import 'LrDate'
	local real = { start = tasks.startAsyncTask, sleep = tasks.sleep, pcall = tasks.pcall, files = files.files,
		time = dates.currentTime }
	local SAVE_TIME = 4

	-- Exports photos in simulated time. renderedAt has the second at which Lightroom finishes each photo: negative
	-- when it fails then, false when it never finishes. Returns what happened to each photo and when.
	local function export(renderedAt)
		local now, running = 0, {}
		dates.currentTime = function() return now end
		tasks.startAsyncTask = function(task) running[#running + 1] = coroutine.create(task) end
		tasks.sleep = function(seconds)
			local wake = now + seconds
			while now < wake do coroutine.yield() end
		end
		-- Lua 5.1 can't pause inside its own pcall, but Lightroom's can.
		tasks.pcall = function(action, ...) return true, action(...) end
		local function isDone(index)
			return renderedAt[index] and now >= math.abs(renderedAt[index])
		end
		local deleted = {}
		files.files = function()
			local index = 0
			return function()
				repeat index = index + 1 until index > #renderedAt
					or isDone(index) and renderedAt[index] >= 0 and not deleted[index]
				return index <= #renderedAt and '/work/' .. index .. '.jpg' or nil
			end
		end

		local log = {}
		local main = coroutine.create(function()
			local queue = RenderQueue.new('/work')
			for index = 1, #renderedAt do
				queue:add({ destinationPath = '/out/' .. index }, '/work/' .. index .. '.jpg')
			end
			for index = 1, #renderedAt do
				local success, message = queue:wait({
					waitForRender = function()
						while not isDone(index) do coroutine.yield() end
						return renderedAt[index] >= 0, renderedAt[index] >= 0 and index .. '.jpg' or 'broken'
					end,
				}, { destinationPath = '/out/' .. index })
				log[index] = { success = success, message = message, at = now }
				if success then
					tasks.sleep(SAVE_TIME)
					deleted[index] = true
				end
			end
		end)
		running[1] = main
		while coroutine.status(main) ~= 'dead' do
			for _, task in ipairs(running) do
				if coroutine.status(task) ~= 'dead' then assert(coroutine.resume(task)) end
			end
			now = now + 0.05
			assert(now < 5000, 'the export hangs')
		end
		local saved = {}
		for index, entry in ipairs(log) do
			if entry.success then saved[#saved + 1] = index end
		end
		return table.concat(saved, ' '), log, now
	end

	local saved, log, finished = export { 1, 2, 3, 4, 5, 6 }
	check('everything is saved', saved, '1 2 3 4 5 6')
	check('without waiting', finished < 6 * SAVE_TIME + 3, true)
	saved, log, finished = export { 10, 20, 30, 40 }
	check('slow rendering', saved, '1 2 3 4')
	check('each photo is saved as soon as it is rendered', log[2].at < 21 and log[3].at < 31, true)
	-- The times of a real export that was stopped.
	saved, log, finished = export { 10, 11.6, 13.2, 15.7, 16.3, 17.5, false, false, false, false }
	check('a stopped export saves no queue', saved, '1 2 3')
	contains('the rest is reported', log[4].message, 'The export was stopped')
	check('a stopped export ends', finished < 30 + RenderQueue.PATIENCE, true)
	check('the rest is given up together', log[10].at - log[4].at < 2, true)
	check('a pause in rendering', export { 1, 2, 3, 4, 5, 100, 101, 102 }, '1 2 3 4 5 6 7 8')
	saved, log = export { 1, -2, 3, -4 }
	check('failed photos hold nothing up', saved, '1 3')
	check('their message is kept', log[2].message, 'broken')
	check('one photo', export { 3 }, '1')

	tasks.startAsyncTask, tasks.sleep, tasks.pcall = real.start, real.sleep, real.pcall
	files.files, dates.currentTime = real.files, real.time
end

-- The dialog.
do
	local function find(view, wanted, found)
		found = found or {}
		if type(view) == 'table' then
			if wanted(view) then table.insert(found, view) end
			for _, child in ipairs(view) do find(child, wanted, found) end
		end
		return found
	end

	local function open(changes)
		local settings = settingsWith(changes)
		local section = Filter.sectionForFilterInDialog(Lightroom.viewFactory, settings)
		local previews = find(section, function(view)
			return view.kind == 'static_text' and type(view.title) == 'table'
		end)
		local function preview(key)
			for _, view in ipairs(previews) do
				if view.title.binding.keys[1] == key then
					return view.title.binding.operation(nil, settings, true)
				end
			end
			error('no preview for ' .. key)
		end
		return section, preview, settings, previews
	end

	local photo = Lightroom.photo { lens = 'New', title = 'A {b} [c]', dateTimeOriginalISO8601 = '2025-06-14T10:00:00' }
	Lightroom.selectedPhotos = { photo, Lightroom.photo {} }
	local section, preview, settings, previews = open {}
	check('previews', #previews, 4)
	check('preview while loading', preview 'leftText', 'Reading the selected photo...')
	check('nothing read before the task runs', photo.readCount, 0)
	Lightroom.runPendingTasks()
	check('loading redraws the previews', settings.previewLoaded, true)
	local readCount = photo.readCount
	check('left preview', preview 'leftText', 'example.com/photography')
	contains('preview reports an unknown lens', preview 'rightText', 'Unknown lens "New"')
	settings.unknownLens = 'omit'
	check('preview follows the lens option', preview 'rightText', '14 Jun 2025')
	check('top preview', preview 'topLeftText', '')
	settings.topRightText = '{title}'
	check('top preview follows the pattern', preview 'topRightText', 'A {b} [c]')
	settings.leftText = '{title}'
	check('preview follows the pattern', preview 'leftText', 'A {b} [c]')
	settings.leftText = '{exif:Flash}'
	check('preview of an EXIF tag', preview 'leftText', '(Flash read on export)')
	settings.leftText = '{xmp:dc:subject}'
	check('preview of an XMP property', preview 'leftText', '(dc:subject read on export)')
	settings.leftText = '{titel}'
	check('preview shows the problem', preview 'leftText', 'There is no field called "titel" (position 1).')
	settings.leftText = nil
	check('preview of no text', preview 'leftText', '')
	check('previews read no metadata', photo.readCount, readCount)
	for key, count in pairs(photo.reads) do
		check('snapshot reads ' .. key .. ' at most twice', count <= 2, true)
	end
	check('preview is one-way', previews[1].title.binding.operation(nil, settings, false),
		import('LrBinding').kUnsupportedDirection)

	for _, button in ipairs(find(section, function(view) return view.kind == 'push_button' end)) do
		button.action()
	end
	check('one message shown', #Lightroom.messages, 1)
	for _, field in ipairs(Fields.list) do
		contains('field help', Lightroom.messages[1].text, '{' .. field.name .. (field.takesTag and ':Tag}' or '}'))
	end

	Lightroom.selectedPhotos = { Lightroom.photo { lens = '----' } }
	_, preview = open {}
	Lightroom.runPendingTasks()
	check('preview of a manual lens', preview 'rightText', '(lens guessed on export)')

	local function fileButtons(view)
		local titles = {}
		for _, button in ipairs(find(view, function(child) return child.kind == 'push_button' end)) do
			titles[#titles + 1] = button.title:match('^Show (.+%.txt)$')
		end
		return table.concat(titles, ', ')
	end
	check('list buttons with the guess', fileButtons(section), 'names.txt, manual-lenses.txt')
	guessIncluded = false
	section, preview = open {}
	Lightroom.runPendingTasks()
	check('list buttons without the guess', fileButtons(section), 'names.txt')
	check('preview of a manual lens without the guess', preview 'rightText', '')
	guessIncluded = true

	Lightroom.selectedPhotos = {}
	_, preview, settings = open {}
	Lightroom.runPendingTasks()
	check('preview without a photo', preview 'rightText', 'Select a photo to see a preview.')
	settings.rightText = '['
	contains('problem without a photo', preview 'rightText', 'no "]" after it')

	Lightroom.selectedPhotos = { { getRawMetadata = function() error('catalog busy', 0) end } }
	_, preview = open {}
	Lightroom.runPendingTasks()
	check('preview after a read failure', preview 'leftText', 'No preview: catalog busy')
end

print(string.format('%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
