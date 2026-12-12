#!/usr/bin/env python3
"""
Pure-Python Debian (.deb) package builder (ar + control.tar.gz + data.tar.gz).
Zero dependency on Homebrew / dpkg-deb so macOS CI builds finish in seconds.
"""

import io
import os
import sys
import tarfile
import time
from pathlib import Path


def ar_entry(name: str, payload: bytes, mtime: int) -> bytes:
    header = (
        f"{name:<16}"
        f"{mtime:<12}"
        f"{0:<6}"
        f"{0:<6}"
        f"{'100644':<8}"
        f"{len(payload):<10}"
        "`\n"
    ).encode("ascii")
    pad = b"\n" if (len(payload) % 2 == 1) else b""
    return header + payload + pad


def make_tar_gz(root_dir: Path) -> bytes:
    buf = io.BytesIO()
    mtime = int(time.time())
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        for path in sorted(root_dir.rglob("*")):
            rel = "./" + path.relative_to(root_dir).as_posix()
            ti = tarfile.TarInfo(name=rel)
            ti.mtime = mtime
            ti.uid = 0
            ti.gid = 0
            ti.uname = "root"
            ti.gname = "wheel"
            if path.is_dir():
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                tf.addfile(ti)
            else:
                data = path.read_bytes()
                ti.type = tarfile.REGTYPE
                ti.size = len(data)
                ti.mode = 0o755 if os.access(path, os.X_OK) else 0o644
                tf.addfile(ti, io.BytesIO(data))
    return buf.getvalue()


def build_deb(stage_dir: Path, out_deb: Path) -> None:
    debian_dir = stage_dir / "DEBIAN"
    control_file = debian_dir / "control"
    if not control_file.is_file():
        raise FileNotFoundError(f"Missing DEBIAN/control in {stage_dir}")

    mtime = int(time.time())

    # 1. control.tar.gz
    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz") as tf:
        ctrl_bytes = control_file.read_bytes()
        if not ctrl_bytes.endswith(b"\n"):
            ctrl_bytes += b"\n"
        ti = tarfile.TarInfo(name="./control")
        ti.size = len(ctrl_bytes)
        ti.mtime = mtime
        ti.mode = 0o644
        ti.uid = 0
        ti.gid = 0
        tf.addfile(ti, io.BytesIO(ctrl_bytes))

    # 2. data.tar.gz (everything in stage_dir except DEBIAN/)
    data_buf = io.BytesIO()
    with tarfile.open(fileobj=data_buf, mode="w:gz") as tf:
        for path in sorted(stage_dir.rglob("*")):
            if path == debian_dir or debian_dir in path.parents:
                continue
            rel = "./" + path.relative_to(stage_dir).as_posix()
            ti = tarfile.TarInfo(name=rel)
            ti.mtime = mtime
            ti.uid = 0
            ti.gid = 0
            if path.is_dir():
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                tf.addfile(ti)
            else:
                raw = path.read_bytes()
                ti.type = tarfile.REGTYPE
                ti.size = len(raw)
                ti.mode = 0o755 if path.suffix == ".dylib" else 0o644
                tf.addfile(ti, io.BytesIO(raw))

    ar_blob = (
        b"!<arch>\n"
        + ar_entry("debian-binary", b"2.0\n", mtime)
        + ar_entry("control.tar.gz", ctrl_buf.getvalue(), mtime)
        + ar_entry("data.tar.gz", data_buf.getvalue(), mtime)
    )
    out_deb.parent.mkdir(parents=True, exist_ok=True)
    out_deb.write_bytes(ar_blob)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: make_deb.py <stage_dir> <output.deb>", file=sys.stderr)
        sys.exit(1)
    build_deb(Path(sys.argv[1]), Path(sys.argv[2]))
