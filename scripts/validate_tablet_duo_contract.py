#!/usr/bin/env python3
"""Static contract checks for tablet (Android sw/w + iPad) and iPhone Duo adaptation."""

from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ANDROID_APP = ROOT / "app" / "src" / "main"
ANDROID_LIB = ROOT / "zxing-lite" / "src" / "main"
IOS = ROOT / "swiftui" / "ZXingX"


def ids_of(path: Path) -> set[str]:
    return set(re.findall(r"@\+id/([A-Za-z0-9_]+)", path.read_text(encoding="utf-8")))


def main() -> int:
    checks: dict[str, bool] = {}

    # 1. Android resource-qualified layouts exist and preserve every phone View ID.
    phone_home = ANDROID_APP / "res/layout/activity_main.xml"
    phone_result = ANDROID_APP / "res/layout/activity_scan_result.xml"
    phone_code = ANDROID_APP / "res/layout/code_activity.xml"

    wide_home = ANDROID_APP / "res/layout-w840dp/activity_main.xml"
    name_attr = "{http://schemas.android.com/apk/res/android}id"
    phone_root, wide_root = (ET.parse(path).getroot() for path in (phone_home, wide_home))
    phone_root_id = phone_root.attrib[name_attr].split("/")[-1]
    wide_root_id = wide_root.attrib[name_attr].split("/")[-1]
    checks["w840dp home keeps all phone child IDs"] = (
        ids_of(wide_home) - {wide_root_id} == ids_of(phone_home) - {phone_root_id}
    )
    checks["home variants with different root classes use distinct state IDs"] = (
        phone_root.tag == wide_root.tag or
        (phone_root_id not in ids_of(wide_home) and wide_root_id not in ids_of(phone_home))
    )
    checks["w600dp result keeps all phone IDs"] = (
        ids_of(ANDROID_APP / "res/layout-w600dp/activity_scan_result.xml") == ids_of(phone_result)
    )
    checks["w600dp generator keeps all phone IDs"] = (
        ids_of(ANDROID_APP / "res/layout-w600dp/code_activity.xml") == ids_of(phone_code)
    )
    checks["w840dp generator two-pane keeps all phone IDs"] = (
        ids_of(ANDROID_APP / "res/layout-w840dp/code_activity.xml") == ids_of(phone_code)
    )

    # 2. Library scanner layout in layout-w600dp preserves preview/viewfinder/torch/switch IDs.
    lib_phone_scan = ANDROID_LIB / "res/layout/zxl_camera_scan.xml"
    lib_tablet_scan = ANDROID_LIB / "res/layout-w600dp/zxl_camera_scan.xml"
    checks["library w600dp scanner layout exists"] = lib_tablet_scan.exists()
    if lib_tablet_scan.exists():
        core = {"previewView", "viewfinderView", "ivFlashlight", "ivSwitchCamera"}
        checks["library w600dp scanner keeps core IDs"] = core.issubset(ids_of(lib_tablet_scan))
        root = ET.parse(lib_tablet_scan).getroot()
        tip_texts = [
            el.attrib.get("{http://schemas.android.com/apk/res/android}id", "")
            for el in root.iter()
            if el.tag == "TextView"
        ]
        checks["tablet scanner has dedicated centered tip TextView"] = any("tvScanTip" in t for t in tip_texts)
    else:
        checks["library w600dp scanner keeps core IDs"] = False
        checks["tablet scanner has dedicated centered tip TextView"] = False

    # 3. Android manifest opts out of OEM orientation and camera-compat force rotation overrides.
    manifest = (ANDROID_APP / "AndroidManifest.xml").read_text(encoding="utf-8")
    checks["manifest opts out of orientation override"] = (
        "android.window.PROPERTY_COMPAT_ALLOW_ORIENTATION_OVERRIDE" in manifest
    )
    checks["manifest opts out of camera force rotation"] = (
        "android.window.PROPERTY_CAMERA_COMPAT_ALLOW_FORCE_ROTATION" in manifest
    )

    # 4. Let the system rotate tablet windows, including translucent child activities.
    activity_nodes = ET.fromstring(manifest).findall("./application/activity")
    orientation_attr = "{http://schemas.android.com/apk/res/android}screenOrientation"
    checks["no fixed manifest orientation blocks tablet rotation"] = bool(activity_nodes) and all(
        orientation_attr not in activity.attrib for activity in activity_nodes
    )

    # 5. iPhone Duo: built with Xcode 27.1 runner, uses size classes, ArrangementView & ReservedRegion.
    ci = (ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")
    checks["CI iOS jobs run on macos-latest or xcode-27"] = (
        ci.count("runs-on: macos-latest") == 2 or ci.count("runs-on: xcode-27") == 2
    )

    swift_sources = "\n".join(p.read_text(encoding="utf-8") for p in IOS.rglob("*.swift"))
    # Strip comment lines before checking for anti-pattern tokens.
    non_comment_lines = [
        line for line in swift_sources.splitlines()
        if not line.strip().startswith("//") and not line.strip().startswith("*")
    ]
    non_comment_code = "\n".join(non_comment_lines)

    checks["Duo: no UIScreen.main in Swift source"] = "UIScreen.main" not in non_comment_code

    layout_clean = True
    for name in ["HomeView.swift", "CodeGeneratorView.swift", "ScanResultView.swift"]:
        for line in (IOS / "Views" / name).read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if s.startswith("//"):
                continue
            if "userInterfaceIdiom" in s or "interfaceOrientation" in s or "UIDevice.current" in s:
                layout_clean = False
    checks["Duo: Home/Generator/Result layouts free of idiom/orientation branching"] = layout_clean

    checks["Duo: uses ArrangementView on iOS 27.1"] = "ArrangementView {" in swift_sources and "arrangementViewStyle" in swift_sources
    checks["Duo: uses reservedRegions API"] = "reservedRegions(kind:" in swift_sources
    checks["Duo: uses RotationCoordinator (not interfaceOrientation angle table)"] = (
        "AVCaptureDevice.RotationCoordinator" in swift_sources
        and "windowScene?.interfaceOrientation" not in non_comment_code
    )
    checks["Duo: AppDelegate dynamic orientation mask"] = (
        "supportedInterfaceOrientationsFor" in (IOS / "AppDelegate.swift").read_text(encoding="utf-8")
    )

    failed = 0
    for name, ok in checks.items():
        print(("PASS" if ok else "FAIL"), name)
        if not ok:
            failed += 1
    print(f"\n{len(checks) - failed}/{len(checks)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
