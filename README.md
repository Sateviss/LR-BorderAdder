# BorderAdder for Lightroom Classic

An export step that adds a white border and up to four captions. By default, the bottom left one is `example.com/photography`
and the bottom right one shows the date, lens, shutter speed and aperture. You can change them all. Works on Apple Silicon Macs and 64-bit Windows.

| Original shape, default captions | Square, with other captions and Futura |
| --- | --- |
| ![A seagull and its chick on a nest, with a white border. Under the photo: example.com/photography, and 19 Jul 2026, Sony 55-210, 1/250s, f5.6](docs/original.jpg) | ![Red cabins by a harbour under a mountain, on a white square. At the bottom: Sony a6600, Sony 16-50, and 20 July 2026, 1/350s, f4.5, ISO 100](docs/square.jpg) |
| Bottom left: `example.com/photography`<br>Bottom right: `{date}[, {lens}][, {shutter}s][, f{aperture}]` | Bottom left: `{camera}[, {lens}]`<br>Bottom right: `{date:D MMMM YYYY}[, {shutter}s][, f{aperture}][, ISO {iso}]` |

## Install

### From a GitHub build

Each build makes two versions of the plug-in. Both work on macOS and Windows:

| Download | Size | Guesses manual lenses |
| --- | --- | --- |
| **BorderAdder** | 146 MB | Yes, see Manual lenses |
| **BorderAdder-without-lens-guess** | 26 MB | No. A photo without lens data gets no lens name. |

Everything else is the same, and export presets work in both. Install one of them, not both.

1. Sign in to GitHub, or the download isn't offered.
2. Open [Actions](https://github.com/Sateviss/LR-BorderAdder/actions/workflows/build.yml?query=branch%3Amain+is%3Asuccess)
   and click the newest run with a green check mark.
3. Under Artifacts at the bottom, download the version you want. GitHub keeps it for 90 days; after that, start a new
   build with Run workflow.
4. Unzip it, then unzip the `BorderAdder.lrplugin.zip` inside. Your browser may already have done the first one.
5. Put `BorderAdder.lrplugin` in a permanent place, such as your Documents folder.
6. On a Mac, macOS blocks programs from downloads that aren't registered with Apple, and these aren't. If you trust
   this build, clear the download mark in Terminal, with the path to your copy:
   `xattr -dr com.apple.quarantine ~/Documents/BorderAdder.lrplugin`
7. In Lightroom Classic: File > Plug-in Manager > Add, then choose the folder.

To update or to switch versions, replace the folder and click Reload Plug-in in the Plug-in Manager. Keep your own `names.txt` and
`manual-lenses.txt` if you changed them.

### From the repository

1. Clone it, and download
   [litecalib_vits.onnx](https://huggingface.co/mprib/litecalib-onnx/resolve/main/litecalib_vits.onnx) (109 MB) into
   `BorderAdder.lrplugin/lens-estimator`. It is too big for GitHub. Only the guess for manual lenses uses it, and
   without it the plug-in works like the version that has no guess.
2. In Lightroom Classic: File > Plug-in Manager > Add, then choose `BorderAdder.lrplugin`.

## Use

1. In the Export dialog, choose Image Format: JPEG, with Limit File Size off.
2. Under Post-Process Actions (bottom left), select "Border and caption" and click Insert.
3. Pick a shape and save the settings as an export preset. Make one preset for Original and one for Square.

The JPEG quality set in the dialog applies to the finished file. For the script's file names, use a custom
name of `PROCESSED_` plus the file name under File Naming.

### Stopping an export

When you stop an export, Lightroom stops rendering but doesn't tell the plug-in. BorderAdder notices that no new photos
arrive: it still saves the photo it is working on and usually one or two more, and holds the rest. After 2 minutes
without a new photo it reports the rest as failed. This also happens when Lightroom needs more than 2 minutes to render
one photo. If Lightroom has already rendered every photo when you press stop, they are all saved.

## Captions

There are four captions: left and right at the top, and left and right at the bottom. The top ones start out empty.
An empty box adds no text. A name in braces is replaced by the photo's own value. The preview
below each box shows the result for the first selected photo, or says what is wrong with the text.

| You type | You get |
| --- | --- |
| `{date}, {camera}` | 14 Jun 2025, Sony a6600 |
| `{camera}, {focal}mm, ISO {iso}` | Sony a6600, 24mm, ISO 400 |
| `© {date:YYYY} {creator}` | © 2025 John Smith |
| `[{city}, ]{country}` | Tver, Russia, or just Russia if the photo has no city |
| `{date:D MMMM YYYY, HH:mm}` | 14 June 2025, 18:05 |
| `{title}[ ({city})]` | Old bridge (Tver), or just Old bridge if the photo has no city |
| `{date}[, {lens}][, {shutter}s][, f{aperture}]` | 14 Jun 2025, Sigma 30, 1/1500s, f4.5 (the default) |

**Optional parts.** A part in square brackets is left out when a value in it is missing. Put the comma inside
the brackets so it goes away too. If nothing comes before the part, its leading comma or space goes as well.
You can put brackets inside brackets.

**Bold and italic.** Put two stars around bold text and one around italic text. They work with fields and parts too:

| You type | You get |
| --- | --- |
| `**{camera}**, *{lens}*` | **Sony a6600**, *Sigma 30* |
| `{date}[, **{lens}**]` | 14 Jun 2025, **Sigma 30** |
| `***{title}***` | ***Old bridge*** |

A marker that starts inside square brackets has to end inside them. The plug-in uses the bold and italic fonts of the
chosen font's family. If the family has none, the export stops before any photo is made and says so. The preview shows
the text without the styles.

**Showing special characters.** Type `\{`, `\}`, `\[`, `\]` or `\*` to show the character itself, and `\\` for `\`.

If a caption has a mistake in it, the export stops before any photo is made.

### Fields

| Field | Value |
| --- | --- |
| `{date}` | Capture date, like 14 Jun 2025. See below for other formats. |
| `{lens}` | Short lens name, see Nicer names |
| `{lensfull}` | Lens name as Lightroom shows it |
| `{camera}`, `{make}` | Camera model and maker |
| `{shutter}` | Shutter speed in seconds, like 1/1500 |
| `{aperture}` | Aperture, like 4.5 |
| `{iso}` | ISO, like 400 |
| `{focal}`, `{focal35}` | Focal length in mm, and its 35 mm equivalent |
| `{bias}` | Exposure compensation, like +0.7 |
| `{title}`, `{caption}`, `{copyright}`, `{creator}` | The text from the Metadata panel |
| `{filename}` | File name without the extension |
| `{location}`, `{city}`, `{state}`, `{country}` | The place from the Metadata panel |
| `{rating}` | Number of stars. Empty for unrated photos. |
| `{exif:Tag}` | Any EXIF tag, see below |
| `{xmp:prefix:Name}` | Any XMP property, see below |

### Other EXIF tags

`{exif:Tag}` reads any other tag from the exported file, for example `{exif:WhiteBalance}`, `{exif:ExposureProgram}`,
`{exif:MeteringMode}`, `{exif:Software}` or `{exif:OffsetTimeOriginal}`. Capital letters don't matter.

- To see which tags a photo has, run `magick photo.jpg -format "%[EXIF:*]" info:` on an exported file. The program is
  in `BorderAdder.lrplugin/imagemagick`.
- Export with Metadata set to All, or Lightroom leaves most tags out of the file. A tag the file doesn't have is
  empty, so put it in square brackets. A misspelled tag is empty too.
- Many tags hold code numbers. Give them words in `names.txt` under a heading with the tag's name. White balance,
  exposure program and metering mode are already there:

  ```
  [exif:WhiteBalance]
  0 = Auto WB
  1 = Manual WB
  ```
- Fractions are written as numbers: `56/10` becomes 5.6. Exposure times such as `1/45` stay as they are.
- The preview can't show these values, because the exported file doesn't exist yet.

### XMP properties

`{xmp:prefix:Name}` reads a property from the XMP data of the exported file, for example `{xmp:dc:subject}` for the
keywords or `{xmp:spektrafilm:Film}` for the film that the Spektrafilm plug-in simulated. Capital letters don't matter.

- To see which properties a photo has, run `magick photo.jpg XMP:-` on an exported file.
- The entries of a list get commas between them. Properties that consist of several named parts can't be used.
- As with EXIF tags, export with Metadata set to All, and give values nicer names in `names.txt` under a heading such
  as `[xmp:spektrafilm:Film]`. The preview can't show the values.

### Date formats

Write the format after a colon: `{date:DD.MM.YYYY}`. Month names are always in English.

| Code | Meaning |
| --- | --- |
| `YYYY`, `YY` | 2025, 25 |
| `MMMM`, `MMM`, `MM`, `M` | June, Jun, 06, 6 |
| `DD`, `D` | 04, 4 |
| `HH`, `H` | Hour from 0 to 23, with or without a leading zero |
| `hh`, `h`, `A` | Hour from 1 to 12, with or without a leading zero, and AM or PM |
| `mm`, `ss` | Minutes, seconds |

Put words in single quotes so their letters aren't read as codes: `{date:D 'of' MMMM}` gives 14 of June.

## Nicer names

`BorderAdder.lrplugin/names.txt` replaces the values cameras write with names you like better. Put them under the
field's name in square brackets. Any field from the table above works:

```
[lens]
30mm F1.4 DC DN | Contemporary 016 = Sigma 30

[camera]
ILCE-6600 = Sony a6600

[creator]
John Smith = @johnsmith

[rating]
5 = five stars
```

| You type | Without the list | With the list |
| --- | --- | --- |
| `{camera}` | ILCE-6600 | Sony a6600 |
| `{camera}[, {lens}]` | ILCE-6600, 30mm F1.4 DC DN \| Contemporary 016 | Sony a6600, Sigma 30 |
| `Photo: {creator}` | Photo: John Smith | Photo: @johnsmith |

The left side must match the value exactly. To see it, use the field in a caption and look at the preview; for a
lens, use `{lensfull}`. Leave the right side empty to keep a value out of the caption.

A value that isn't in the list is used as it is, except for `{lens}`. The setting "Lens not in the list" says what
to do with those:

- **Don't export the photo** (the default). Lightroom shows the missing name when the export ends.
- **Use its full name**, as Lightroom shows it.
- **Leave it out**, as if the photo had no lens.

## Fonts

The Font menu lists the fonts installed on this computer that have Latin letters and digits. Courier New comes
with macOS and Windows. To use a particular copy of it, save it as `COUR.TTF` in `BorderAdder.lrplugin`. An export stops with a message if its font isn't installed, for example
when a preset made on the Mac uses a font the Windows PC doesn't have. Fonts activated through Adobe Fonts aren't
listed.

## Manual lenses

This part isn't in the version without the lens guess.

When a photo has no lens and no focal length, the plug-in estimates the focal length from the picture. It uses
the sensor size from the photo's EXIF data and your Lightroom crop, then picks the lens in
`BorderAdder.lrplugin/manual-lenses.txt` that fits best. If none fits well, `{lens}` is empty.

Add a lens as `name in the caption = focal length in mm`. Leave the list empty to turn guessing off.

- Export with Metadata set to All, or the plug-in can't see the sensor size and leaves the lens out.
- It is a guess. In a test on 174 real photos, Viltrox 24mm shots were named correctly 95% of the time and left
  blank 5%. Helios 58mm shots were correct 51%, blank 25% and wrongly named Viltrox 25%.
- Lenses with similar focal lengths can't be told apart, so they mostly come out blank.
- On Windows it needs the Microsoft Visual C++ runtime, which most PCs already have.

## Tests

From this folder, with a Lua such as the `texlua` that comes with TeX Live:

- `texlua tests/run.lua` checks the plug-in without Lightroom.
- `texlua tests/programs.lua` exports a sample picture with the bundled programs. Add `without-lens-guess` to test
  a plug-in that has no lens estimator.
- `texlua tests/captions.lua` compares the default caption with the original script's for the photos on the
  author's Mac. It does nothing elsewhere.

GitHub runs the first two on macOS and Windows after every push to `main`, with a freshly built lens estimator, and
then packages both versions of the plug-in. See Install.

## Bundled software

- ImageMagick 7.1.2-38 portable Q8 (macOS arm64, Windows x64). The macOS binary is changed to load `libomp`
  from its own folder and is re-signed ad hoc.
- libomp 23.1.6 from Homebrew (macOS only).
- ONNX Runtime 1.32.0 (macOS arm64, Windows x64).
- LiteCalib ViT-S, the model that estimates the focal length (Apache 2.0), converted to ONNX by mprib.
  Downloaded separately. SHA-256: `3c0f4ba93764fed539ea80fbff47d55dcc3d18eabac1c0898d48e113dbe136f4`
- `focal`, built from `estimator-source/focal.c`. For Windows:
  `zig cc -target x86_64-windows-gnu -municode -O2 -s -I<onnxruntime>/include focal.c <onnxruntime>/lib/onnxruntime.lib -o focal.exe`
