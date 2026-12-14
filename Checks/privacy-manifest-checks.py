"""Verify the macOS privacy manifest in the source tree or a built app."""
import argparse
from pathlib import Path
import plistlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", nargs="?", type=Path, help="Path to Fonado.app")
app = parser.parse_args().app
resources = app / "Contents" / "Resources" if app else Path(__file__).resolve().parents[1] / "Shared"
manifest = plistlib.loads((resources / "PrivacyInfo.xcprivacy").read_bytes())
categories = manifest["NSPrivacyAccessedAPITypes"]
for category, reason in [
    ("NSPrivacyAccessedAPICategoryUserDefaults", "CA92.1"),
    ("NSPrivacyAccessedAPICategorySystemBootTime", "35F9.1"),
]:
    entries = [item for item in categories if item["NSPrivacyAccessedAPIType"] == category]
    if len(entries) != 1 or reason not in entries[0]["NSPrivacyAccessedAPITypeReasons"]:
        raise SystemExit(f"Missing or ambiguous app privacy declaration for {category} ({reason})")
print("PASS: macOS privacy manifest covers local user defaults and elapsed-time measurements")
