"""Build the installable addon from its TOC using the Python standard library."""
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]


def package():
    toc = ROOT / "AmmoBuddy.toc"
    lines = toc.read_text(encoding="utf-8").splitlines()
    if "## Interface: 16001" not in lines:
        raise ValueError("Expected Forever interface 16001")
    version = next(line.removeprefix("## Version: ") for line in lines if line.startswith("## Version: "))
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Invalid release version")
    sources = [line for line in lines if line.strip() and not line.startswith("#")]
    if sorted(sources) != sorted(path.name for path in ROOT.glob("*.lua")):
        raise ValueError("The TOC must list each runtime Lua file exactly once")
    files = [toc.name, *sources, "README.md", "LICENSE"]
    output = ROOT / "dist" / f"AmmoBuddy-{version}.zip"
    output.parent.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as temp:
        archive = Path(temp) / output.name
        with ZipFile(archive, "w") as z:
            for name in files:
                entry = ZipInfo(f"AmmoBuddy/{name}")
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                z.writestr(entry, (ROOT / name).read_bytes(), compress_type=ZIP_DEFLATED)
        with ZipFile(archive) as z:
            if z.testzip() or any(z.read(f"AmmoBuddy/{f}") != (ROOT / f).read_bytes() for f in files):
                raise ValueError("Release contents failed verification")
        archive.replace(output)
    print(output.relative_to(ROOT))


if __name__ == "__main__":
    package()
