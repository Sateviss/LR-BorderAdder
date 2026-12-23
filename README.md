# BorderAdder for Lightroom Classic

An export step that adds a white border and two captions. By default, the left one is `t.me/photographs_plus`
and the right one shows the date, lens, shutter speed and aperture. You can change both. Works on Apple Silicon Macs and 64-bit Windows; nothing else to install.

## Install

1. Download [litecalib_vits.onnx](https://huggingface.co/mprib/litecalib-onnx/resolve/main/litecalib_vits.onnx)
   (109 MB) into `BorderAdder.lrplugin/lens-estimator`. It is too big for GitHub. Only the guess for manual
   lenses uses it, but without it, exporting a photo from such a lens fails. If you don't need the guess, empty
   the list in `manual-lenses.txt` instead.
2. Put `BorderAdder.lrplugin` in a permanent place. The same folder works on both systems.
3. In Lightroom Classic: File > Plug-in Manager > Add, then choose the folder.

## Use

1. In the Export dialog, choose Image Format: JPEG, with Limit File Size off.
2. Under Post-Process Actions (bottom left), select "Border and caption" and click Insert.
3. Pick a shape and save the settings as an export preset. Make one preset for Original and one for Square.

The JPEG quality set in the dialog applies to the finished file. For the script's file names, use a custom
name of `PROCESSED_` plus the file name under File Naming.

## Captions

Type any text in Left text and Right text. A name in braces is replaced by the photo's own value. The preview
below each box shows the result for the first selected photo, or says what is wrong with the text.

| You type | You get |
| --- | --- |
| `{date}, {camera}` | 14 Jun 2025, ILCE-6400 |
| `{date:D MMMM YYYY, HH:mm}` | 14 June 2025, 18:05 |
| `{title}[ ({city})]` | Old bridge (Tver), or just Old bridge if the photo has no city |
| `{date}[, {lens}][, {shutter}s][, f{aperture}]` | 14 Jun 2025, Sigma 30, 1/1500s, f4.5 (the default) |

**Optional parts.** A part in square brackets is left out when a value in it is missing. Put the comma inside
the brackets so it goes away too. If nothing comes before the part, its leading comma or space goes as well.
You can put brackets inside brackets.

**Showing braces and brackets.** Type `\{`, `\}`, `\[` or `\]` to show the character itself, and `\\` for `\`.

If a caption has a mistake in it, the export stops before any photo is made.

### Fields

| Field | Value |
| --- | --- |
| `{date}` | Capture date, like 14 Jun 2025. See below for other formats. |
| `{lens}` | Short lens name, see Lens names |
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

## Lens names

`BorderAdder.lrplugin/lens-names.txt` maps Lightroom's lens names to short ones for `{lens}`. The setting
"Lens not in the list" says what to do with any other lens:

- **Don't export the photo** (the default). Lightroom shows the missing name when the export ends.
- **Use its full name**, as Lightroom shows it.
- **Leave it out**, as if the photo had no lens.

## Fonts

The Font menu lists the fonts installed on this computer that have Latin letters and digits. Courier New comes
with macOS and Windows. To use a particular copy of it, save it as `COUR.TTF` in `BorderAdder.lrplugin`. An export stops with a message if its font isn't installed, for example
when a preset made on the Mac uses a font the Windows PC doesn't have. Fonts activated through Adobe Fonts aren't
listed.

## Manual lenses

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
- `texlua tests/programs.lua` exports a sample picture with the bundled programs.
- `texlua tests/captions.lua` compares the default caption with the original script's for the photos on the
  author's Mac. It does nothing elsewhere.

GitHub runs the first two on macOS and Windows after every push to `main`, with a freshly built lens estimator. The
result is a ready plug-in for both systems, model included: open the run under Actions and download BorderAdder.

## Bundled software

- ImageMagick 7.1.2-38 portable Q8 (macOS arm64, Windows x64). The macOS binary is changed to load `libomp`
  from its own folder and is re-signed ad hoc.
- libomp 23.1.6 from Homebrew (macOS only).
- ONNX Runtime 1.32.0 (macOS arm64, Windows x64).
- LiteCalib ViT-S, the model that estimates the focal length (Apache 2.0), converted to ONNX by mprib.
  Downloaded separately. SHA-256: `3c0f4ba93764fed539ea80fbff47d55dcc3d18eabac1c0898d48e113dbe136f4`
- `focal`, built from `estimator-source/focal.c`. For Windows:
  `zig cc -target x86_64-windows-gnu -municode -O2 -s -I<onnxruntime>/include focal.c <onnxruntime>/lib/onnxruntime.lib -o focal.exe`
