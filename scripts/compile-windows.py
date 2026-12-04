"""Compile the WPF host with Windows .NET Framework or cross-compile with Roslyn."""
import argparse
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
LIBRARIES = ("mscorlib", "System", "System.Core", "System.Xaml", "WindowsBase",
             "PresentationCore", "PresentationFramework", "System.Drawing",
             "System.Windows.Forms", "System.Web.Extensions", "System.Xml")


def compile_host(out, refs=None, compiler=None, dotnet=None):
    out.mkdir(parents=True, exist_ok=True)
    if not compiler:
        framework = Path(os.environ["WINDIR"]) / "Microsoft.NET" / "Framework64" / "v4.0.30319"
        compiler = framework / "csc.exe"
        refs = refs or framework
    icon = out / "OnTheWay.ico"
    images = [(32, (ROOT / "web/favicon.png").read_bytes()), (256, (ROOT / "web/brand-icon.png").read_bytes())]
    offset = 6 + len(images) * 16
    directory = bytearray(struct.pack("<HHH", 0, 1, len(images)))
    for size, image in images:
        directory.extend(struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(image), offset))
        offset += len(image)
    icon.write_bytes(bytes(directory) + b"".join(data for _, data in images))
    command = [str(compiler)]
    if compiler.suffix.lower() == ".dll":
        command.insert(0, str(dotnet or shutil.which("dotnet") or "dotnet"))
    app = out / "OnTheWay.exe"
    info = json.loads((ROOT / "package.json").read_text())
    metadata = out / "AssemblyInfo.cs"
    metadata.write_text('using System.Reflection;\n[assembly: AssemblyTitle("OnTheWay")]\n'
                        '[assembly: AssemblyCompany("0xJayceChen")]\n'
                        f'[assembly: AssemblyVersion("{info["version"]}.{info["buildNumber"]}")]\n')
    command += ["/nologo", "/noconfig", "/nostdlib+", "/langversion:5", "/target:winexe",
                "/platform:anycpu", "/optimize+", "/codepage:65001", f"/win32icon:{icon}", f"/out:{app}"]
    for lib in LIBRARIES:
        path = refs / (lib + ".dll")
        if not path.exists():
            path = refs / "WPF" / (lib + ".dll")
        command.append("/reference:" + str(path))
    subprocess.run(command + [str(metadata)] + [str(p) for p in sorted((ROOT / "native/windows").glob("*.cs"))], check=True)
    return app


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/windows")
    parser.add_argument("--refs", type=Path)
    parser.add_argument("--compiler", type=Path)
    parser.add_argument("--dotnet", type=Path)
    args = parser.parse_args()
    print(compile_host(args.output, args.refs, args.compiler, args.dotnet))
