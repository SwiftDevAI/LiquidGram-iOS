#!/usr/bin/env python3
"""
Unit tests for scripts/inject_macho.py & scripts/patch_ipa.py using a synthetic
arm64 Mach-O 64-bit executable and IPA bundle.
"""

import plistlib
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

from inject_macho import (  # noqa: E402
    LC_LOAD_DYLIB,
    LC_SEGMENT_64,
    MACH_HEADER_64_FMT,
    MH_MAGIC_64,
    inject_dylib,
)
from patch_ipa import patch_ipa  # noqa: E402


def build_synthetic_arm64_macho() -> bytes:
    """Builds a valid 64-bit arm64 Mach-O header with 1 __TEXT segment, 1 __text section at 0x1000."""
    # segment_command_64 (72 bytes) + 1 section_64 (80 bytes) = 152 bytes
    seg_cmdsize = 72 + 80
    segname = b"__TEXT".ljust(16, b"\x00")
    seg_hdr = struct.pack(
        "<II16sQQQQIIII",
        LC_SEGMENT_64,
        seg_cmdsize,
        segname,
        0x100000000,  # vmaddr
        0x4000,       # vmsize
        0,            # fileoff
        0x2000,       # filesize
        5,            # maxprot
        5,            # initprot
        1,            # nsects
        0,            # flags
    )
    sectname = b"__text".ljust(16, b"\x00")
    sect_hdr = struct.pack(
        "<16s16sQQIIIIIIII",
        sectname,
        segname,
        0x100001000,  # addr
        0x100,        # size
        0x1000,       # offset (4096 bytes of header padding!)
        2,            # align
        0,            # reloff
        0,            # nreloc
        0x80000400,   # flags
        0,
        0,
        0,
    )
    mach_hdr = struct.pack(
        MACH_HEADER_64_FMT,
        MH_MAGIC_64,
        0x0100000C,  # CPU_TYPE_ARM64
        0,
        2,           # MH_EXECUTE
        1,           # ncmds
        seg_cmdsize,
        0x00200085,
        0,
    )
    body = bytearray(0x2000)
    header_blob = mach_hdr + seg_hdr + sect_hdr
    body[: len(header_blob)] = header_blob
    body[0x1000:0x1004] = b"\xc0\x03\x5f\xd6"  # arm64 `ret`
    return bytes(body)


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        tdir = Path(tmp)

        # 1. Direct Mach-O injection + idempotency check
        bin_path = tdir / "Telegram"
        bin_path.write_bytes(build_synthetic_arm64_macho())

        target_lc = "@executable_path/Frameworks/LiquidGram.dylib"
        changed = inject_dylib(bin_path, target_lc)
        assert changed == 1, f"Expected 1 modified slice, got {changed}"

        # Idempotent second call must return 0
        changed_again = inject_dylib(bin_path, target_lc)
        assert changed_again == 0, "Expected idempotent 0 on duplicate injection"

        raw = bin_path.read_bytes()
        _, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from(MACH_HEADER_64_FMT, raw, 0)
        assert ncmds == 2, f"Expected ncmds == 2, got {ncmds}"
        cmd2, csize2 = struct.unpack_from("<II", raw, 32 + 152)
        assert cmd2 == LC_LOAD_DYLIB
        assert target_lc.encode() in raw[32 + 152 : 32 + 152 + csize2]

        # 2. Full end-to-end IPA patcher pipeline test (including iOS 26 Extensions/WidgetRuntime.appex)
        app_dir = tdir / "stage" / "Payload" / "Telegram.app"
        (app_dir / "Watch").mkdir(parents=True)
        (app_dir / "PlugIns" / "Share.appex").mkdir(parents=True)
        (app_dir / "Extensions" / "WidgetRuntime.appex").mkdir(parents=True)
        (app_dir / "Extensions" / "Telegram.appexpt").write_bytes(b"stub")
        (app_dir / "Telegram").write_bytes(build_synthetic_arm64_macho())
        orig_assets_car = b"ORIGINAL_17MB_TELEGRAM_UI_ASSETS_CAR_SENTINEL" * 200
        (app_dir / "Assets.car").write_bytes(orig_assets_car)
        with (app_dir / "Info.plist").open("wb") as fp:
            plistlib.dump(
                {
                    "CFBundleExecutable": "Telegram",
                    "CFBundleIdentifier": "ph.telegra.Telegraph",
                    "CFBundleDisplayName": "Telegram",
                    "CFBundleIcons": {
                        "CFBundlePrimaryIcon": {
                            "CFBundleIconName": "Telegram",
                            "CFBundleIconFiles": ["Telegram60x60"],
                        }
                    },
                    "UISupportedDevices": ["iPhone16,2"],
                },
                fp,
            )

        base_ipa = tdir / "BaseTelegram.ipa"
        with zipfile.ZipFile(base_ipa, "w") as zf:
            for p in (tdir / "stage" / "Payload").rglob("*"):
                zf.write(p, p.relative_to(tdir / "stage"))

        fake_dylib = tdir / "LiquidGram.dylib"
        fake_dylib.write_bytes(build_synthetic_arm64_macho())

        out_ipa = tdir / "LiquidGram-Patched.ipa"
        patch_ipa(
            input_ipa=base_ipa,
            dylib_file=fake_dylib,
            output_ipa=out_ipa,
            custom_name="LiquidGram",
            custom_bundle_id="ph.telegra.LiquidGram",
            keep_extensions=False,
        )

        assert out_ipa.is_file()
        with zipfile.ZipFile(out_ipa, "r") as zf:
            names = set(zf.namelist())
            # CRITICAL: Original Assets.car must be preserved 100% byte-for-byte intact!
            assert zf.read("Payload/Telegram.app/Assets.car") == orig_assets_car
            assert "Payload/Telegram.app/Frameworks/LiquidGramFramework.framework/LiquidGramFramework" in names
            assert "Payload/Telegram.app/Frameworks/LiquidGramFramework.framework/Info.plist" in names
            fw_pl = plistlib.loads(zf.read("Payload/Telegram.app/Frameworks/LiquidGramFramework.framework/Info.plist"))
            assert fw_pl["CFBundlePackageType"] == "FMWK"
            assert fw_pl["CFBundleIdentifier"] == "ph.telegra.LiquidGram.LiquidGram"
            assert "Payload/Telegram.app/LGAppIcon60x60@3x.png" in names
            assert "Payload/Telegram.app/Telegram60x60@3x.png" in names
            assert "Payload/Telegram.app/Telegram76x76@2x~ipad.png" in names
            assert "Payload/Telegram.app/BlueClassicIcon@3x.png" in names
            assert "Payload/Telegram.app/IconDefault-60@3x.png" in names
            assert "Payload/Telegram.app/AppIcon1024x1024.png" in names
            assert "iTunesArtwork" in names
            assert not any("Watch" in n for n in names)
            assert not any("PlugIns" in n for n in names)
            assert not any("Extensions" in n for n in names)
            assert not any(".appex" in n for n in names)
            patched_plist = plistlib.loads(zf.read("Payload/Telegram.app/Info.plist"))
            assert patched_plist["CFBundleDisplayName"] == "LiquidGram"
            assert patched_plist["CFBundleIdentifier"] == "ph.telegra.LiquidGram"
            assert "UISupportedDevices" not in patched_plist
            assert "CFBundleIconName" not in patched_plist
            assert "CFBundleIconName" not in patched_plist["CFBundleIcons"]["CFBundlePrimaryIcon"]
            assert "LGAppIcon60x60" in patched_plist["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
            assert "Telegram60x60" in patched_plist["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
            assert "LiquidGramGlass" in patched_plist["CFBundleIcons"]["CFBundleAlternateIcons"]

    print("[PASS] All Mach-O arm64 LC_LOAD_DYLIB & IPA Patching pipeline tests passed!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
