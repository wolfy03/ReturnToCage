from pathlib import Path

source = Path(SPECPATH)
analysis = Analysis([str(source / "main.py")], pathex=[str(source)])
# Match the Map Editor bundle: vendor ICU DLLs can shadow the Windows ICU exports Qt needs.
analysis.binaries = [
    entry for entry in analysis.binaries
    if not Path(entry[0]).name.lower().startswith(("icuuc", "icuin", "icudt", "icu.dll"))
]
archive = PYZ(analysis.pure)
executable = EXE(
    archive,
    analysis.scripts,
    [],
    exclude_binaries=True,
    name="ReturnToCageMonsterEditor",
    console=False,
    upx=False,
)
distribution = COLLECT(
    executable,
    analysis.binaries,
    analysis.datas,
    name="ReturnToCageMonsterEditor",
    upx=False,
)
