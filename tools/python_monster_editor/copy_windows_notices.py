"""Copy the licenses for the Python and Qt runtime shipped in the Windows bundle."""

import importlib.metadata as metadata
from pathlib import Path
import shutil
import sys


def main(output):
    output.mkdir()
    upstream = Path(__file__).resolve().parents[1] / "python_map_editor" / "upstream_licenses"
    for name in ("LGPL-3.0-only.txt", "GPL-3.0-only.txt"):
        shutil.copyfile(upstream / name, output / name)
    shutil.copyfile(Path(sys.base_prefix) / "LICENSE.txt", output / "Python-LICENSE.txt")

    for name in ("PySide6-Essentials", "shiboken6", "PyInstaller"):
        distribution = metadata.distribution(name)
        for entry in distribution.files or ():
            if not (entry.name.lower().startswith(("license", "copying", "notice")) or "licenses" in entry.parts):
                continue
            source = distribution.locate_file(entry)
            if source.is_file():
                target = (output / name).joinpath(*entry.parts[-2:])
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
