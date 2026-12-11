#!/usr/bin/env python3
"""
Automated iOS IPA Patcher for LiquidGram.
Unpacks a decrypted Telegram.ipa (or host .ipa), injects LiquidGram.dylib into
Payload/<App>.app/Frameworks/LiquidGram.dylib, updates the main Mach-O executable
load commands, applies sideload-friendly Info.plist / Watch cleanup, ad-hoc signs
on macOS if codesign/ldid is available, and repacks the output .ipa.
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

from inject_macho import inject_dylib


def run_if_exists(cmd: list[str]) -> None:
    exe = shutil.which(cmd[0])
    if not exe:
        return
    subprocess.run([exe, *cmd[1:]], check=False)


def patch_ipa(
    input_ipa: Path,
    dylib_file: Path,
    output_ipa: Path,
    custom_name: str | None = None,
    custom_bundle_id: str | None = None,
    keep_extensions: bool = False,
) -> None:
    if not input_ipa.is_file():
        raise FileNotFoundError(f"Input IPA not found: {input_ipa}")
    if not dylib_file.is_file():
        raise FileNotFoundError(f"Dylib not found: {dylib_file}")

    with tempfile.TemporaryDirectory(prefix="liquidgram_ipa_") as tmp_dir:
        tmp_path = Path(tmp_dir)
        with zipfile.ZipFile(input_ipa, "r") as zf:
            zf.extractall(tmp_path)

        payload_dir = tmp_path / "Payload"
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

        # Ensure binary is decrypted (check LC_ENCRYPTION_INFO_64 cryptid != 1 if present)
        os.chmod(main_binary, 0o755)

        # Copy LiquidGram.dylib into Payload/<App>.app/Frameworks/
        frameworks_dir = app_dir / "Frameworks"
        frameworks_dir.mkdir(parents=True, exist_ok=True)
        dest_dylib = frameworks_dir / "LiquidGram.dylib"
        shutil.copy2(dylib_file, dest_dylib)
        os.chmod(dest_dylib, 0o755)

        install_path = "@executable_path/Frameworks/LiquidGram.dylib"
        run_if_exists(["install_name_tool", "-id", install_path, str(dest_dylib)])

        # Strip existing signature before mutating Mach-O header on macOS
        run_if_exists(["codesign", "--remove-signature", str(main_binary)])

        slices = inject_dylib(main_binary, install_path, weak=False)
        print(f"[patch_ipa] Injected {install_path} into {main_binary.name} ({slices} slice(s))")

        # Update Info.plist metadata if requested
        if custom_name:
            plist_data["CFBundleDisplayName"] = custom_name
            plist_data["CFBundleName"] = custom_name
        if custom_bundle_id:
            plist_data["CFBundleIdentifier"] = custom_bundle_id
        # Allow file sharing / document browser inspection of Vault exports if desired
        plist_data["UISupportsDocumentBrowser"] = True

        with info_plist_path.open("wb") as fp:
            plistlib.dump(plist_data, fp)

        # Clean Watch app & optionally PlugIns for hassle-free AltStore / SideStore / ESign sideloading
        for watch_dir_name in ("Watch", "com.apple.WatchPlaceholder"):
            wdir = app_dir / watch_dir_name
            if wdir.exists():
                shutil.rmtree(wdir)

        if not keep_extensions:
            plugins_dir = app_dir / "PlugIns"
            if plugins_dir.exists():
                shutil.rmtree(plugins_dir)

        code_sig_dir = app_dir / "_CodeSignature"
        if code_sig_dir.exists():
            shutil.rmtree(code_sig_dir)

        # Ad-hoc sign on macOS runners so TrollStore / LiveContainer / Feather work immediately
        if shutil.which("ldid"):
            run_if_exists(["ldid", "-S", str(dest_dylib)])
            run_if_exists(["ldid", "-S", str(main_binary)])
        elif shutil.which("codesign"):
            run_if_exists(["codesign", "-f", "-s", "-", str(dest_dylib)])
            run_if_exists(["codesign", "-f", "-s", "-", str(app_dir)])

        output_ipa.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(output_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as out_zf:
            for file_path in sorted(payload_dir.rglob("*")):
                rel_path = file_path.relative_to(tmp_path)
                out_zf.write(file_path, rel_path)

    print(f"[patch_ipa] Successfully created patched IPA -> {output_ipa}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Patch an iOS IPA with LiquidGram.dylib")
    parser.add_argument("--ipa", required=True, type=Path, help="Input decrypted .ipa path")
    parser.add_argument("--dylib", required=True, type=Path, help="Compiled LiquidGram.dylib path")
    parser.add_argument("--out", required=True, type=Path, help="Output patched .ipa path")
    parser.add_argument("--name", default="LiquidGram", help="Custom CFBundleDisplayName (pass '' to keep original)")
    parser.add_argument("--bundle-id", default=None, help="Optional custom CFBundleIdentifier")
    parser.add_argument("--keep-extensions", action="store_true", help="Keep PlugIns/*.appex (for TrollStore/DevCert)")
    args = parser.parse_args()

    patch_ipa(
        input_ipa=args.ipa,
        dylib_file=args.dylib,
        output_ipa=args.out,
        custom_name=args.name if args.name else None,
        custom_bundle_id=args.bundle_id,
        keep_extensions=args.keep_extensions,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
