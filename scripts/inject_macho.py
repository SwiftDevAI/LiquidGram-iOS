#!/usr/bin/env python3
"""
Pure-Python Mach-O 64-bit & Universal (FAT) LC_LOAD_DYLIB injector +
build-time dyld4 LC_DYLD_CHAINED_FIXUPS symbol rebinder (zero runtime vm_protect!).
"""

import argparse
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC_BE = 0xCAFEBABE

LC_LOAD_DYLIB = 0x0000000C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_SEGMENT_64 = 0x00000019
LC_DYLD_CHAINED_FIXUPS = 0x80000034

DEPENDENT_DYLIB_CMDS = (
    LC_LOAD_DYLIB,
    LC_LOAD_WEAK_DYLIB,
    LC_REEXPORT_DYLIB,
    LC_LOAD_UPWARD_DYLIB,
)

# Exact same byte lengths so LC_DYLD_CHAINED_FIXUPS string-pool offsets never shift!
SECITEM_SYMBOL_REMAP: dict[bytes, bytes] = {
    b"_SecItemAdd": b"_LG_SecIAdd",
    b"_SecItemCopyMatching": b"_LG_SecICopyMatching",
    b"_SecItemDelete": b"_LG_SecIDelete",
    b"_SecItemUpdate": b"_LG_SecIUpdate",
}

MACH_HEADER_64_FMT = "<IIIIIIII"  # magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved
MACH_HEADER_64_SIZE = 32


def align8(n: int) -> int:
    return (n + 7) & ~7


def inject_slice(buf: bytearray, slice_offset: int, slice_size: int, dylib_path: str, weak: bool = False) -> tuple[bool, int]:
    """
    Injects `dylib_path` into a 64-bit Mach-O slice if not already present.
    Returns `(was_modified, dylib_1_based_ordinal)`.
    """
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from(
        MACH_HEADER_64_FMT, buf, slice_offset
    )
    if magic != MH_MAGIC_64:
        raise ValueError(f"Unsupported Mach-O slice magic 0x{magic:08x} at offset {slice_offset}")

    path_bytes = dylib_path.encode("utf-8") + b"\x00"
    raw_cmd_len = 24 + len(path_bytes)
    cmdsize = align8(raw_cmd_len)
    padded_path = path_bytes.ljust(cmdsize - 24, b"\x00")

    cmd_offset = slice_offset + MACH_HEADER_64_SIZE
    end_of_cmds = cmd_offset + sizeofcmds
    min_section_offset = slice_size

    dep_ordinal = 0
    pos = cmd_offset
    for _ in range(ncmds):
        cmd, csize = struct.unpack_from("<II", buf, pos)
        if csize < 8:
            raise ValueError(f"Corrupt load command size {csize} at offset {pos}")

        if cmd in DEPENDENT_DYLIB_CMDS:
            dep_ordinal += 1
            str_off = struct.unpack_from("<I", buf, pos + 8)[0]
            raw_name = bytes(buf[pos + str_off : pos + csize]).split(b"\x00", 1)[0].decode("utf-8", "replace")
            if raw_name == dylib_path:
                return False, dep_ordinal  # Already injected (idempotent)

        elif cmd == LC_SEGMENT_64:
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
    return True, dep_ordinal + 1


def _rebind_chained_secitem_slice(
    buf: bytearray,
    slice_offset: int,
    slice_size: int,
    dylib_path: str,
) -> int:
    """
    If this Mach-O 64-bit slice imports any `_SecItem*` symbol via `LC_DYLD_CHAINED_FIXUPS`,
    injects `dylib_path` as a dependent dylib and rewrites those `dyld_chained_import` records
    in-place to point to `_LG_SecI*` in `dylib_path` — zero runtime `vm_protect` on `__DATA_CONST`!
    Returns the number of rebound imports in this slice.
    """
    magic, _, _, _, ncmds, _, _, _ = struct.unpack_from(MACH_HEADER_64_FMT, buf, slice_offset)
    if magic != MH_MAGIC_64:
        return 0

    cf_dataoff = 0
    cf_datasize = 0
    pos = slice_offset + MACH_HEADER_64_SIZE
    for _ in range(ncmds):
        cmd, csize = struct.unpack_from("<II", buf, pos)
        if cmd == LC_DYLD_CHAINED_FIXUPS:
            cf_dataoff, cf_datasize = struct.unpack_from("<II", buf, pos + 8)
            break
        pos += csize

    if cf_dataoff == 0 or cf_datasize < 28:
        return 0

    cf_abs = slice_offset + cf_dataoff
    (
        _fixups_version,
        _starts_offset,
        imports_offset,
        symbols_offset,
        imports_count,
        imports_format,
        symbols_format,
    ) = struct.unpack_from("<IIIIIII", buf, cf_abs)

    # DYLD_CHAINED_IMPORT = 1 (4-byte entries), uncompressed symbol pool (symbols_format == 0)
    if imports_format != 1 or symbols_format != 0 or imports_count == 0:
        return 0

    imports_base = cf_abs + imports_offset
    symbols_base = cf_abs + symbols_offset

    # First pass: locate matching _SecItem* imports and verify no string-pool tail overlap
    all_name_offsets: set[int] = set()
    matches: list[tuple[int, int, int, bytes, bytes]] = []
    for idx in range(imports_count):
        entry_val = struct.unpack_from("<I", buf, imports_base + idx * 4)[0]
        weak_bit = (entry_val >> 8) & 0x1
        name_off = (entry_val >> 9) & 0x7FFFFF
        all_name_offsets.add(name_off)
        s_start = symbols_base + name_off
        nul_pos = buf.find(b"\x00", s_start, cf_abs + cf_datasize)
        if nul_pos < 0:
            continue
        sym_bytes = bytes(buf[s_start:nul_pos])
        if sym_bytes in SECITEM_SYMBOL_REMAP:
            new_bytes = SECITEM_SYMBOL_REMAP[sym_bytes]
            assert len(new_bytes) == len(sym_bytes)
            matches.append((idx, weak_bit, name_off, sym_bytes, new_bytes))

    if not matches:
        return 0

    # Ensure inject_slice adds (or finds) dylib_path and gives us its 1-based ordinal (must fit in 1..251)
    _, target_ordinal = inject_slice(buf, slice_offset, slice_size, dylib_path, weak=False)
    if target_ordinal <= 0 or target_ordinal > 251:
        return 0

    rebound = 0
    for idx, weak_bit, name_off, sym_bytes, new_bytes in matches:
        # Ensure no other import points into the middle of this string (suffix merging guard)
        has_mid_ref = any((name_off < other < name_off + len(sym_bytes) + 1) for other in all_name_offsets)
        if has_mid_ref:
            continue
        s_start = symbols_base + name_off
        buf[s_start : s_start + len(new_bytes)] = new_bytes
        new_entry = (target_ordinal & 0xFF) | ((weak_bit & 0x1) << 8) | ((name_off & 0x7FFFFF) << 9)
        struct.pack_into("<I", buf, imports_base + idx * 4, new_entry)
        rebound += 1

    return rebound


def rebind_chained_secitem_imports(binary_path: Path, dylib_install_path: str) -> int:
    """
    Scans `binary_path` (single-arch 64-bit or FAT Mach-O) for `_SecItem*` imports in
    `LC_DYLD_CHAINED_FIXUPS`, injects `dylib_install_path` if matches exist, and rebinds
    them to `_LG_SecI*`. Returns total rebound import count across slices.
    """
    buf = bytearray(binary_path.read_bytes())
    if len(buf) < MACH_HEADER_64_SIZE:
        return 0

    be_magic = struct.unpack_from(">I", buf, 0)[0]
    le_magic = struct.unpack_from("<I", buf, 0)[0]
    total_rebound = 0

    if be_magic == FAT_MAGIC_BE:
        nfat_arch = struct.unpack_from(">I", buf, 4)[0]
        for idx in range(nfat_arch):
            _, _, arch_offset, arch_size, _ = struct.unpack_from(">IIIII", buf, 8 + idx * 20)
            slice_magic = struct.unpack_from("<I", buf, arch_offset)[0]
            if slice_magic == MH_MAGIC_64:
                total_rebound += _rebind_chained_secitem_slice(buf, arch_offset, arch_size, dylib_install_path)
    elif le_magic == MH_MAGIC_64:
        total_rebound += _rebind_chained_secitem_slice(buf, 0, len(buf), dylib_install_path)

    if total_rebound > 0:
        binary_path.write_bytes(buf)
    return total_rebound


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
                changed, _ = inject_slice(buf, arch_offset, arch_size, dylib_install_path, weak=weak)
                if changed:
                    modified_slices += 1
    elif le_magic == MH_MAGIC_64:
        changed, _ = inject_slice(buf, 0, len(buf), dylib_install_path, weak=weak)
        if changed:
            modified_slices += 1
    else:
        raise ValueError(f"Unrecognized Mach-O magic: 0x{le_magic:08x}")

    if modified_slices > 0:
        binary_path.write_bytes(buf)
    return modified_slices


def main() -> int:
    parser = argparse.ArgumentParser(description="Inject LC_LOAD_DYLIB into a 64-bit / FAT Mach-O binary.")
    parser.add_argument("binary", type=Path, help="Path to target Mach-O executable")
    parser.add_argument("dylib_path", help="Install path, e.g. @executable_path/Frameworks/LiquidGramFramework.framework/LiquidGramFramework")
    parser.add_argument("--weak", action="store_true", help="Use LC_LOAD_WEAK_DYLIB instead of LC_LOAD_DYLIB")
    args = parser.parse_args()

    count = inject_dylib(args.binary, args.dylib_path, weak=args.weak)
    print(f"[inject_macho] Updated {count} Mach-O slice(s) in {args.binary} -> {args.dylib_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
