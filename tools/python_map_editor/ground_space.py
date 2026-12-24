"""Playable spans, in map pixels. Kept in sync with GroundSpace by test_ground_space."""

from math import radians, sin

BACK, FRONT = -164, 128
LEDGE_BACK, LEDGE_FRONT = -46, 6
MIN_GROUND_HEIGHT = 64
OAK_Z = -95
PROJECTION = sin(radians(27))


def depth_span(size):
    width, height = size
    if height > width:
        return None  # wall
    if height >= MIN_GROUND_HEIGHT:
        return BACK, FRONT
    return LEDGE_BACK, LEDGE_FRONT


def supports_depth(size, z):
    span = depth_span(size)
    return span is not None and span[0] <= z <= span[1]
