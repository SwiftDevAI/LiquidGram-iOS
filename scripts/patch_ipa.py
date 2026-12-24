#!/usr/bin/env python3
"""
Automated iOS IPA Patcher for LiquidGram (Sideloadly / SideStore / AltStore / Feather / TrollStore).

1. Unpacks a decrypted Telegram.ipa (or host .ipa).
2. Packages LiquidGram.dylib as a first-party Apple framework bundle:
   `Payload/<App>.app/Frameworks/LiquidGramFramework.framework/LiquidGramFramework` (`pkg=FMWK`),
   injects `LC_LOAD_DYLIB` into the main executable, and rebinds `_SecItem*` imports in
   `LC_DYLD_CHAINED_FIXUPS` of sibling frameworks (`TelegramUIFramework`, `MtProtoKitFramework`)
   directly to `_LG_SecI*` — zero runtime `vm_protect` on iOS 27 `SG_READ_ONLY` `__DATA_CONST`!
3. Keeps `Payload/<App>.app/Assets.car` (17.3 MB of 2,000+ Telegram UI vector icons & colors!)
   100% BYTE-FOR-BYTE INTACT while overriding `CFBundleIcons -> CFBundlePrimaryIcon` in `Info.plist`
   (removing `CFBundleIconName`) + writing `LGAppIcon*`, `Telegram60x60*`, `BlueClassicIcon*`, and
   `iTunesArtwork` so free Sideloadly and SideStore install our Liquid Glass icon automatically!
4. Strips `PlugIns/`, `Extensions/` (`WidgetRuntime.appex`), `AppClips/`, `XPCServices/`, `Watch/`,
   and `UISupportedDevices`, ad-hoc signs on macOS, and repacks the ready-to-install `.ipa`.
"""

import argparse
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from inject_macho import inject_dylib, rebind_chained_secitem_imports

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_ICON_PATH = REPO_ROOT / "Resources" / "AppIcon.png"

# Standard iOS & iPadOS bundle icon filenames + Telegram 13.5 primary (`Telegram60x60*`) & `BlueClassicIcon*` PNGs
IOS_ICON_SPECS: list[tuple[str, int]] = [
    ("LGAppIcon20x20@2x.png", 40),
    ("LGAppIcon20x20@3x.png", 60),
    ("LGAppIcon29x29@2x.png", 58),
    ("LGAppIcon29x29@3x.png", 87),
    ("LGAppIcon40x40@2x.png", 80),
    ("LGAppIcon40x40@3x.png", 120),
    ("LGAppIcon60x60@2x.png", 120),
    ("LGAppIcon60x60@3x.png", 180),
    ("LGAppIcon76x76@2x~ipad.png", 152),
    ("LGAppIcon83.5x83.5@2x~ipad.png", 167),
    # Telegram 13.5 primary loose bundle icons referenced in CFBundlePrimaryIcon
    ("Telegram60x60@2x.png", 120),
    ("Telegram60x60@3x.png", 180),
    ("Telegram76x76@2x~ipad.png", 152),
    ("Telegram83.5x83.5@2x~ipad.png", 167),
    ("AppIcon60x60@2x.png", 120),
    ("AppIcon60x60@3x.png", 180),
    ("AppIcon76x76@2x~ipad.png", 152),
    ("AppIcon1024x1024.png", 1024),
    # Telegram-iOS default & "Classic" alternate icon (bypasses Assets.car completely)
    ("IconDefault-60@2x.png", 120),
    ("IconDefault-60@3x.png", 180),
    ("IconDefault-76.png", 76),
    ("IconDefault-76@2x.png", 152),
    ("IconDefault-83.5@2x.png", 167),
    ("IconDefault-Small-40@2x.png", 80),
    ("IconDefault-Small-40@3x.png", 120),
    ("BlueClassicIcon@2x.png", 120),
    ("BlueClassicIcon@3x.png", 180),
    ("BlueClassicIconIpad.png", 76),
    ("BlueClassicIconIpad@2x.png", 152),
    ("BlueClassicIconLargeIpad@2x.png", 167),
    ("BlueClassicNotificationIcon@2x.png", 40),
    ("BlueClassicNotificationIcon@3x.png", 60),
]


def run_if_exists(cmd: list[str]) -> None:
    exe = shutil.which(cmd[0])
    if not exe:
        return
    subprocess.run([exe, *cmd[1:]], check=False)


def resize_png(src_png: Path, dst_png: Path, size_px: int) -> None:
    """Resizes src_png to an opaque RGB PNG of (size_px x size_px) using Pillow or macOS sips."""
    try:
        from PIL import Image

        with Image.open(src_png) as im:
            rgb = im.convert("RGB")
            resample = getattr(Image, "Resampling", Image).LANCZOS
            resized = rgb.resize((size_px, size_px), resample)
            resized.save(dst_png, format="PNG", optimize=True)
            return
    except ImportError:
        pass

    sips_bin = shutil.which("sips")
    if sips_bin:
        subprocess.run(
            [
                sips_bin,
                "-z",
                str(size_px),
                str(size_px),
                "-s",
                "format",
                "png",
                str(src_png),
                "--out",
                str(dst_png),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return

    shutil.copy2(src_png, dst_png)


def embed_app_icon(app_dir: Path, plist_data: dict, icon_path: Path, ipa_root_dir: Path, work_dir: Path) -> None:
    """
    Writes all iOS/iPadOS AppIcon PNGs + iTunesArtwork and switches Info.plist's primary icon
    from Assets.car (`CFBundleIconName`) to our loose bundle PNGs while keeping `Assets.car`
    (17.3 MB of internal Telegram UI icons & colors) 100% untouched!
    """
    needed_sizes = sorted({px for _, px in IOS_ICON_SPECS} | {1024})
    cache_dir = work_dir / "icon_px_cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    icon_cache: dict[int, Path] = {}
    for px in needed_sizes:
        cached_file = cache_dir / f"icon_{px}.png"
        resize_png(icon_path, cached_file, px)
        icon_cache[px] = cached_file

    for filename, px in IOS_ICON_SPECS:
        shutil.copy2(icon_cache[px], app_dir / filename)

    # Write 1024x1024 iTunesArtwork at IPA root so Sideloadly / SideStore / Feather display it immediately
    shutil.copy2(icon_cache[1024], ipa_root_dir / "iTunesArtwork")

    # CRITICAL: Do NOT touch or delete Payload/Telegram.app/Assets.car (17.3 MB of Telegram UI assets)!
    # Removing `CFBundleIconName` from Info.plist tells iOS SpringBoard to load our loose PNGs for the
    # Home Screen icon while UIImage(named:in:) inside the app still reads all 2,000+ UI icons from Assets.car!
    plist_data.pop("CFBundleIconName", None)
    plist_data.pop("CFBundleIconFile", None)

    iphone_files = [
        "LGAppIcon20x20",
        "LGAppIcon29x29",
        "LGAppIcon40x40",
        "LGAppIcon60x60",
        "Telegram60x60",
    ]
    ipad_files = [
        *iphone_files,
        "LGAppIcon76x76",
        "LGAppIcon83.5x83.5",
        "Telegram76x76",
    ]

    plist_data["CFBundleIconFiles"] = [
        "LGAppIcon60x60",
        "Telegram60x60",
        "LGAppIcon76x76",
        "LGAppIcon83.5x83.5",
    ]

    existing_icons = plist_data.get("CFBundleIcons")
    alt_icons: dict = {}
    if isinstance(existing_icons, dict) and isinstance(existing_icons.get("CFBundleAlternateIcons"), dict):
        alt_icons = dict(existing_icons["CFBundleAlternateIcons"])

    alt_icons["LiquidGramGlass"] = {
        "CFBundleIconFiles": iphone_files,
        "UIPrerenderedIcon": True,
    }

    plist_data["CFBundleIcons"] = {
        "CFBundlePrimaryIcon": {
            "CFBundleIconFiles": iphone_files,
            "UIPrerenderedIcon": True,
        },
        "CFBundleAlternateIcons": alt_icons,
    }
    plist_data["CFBundleIcons~ipad"] = {
        "CFBundlePrimaryIcon": {
            "CFBundleIconFiles": ipad_files,
            "UIPrerenderedIcon": True,
        },
        "CFBundleAlternateIcons": alt_icons,
    }


def patch_ipa(
    input_ipa: Path,
    dylib_file: Path,
    output_ipa: Path,
    custom_name: str | None = None,
    custom_bundle_id: str | None = None,
    keep_extensions: bool = False,
    icon_file: Path | None = DEFAULT_ICON_PATH,
) -> None:
    if not input_ipa.is_file():
        raise FileNotFoundError(f"Input IPA not found: {input_ipa}")
    if not dylib_file.is_file():
        raise FileNotFoundError(f"Dylib not found: {dylib_file}")

    with tempfile.TemporaryDirectory(prefix="liquidgram_ipa_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        extract_root = tmp_path / "ipa_extract"
        work_dir = tmp_path / "work"
        extract_root.mkdir(parents=True, exist_ok=True)
        work_dir.mkdir(parents=True, exist_ok=True)

        with zipfile.ZipFile(input_ipa, "r") as zf:
            zf.extractall(extract_root)

        payload_dir = extract_root / "Payload"
        apps = list(payload_dir.glob("*.app")) if payload_dir.is_dir() else []
        if not apps:
            raise RuntimeError("Invalid IPA archive: Payload/*.app not found")
        app_dir = apps[0]

        info_plist_path = app_dir / "Info.plist"
        if not info_plist_path.is_file():
            raise RuntimeError(f"Missing Info.plist in {app_dir}")

        with info_plist_path.open("rb") as fp:
            plist_data = plistlib.load(fp)

        exec_name = plist_data.get("CFBundleExecutable")
        if not exec_name:
            raise RuntimeError("CFBundleExecutable missing from Info.plist")

        main_binary = app_dir / exec_name
        if not main_binary.is_file():
            raise RuntimeError(f"Main executable not found: {main_binary}")

        os.chmod(main_binary, 0o755)

        orig_bundle_id = str(plist_data.get("CFBundleIdentifier", "ph.telegra.Telegraph"))
        effective_bundle_id = custom_bundle_id if custom_bundle_id else orig_bundle_id

        # Package LiquidGram as a standard Apple .framework bundle (Payload/<App>.app/Frameworks/LiquidGramFramework.framework)
        frameworks_dir = app_dir / "Frameworks"
        frameworks_dir.mkdir(parents=True, exist_ok=True)
        old_loose_dylib = frameworks_dir / "LiquidGram.dylib"
        if old_loose_dylib.exists():
            old_loose_dylib.unlink()

        lg_fw_dir = frameworks_dir / "LiquidGramFramework.framework"
        if lg_fw_dir.exists():
            shutil.rmtree(lg_fw_dir)
        lg_fw_dir.mkdir(parents=True, exist_ok=True)

        dest_fw_bin = lg_fw_dir / "LiquidGramFramework"
        shutil.copy2(dylib_file, dest_fw_bin)
        os.chmod(dest_fw_bin, 0o755)

        fw_info_plist: dict = {
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": "LiquidGramFramework",
            "CFBundleIdentifier": f"{effective_bundle_id}.LiquidGram",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": "LiquidGramFramework",
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": str(plist_data.get("CFBundleShortVersionString", "1.0")),
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleVersion": str(plist_data.get("CFBundleVersion", "1")),
            "MinimumOSVersion": str(plist_data.get("MinimumOSVersion", "15.0")),
            "UIDeviceFamily": plist_data.get("UIDeviceFamily", [1, 2]),
            "UIRequiredDeviceCapabilities": ["arm64"],
        }
        for dt_key in (
            "BuildMachineOSBuild",
            "DTCompiler",
            "DTPlatformBuild",
            "DTPlatformName",
            "DTPlatformVersion",
            "DTSDKBuild",
            "DTSDKName",
            "DTXcode",
            "DTXcodeBuild",
        ):
            if dt_key in plist_data:
                fw_info_plist[dt_key] = plist_data[dt_key]

        with (lg_fw_dir / "Info.plist").open("wb") as fp:
            plistlib.dump(fw_info_plist, fp)

        install_path = "@executable_path/Frameworks/LiquidGramFramework.framework/LiquidGramFramework"
        run_if_exists(["install_name_tool", "-id", install_path, str(dest_fw_bin)])

        # Strip existing signature before mutating Mach-O header on macOS
        run_if_exists(["codesign", "--remove-signature", str(main_binary)])

        slices = inject_dylib(main_binary, install_path, weak=False)
        rebound_main = rebind_chained_secitem_imports(main_binary, install_path)
        print(f"[patch_ipa] Injected {install_path} into {main_binary.name} ({slices} slice(s), {rebound_main} SecItem rebinds)")

        # Rebind _SecItem* -> _LG_SecI* in sibling frameworks' LC_DYLD_CHAINED_FIXUPS (e.g. TelegramUIFramework, MtProtoKitFramework)
        for sub_fw_dir in sorted(frameworks_dir.glob("*.framework")):
            if sub_fw_dir.name == "LiquidGramFramework.framework":
                continue
            sub_bin = sub_fw_dir / sub_fw_dir.stem
            if sub_bin.is_file():
                os.chmod(sub_bin, 0o755)
                run_if_exists(["codesign", "--remove-signature", str(sub_bin)])
                rebound = rebind_chained_secitem_imports(sub_bin, install_path)
                if rebound > 0:
                    print(f"[patch_ipa] Rebound {rebound} _SecItem* chained imports in {sub_fw_dir.name} -> LiquidGramFramework")

        # Embed custom LiquidGram AppIcon while preserving 17.3 MB Assets.car 100% untouched!
        if icon_file and icon_file.is_file():
            embed_app_icon(app_dir, plist_data, icon_file, extract_root, work_dir)
            print(f"[patch_ipa] Embedded custom iOS/iPadOS AppIcon (Assets.car preserved intact)")

        # Remove App Store device-thinning restrictions so Sideloadly / SideStore can install on any iPhone/iPad
        plist_data.pop("UISupportedDevices", None)

        # Update Info.plist metadata if requested
        if custom_name:
            plist_data["CFBundleDisplayName"] = custom_name
            plist_data["CFBundleName"] = custom_name
        if custom_bundle_id:
            plist_data["CFBundleIdentifier"] = custom_bundle_id
            for sub_fw_plist_path in frameworks_dir.glob("*.framework/Info.plist"):
                try:
                    sub_pl = plistlib.loads(sub_fw_plist_path.read_bytes())
                    sub_id = sub_pl.get("CFBundleIdentifier", "")
                    if isinstance(sub_id, str) and sub_id.startswith(orig_bundle_id + "."):
                        suffix = sub_id[len(orig_bundle_id) :]
                        sub_pl["CFBundleIdentifier"] = custom_bundle_id + suffix
                        sub_fw_plist_path.write_bytes(plistlib.dumps(sub_pl))
                except Exception:
                    pass
        plist_data["UISupportsDocumentBrowser"] = True

        with info_plist_path.open("wb") as fp:
            plistlib.dump(plist_data, fp)

        # Clean Watch app & all App Extensions (PlugIns/, iOS 26/27 Extensions/WidgetRuntime.appex, AppClips/, XPCServices/)
        for watch_dir_name in ("Watch", "com.apple.WatchPlaceholder"):
            wdir = app_dir / watch_dir_name
            if wdir.exists():
                shutil.rmtree(wdir)

        if not keep_extensions:
            for ext_dir_name in ("PlugIns", "Extensions", "AppClips", "XPCServices"):
                edir = app_dir / ext_dir_name
                if edir.exists():
                    shutil.rmtree(edir)
            for stray_ext in list(app_dir.rglob("*.appex")) + list(app_dir.rglob("*.appexpt")):
                if stray_ext.is_dir():
                    shutil.rmtree(stray_ext)
                elif stray_ext.exists():
                    stray_ext.unlink()

        mobileprov = app_dir / "embedded.mobileprovision"
        if mobileprov.exists() and not keep_extensions:
            mobileprov.unlink()

        for sig_dir in list(app_dir.rglob("_CodeSignature")):
            if sig_dir.is_dir():
                shutil.rmtree(sig_dir)

        # Ad-hoc sign all frameworks and the main app bundle on macOS runners
        if shutil.which("ldid"):
            for fw in sorted(frameworks_dir.glob("*.framework")):
                fw_exec = fw / fw.stem
                if fw_exec.is_file():
                    run_if_exists(["ldid", "-S", str(fw_exec)])
            run_if_exists(["ldid", "-S", str(main_binary)])
        elif shutil.which("codesign"):
            for fw in sorted(frameworks_dir.iterdir()):
                if fw.suffix in (".dylib", ".framework"):
                    run_if_exists(["codesign", "-f", "-s", "-", str(fw)])
            run_if_exists(["codesign", "-f", "-s", "-", str(app_dir)])

        output_ipa.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(output_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out_zf:
            itunes_artwork = extract_root / "iTunesArtwork"
            if itunes_artwork.is_file():
                out_zf.write(itunes_artwork, Path("iTunesArtwork"))
            for file_path in sorted(payload_dir.rglob("*")):
                rel_path = file_path.relative_to(extract_root)
                out_zf.write(file_path, rel_path)

    print(f"[patch_ipa] Successfully created patched IPA -> {output_ipa}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Patch an iOS IPA with LiquidGramFramework and custom AppIcon")
    parser.add_argument("--ipa", required=True, type=Path, help="Input decrypted .ipa path")
    parser.add_argument("--dylib", required=True, type=Path, help="Compiled LiquidGram.dylib path")
    parser.add_argument("--out", required=True, type=Path, help="Output patched .ipa path")
    parser.add_argument("--name", default="LiquidGram", help="Custom CFBundleDisplayName (pass '' to keep original)")
    parser.add_argument("--bundle-id", default=None, help="Optional custom CFBundleIdentifier")
    parser.add_argument(
        "--icon",
        type=Path,
        default=DEFAULT_ICON_PATH,
        help="Path to 1024x1024 PNG icon (defaults to Resources/AppIcon.png)",
    )
    parser.add_argument("--no-icon", action="store_true", help="Keep original IPA app icon")
    parser.add_argument("--keep-extensions", action="store_true", help="Keep PlugIns/*.appex (for TrollStore/DevCert)")
    args = parser.parse_args()

    patch_ipa(
        input_ipa=args.ipa,
        dylib_file=args.dylib,
        output_ipa=args.out,
        custom_name=args.name if args.name else None,
        custom_bundle_id=args.bundle_id,
        keep_extensions=args.keep_extensions,
        icon_file=None if args.no_icon else args.icon,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
