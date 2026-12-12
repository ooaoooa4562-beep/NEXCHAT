"""Check CPU architectures of installed Flutter and TDLib runtimes."""
from pathlib import Path
import sys
from zipfile import ZipFile

path = Path(sys.argv[1])
with ZipFile(path) as apk:
    for abi, (width, machine) in {
        "armeabi-v7a": (1, 40), "arm64-v8a": (2, 183), "x86_64": (2, 62)
    }.items():
        libs = ["libtdjson.so", "libflutter.so"]
        if "release" in path.name:
            libs.append("libapp.so")
        for lib in libs:
            with apk.open(f"lib/{abi}/{lib}") as stream:
                header = stream.read(20)
            if (header[:4] != b"\x7fELF" or header[4:6] != bytes((width, 1))
                    or int.from_bytes(header[18:20], "little") != machine):
                raise ValueError(f"Wrong architecture: {abi}/{lib}")
        print(f"{abi} verified: {', '.join(libs)}")
