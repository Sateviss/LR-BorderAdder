"""Draws tests/sample.jpg: a room seen through a 24 mm lens on a 23.5 mm wide sensor. Needs Pillow."""
import math
import random

from PIL import Image, TiffImagePlugin

WIDTH, HEIGHT, SCALE = 900, 600, 2
SENSOR, FOCAL = 23.5, 24.0  # mm
PITCH, YAW = math.radians(-4), math.radians(14)
LEFT, RIGHT, FLOOR, CEILING, BACK = -2.2, 2.6, -1.5, 1.3, 7.0  # metres from the camera

random.seed(1)
BOARDS = [random.uniform(0.75, 1.1) for _ in range(400)]


def shade(color, depth):
    light = 1 / (1 + 0.012 * depth * depth)
    return tuple(int(min(255, channel * light)) for channel in color)


def wall(along, height, depth):
    door = 2.6 < along < 3.5 and height < 0.6
    window = 4.4 < along < 6.0 and -0.5 < height < 0.8
    if door:
        panel = 2.75 < along < 3.35 and (-1.3 < height < -0.5 or -0.35 < height < 0.45)
        return shade((120, 78, 48) if panel else (142, 95, 60), depth)
    if window:
        frame = min(abs(along - 4.4), abs(along - 5.2), abs(along - 6.0), abs(height + 0.5), abs(height - 0.8)) < 0.05
        return (240, 240, 235) if frame else (190, 215, 235)
    if height < FLOOR + 0.12:
        return shade((235, 232, 225), depth)
    return shade((205, 198, 182), depth)


def color(x, y, z):
    """The color seen along a direction: x right, y up, z forward."""
    hits = [((RIGHT if x > 0 else LEFT) / x, 'side') if x else (1e9, '')]
    hits.append(((CEILING if y > 0 else FLOOR) / y, 'level') if y else (1e9, ''))
    hits.append((BACK / z, 'back') if z > 0 else (1e9, ''))
    distance, surface = min(hits)
    px, py, pz = x * distance, y * distance, z * distance
    if surface == 'side':
        return wall(pz, py, pz)
    if surface == 'back':
        return wall(px + 4.4, py, pz)
    if y > 0:
        lamp = abs(px - 0.2) < 0.5 and (pz % 2.4) < 0.5
        return (255, 252, 240) if lamp else shade((232, 230, 226), pz)
    board = math.floor(px / 0.16)
    joint = px / 0.16 - board < 0.05 or (pz / 1.2 + board * 0.37) % 1 < 0.012
    tone = 0.45 if joint else BOARDS[(board * 31 + math.floor(pz / 1.2 + board * 0.37)) % 400]
    return shade(tuple(channel * tone for channel in (168, 120, 78)), pz)


width, height = WIDTH * SCALE, HEIGHT * SCALE
focal = FOCAL * width / SENSOR
pixels = []
for row in range(height):
    for column in range(width):
        x, y, z = column + 0.5 - width / 2, height / 2 - row - 0.5, focal
        y, z = y * math.cos(PITCH) + z * math.sin(PITCH), z * math.cos(PITCH) - y * math.sin(PITCH)
        x, z = x * math.cos(YAW) + z * math.sin(YAW), z * math.cos(YAW) - x * math.sin(YAW)
        pixels.append(color(x, y, z))
image = Image.new('RGB', (width, height))
image.putdata(pixels)
image = image.resize((WIDTH, HEIGHT), Image.LANCZOS)

exif = Image.Exif()
details = exif.get_ifd(0x8769)
details[0xA20E] = details[0xA20F] = TiffImagePlugin.IFDRational(WIDTH * 100, int(SENSOR * 10))  # pixels per centimetre
details[0xA210] = 3
image.save('tests/sample.jpg', quality=92, exif=exif)
