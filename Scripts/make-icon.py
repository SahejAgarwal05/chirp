#!/usr/bin/env python3
"""Package the source logo as a native .icns using macOS sips and stdlib only."""

from pathlib import Path
import struct
import subprocess
import tempfile


def main():
    root = Path(__file__).resolve().parent.parent
    source = root / "Resources/Branding/logo.png"
    output = root / "Resources/AppIcon.icns"
    entries = [
        ("icp4", 16), ("icp5", 32), ("icp6", 64),
        ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
        ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512),
    ]
    chunks = []
    with tempfile.TemporaryDirectory(prefix="signal-finder-icon-") as directory:
        for kind, pixels in entries:
            png = Path(directory) / f"{kind}.png"
            subprocess.run(
                ["sips", "-z", str(pixels), str(pixels), str(source), "--out", str(png)],
                check=True, capture_output=True,
            )
            data = png.read_bytes()
            chunks.append(kind.encode("ascii") + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(chunks)
    output.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
    print(f"Packaged {output.relative_to(root)} from {source.relative_to(root)}")


if __name__ == "__main__":
    main()
