"""Read simple Godot text resource fields without executing project scripts."""

import re

from source_region import relative_path
from terrain_atlas import project_file


def resource_text(root, path, suffix):
    relative = relative_path(path.removeprefix("res://"), suffix)
    with project_file(root, relative).open("rb") as stream:
        data = stream.read(1024 * 1024 + 1)
    if len(data) > 1024 * 1024:
        raise ValueError("Oversized resource")
    return data.decode("utf-8-sig")


def external_refs(text):
    refs = {}
    for header in re.findall(r'(?m)^\[ext_resource ([^\n]+)\]', text):
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', header))
        if "path" in attrs:
            refs[attrs["id"]] = attrs["path"]
    return refs


def property_value(text, name, default=""):
    match = re.search(rf"(?m)^{name}\s*=\s*(.*)$", text)
    return match[1].strip() if match else default


def reference_id(value):
    match = re.fullmatch(r'ExtResource\("([^"]+)"\)', value)
    if not match:
        raise ValueError("Missing external reference")
    return match[1]


def vector(text, name, default):
    value = property_value(text, name)
    if not value:
        return default
    x, y = map(float, value.removeprefix("Vector2(").removesuffix(")").split(","))
    if not (abs(x) <= 10000 and abs(y) <= 10000):
        raise ValueError("Invalid vector")
    return x, y
