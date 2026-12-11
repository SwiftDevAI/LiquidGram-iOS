#!/usr/bin/env python3
"""
Pure-Python Mach-O 64-bit & Universal (FAT) LC_LOAD_DYLIB injector.
Requires zero external binaries (no optool / insert_dylib build issues on Xcode 16+).
"""

import argparse
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC_BE = 0xCAFEBABE

LC_LOAD_DYLIB = 0x0000000C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_SEGMENT_64 = 0x00000019

MACH_HEADER_64_FMT = "<IIIIIIII"  # magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved
MACH_HEADER_64_SIZE = 32


def align8(n: int) -> int:
    return (n + 7) & ~7


def inject_slice(buf: bytearray, slice_offset: int, slice_size: int, dylib_path: str, weak: bool = False) -> bool:
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from(
        MACH_HEADER_64_FMT, buf, slice_offset
    )
    if magic != MH_MAGIC_64:
        raise ValueError(f"Unsupported Mach-O slice magic 0x{magic:08x} at offset {slice_offset}")

    path_bytes = dylib_path.encode("utf-8") + b"\x00"
    # struct dylib_command: cmd(4), cmdsize(4), name_offset(4=24), timestamp(4), current_version(4), compat_version(4)
    raw_cmd_len = 24 + len(path_bytes)
    cmdsize = align8(raw_cmd_len)
    padded_path = path_bytes.ljust(cmdsize - 24, b"\x00")

    cmd_offset = slice_offset + MACH_HEADER_64_SIZE
    end_of_cmds = cmd_offset + sizeofcmds
    min_section_offset = slice_size

    pos = cmd_offset
    for _ in range(ncmds):
        cmd, csize = struct.unpack_from("<II", buf, pos)
        if csize < 8:
            raise ValueError(f"Corrupt load command size {csize} at offset {pos}")

        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB):
            str_off = struct.unpack_from("<I", buf, pos + 8)[0]
            raw_name = bytes(buf[pos + str_off : pos + csize]).split(b"\x00", 1)[0].decode("utf-8", "replace")
            if raw_name == dylib_path:
                return False  # Already injected (idempotent)

        elif cmd == LC_SEGMENT_64:
            # segment_command_64 is 72 bytes, followed by nsects * section_64 (80 bytes each)
            nsects = struct.unpack_from("<I", buf, pos + 64)[0]
            sect_pos = pos + 72
            for _s in range(nsects):
                sect_size = struct.unpack_from("<Q", buf, sect_pos + 40)[0]
                sect_file_off = struct.unpack_from("<I", buf, sect_pos + 48)[0]
                if sect_size > 0 and sect_file_off > 0:
                    min_section_offset = min(min_section_offset, sect_file_off)
                sect_pos += 80

        pos += csize

    available_pad = (slice_offset + min_section_offset) - end_of_cmds
    if available_pad < cmdsize:
        raise RuntimeError(
            f"Insufficient Mach-O header padding: need {cmdsize} bytes, only {available_pad} bytes available"
        )

    lc_type = LC_LOAD_WEAK_DYLIB if weak else LC_LOAD_DYLIB
    new_cmd = struct.pack("<IIIIII", lc_type, cmdsize, 24, 2, 0x00010000, 0x00010000) + padded_path

    buf[end_of_cmds : end_of_cmds + cmdsize] = new_cmd
    struct.pack_into(
        MACH_HEADER_64_FMT,
        buf,
        slice_offset,
        magic,
        cputype,
        cpusubtype,
        filetype,
        ncmds + 1,
        sizeofcmds + cmdsize,
        flags,
        reserved,
    )
    return True


def inject_dylib(binary_path: Path, dylib_install_path: str, weak: bool = False) -> int:
    buf = bytearray(binary_path.read_bytes())
    if len(buf) < MACH_HEADER_64_SIZE:
        raise ValueError("Binary too small to be a valid Mach-O executable")

    be_magic = struct.unpack_from(">I", buf, 0)[0]
    le_magic = struct.unpack_from("<I", buf, 0)[0]
    modified_slices = 0

    if be_magic == FAT_MAGIC_BE:
        nfat_arch = struct.unpack_from(">I", buf, 4)[0]
        for idx in range(nfat_arch):
            _, _, arch_offset, arch_size, _ = struct.unpack_from(">IIIII", buf, 8 + idx * 20)
            slice_magic = struct.unpack_from("<I", buf, arch_offset)[0]
            if slice_magic == MH_MAGIC_64:
                if inject_slice(buf, arch_offset, arch_size, dylib_install_path, weak=weak):
                    modified_slices += 1
    elif le_magic == MH_MAGIC_64:
        if inject_slice(buf, 0, len(buf), dylib_install_path, weak=weak):
            modified_slices += 1
    else:
        raise ValueError(f"Unrecognized Mach-O magic: 0x{le_magic:08x}")

    if modified_slices > 0:
        binary_path.write_bytes(buf)
    return modified_slices


def main() -> int:
    parser = argparse.ArgumentParser(description="Inject LC_LOAD_DYLIB into a 64-bit / FAT Mach-O binary.")
    parser.add_argument("binary", type=Path, help="Path to target Mach-O executable")
    parser.add_argument("dylib_path", help="Install path, e.g. @executable_path/Frameworks/LiquidGram.dylib")
    parser.add_argument("--weak", action="store_true", help="Use LC_LOAD_WEAK_DYLIB instead of LC_LOAD_DYLIB")
    args = parser.parse_args()

    count = inject_dylib(args.binary, args.dylib_path, weak=args.weak)
    print(f"[inject_macho] Updated {count} Mach-O slice(s) in {args.binary} -> {args.dylib_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
