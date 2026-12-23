"""Writes the original script's caption and the metadata behind it for every JPEG, for captions.lua.

Usage: python captions.py <folder of addBorder.py> <output.tsv> <photo folder>...
Reads the photos only.
"""
import datetime
import os
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])

from PIL import Image
from PIL.ExifTags import IFD, Base

from addBorder import getPhotoData

# Only the headers are read, so large panoramas are fine.
Image.MAX_IMAGE_PIXELS = None


def original_caption(image):
    try:
        data = getPhotoData(image)
    except Exception as error:
        return 'error', str(error)
    # The same expression as in addLabel.
    parts = (
        [data['date']]
        + ([data['lens']] if data['lens'] is not None else [])
        + [f'{data["shutter"]}s']
        + ([f'f{data["fnumber"]}'] if data['fnumber'] is not None else [])
    )
    if data['date'] is None or data['shutter'] is None:
        return 'incomplete', repr(parts)
    return 'caption', ', '.join(parts)


def metadata(image):
    exif = image.getexif()
    details = exif.get_ifd(IFD.Exif)

    def tag(name):
        return details.get(Base[name], exif.get(Base[name]))

    date = tag('DateTimeOriginal')
    if date:
        date = datetime.datetime.strptime(date, '%Y:%m:%d %H:%M:%S').isoformat()
    number = lambda value: '' if value is None else repr(float(value))
    return [date or '', tag('LensModel') or '', number(tag('ExposureTime')), number(tag('FNumber'))]


with open(sys.argv[2], 'w', encoding='utf-8', newline='\n') as output:
    for folder in sys.argv[3:]:
        for parent, _, names in os.walk(folder):
            for name in sorted(names):
                if name.lower().endswith(('.jpg', '.jpeg')):
                    path = os.path.join(parent, name)
                    with Image.open(path) as image:
                        row = [path, *original_caption(image), *metadata(image)]
                    output.write('\t'.join(row) + '\n')
