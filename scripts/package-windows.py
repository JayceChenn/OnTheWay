"""Package an offline desktop build or the earlier command-line preview."""
import argparse
import hashlib
import json
import tempfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
NODE = "26.12.1"
CHECKSUMS = {
    "arm64": "34567581ee63967b37afb6b7a0cc63a2d550a43d5d838adb75982d7e356f2e2c",
    "x64": "b3efd5c70cba3308ed46e7e699a9b8aac075bbc6b027fcb39c84c31acc25e2b4",
}


def build(arch, archive, output_dir, desktop=None):
    prefix = f"node-v{NODE}-win-{arch}"
    version = json.loads((ROOT / "package.json").read_text())["version"]
    output_dir.mkdir(parents=True, exist_ok=True)
    suffix = "" if desktop else "-preview"
    destination = output_dir / f"OnTheWay-{version}-Windows-{arch}{suffix}.zip"
    with archive.open("rb") as runtime:
        if hashlib.sha256(runtime.read()).hexdigest() != CHECKSUMS[arch]:
            raise ValueError(f"Expected the official {prefix}.zip")
        with ZipFile(runtime) as node, tempfile.TemporaryDirectory(dir=output_dir) as tmp:
            staged = Path(tmp) / destination.name
            with ZipFile(staged, "w", compression=ZIP_DEFLATED) as out:
                for name in ("node.exe", "LICENSE"):
                    out.writestr(f"runtime/{name}", node.read(f"{prefix}/{name}"))
                for folder in ("src", "web"):
                    for path in sorted((ROOT / folder).rglob("*")):
                        if path.is_file():
                            out.write(path, path.relative_to(ROOT))
                for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES", "integrations/deepseek/adapter.mjs"):
                    out.write(ROOT / name, name)
                for module in ("paths.mjs", "server.mjs"):
                    out.write(ROOT / "native/windows" / module, f"native/windows/{module}")
                if desktop:
                    out.write(desktop, "OnTheWay.exe")
                    out.write(ROOT / "native/windows/service.mjs", "native/windows/service.mjs")
                    for directory in ("skins/builtin", "skins/assets/milkfrog"):
                        for path in sorted((ROOT / directory).iterdir()):
                            if path.is_file():
                                out.write(path, path.relative_to(ROOT))
                    out.write(ROOT / "native/windows/desktop.md", "README.md")
                else:
                    out.write(ROOT / "native/windows/preview.mjs", "native/windows/preview.mjs")
                    cmd = (ROOT / "native/windows/OnTheWay.cmd").read_text()
                    out.writestr("OnTheWay.cmd", cmd.replace("\n", "\r\n").encode("ascii"))
                    out.write(ROOT / "native/windows/README.md", "README.md")
            staged.replace(destination)
    return destination


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=CHECKSUMS)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--desktop", type=Path, help="Compiled WPF desktop executable")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    output = args.output or ROOT / "dist" / ("windows" if args.desktop else "windows-preview")
    print(build(args.arch, args.archive, output, args.desktop))
