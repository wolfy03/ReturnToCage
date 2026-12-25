"""Playable spans, in map pixels. Kept in sync with GroundSpace by test_ground_space."""

from math import radians, sin

BACK, FRONT = -164, 128
LEDGE_BACK, LEDGE_FRONT = -46, 6
MIN_GROUND_HEIGHT = 64
OAK_Z = -95
DECORATION_Z = -36
PROJECTION = sin(radians(27))


def is_ledge(size):
    return size[1] <= size[0] and size[1] < MIN_GROUND_HEIGHT


def depth_span(size, offset=0):
    width, height = size
    if height > width:
        return None  # wall
    if height >= MIN_GROUND_HEIGHT:
        return BACK, FRONT
    return offset + LEDGE_BACK, offset + LEDGE_FRONT


def supports_depth(size, z, offset=0):
    span = depth_span(size, offset)
    return span is not None and span[0] <= z <= span[1]
