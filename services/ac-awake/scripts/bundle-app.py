import argparse
import plistlib
from pathlib import Path


BUNDLE_ID = "org.nixos.ac-awake.app"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    parser.add_argument("version")
    args = parser.parse_args()
    common = {
        "CFBundleDevelopmentRegion": "en",
        "CFBundleDisplayName": "AC Awake",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleShortVersionString": args.version,
        "CFBundleSupportedPlatforms": ["MacOSX"],
        "CFBundleVersion": "1",
        "DTPlatformName": "macosx",
        "DTPlatformVersion": "26.5",
        "DTSDKName": "macosx26.5",
        "LSMinimumSystemVersion": "26.0",
    }
    app = args.app / "Contents"
    extension = app / "PlugIns/ACAwakeControl.appex/Contents"
    for path, info in (
        (app, {
            "CFBundleExecutable": "ACAwakeAgent",
            "CFBundleIdentifier": BUNDLE_ID,
            "CFBundleName": "AC Awake",
            "CFBundlePackageType": "APPL",
            "LSUIElement": True,
        }),
        (extension, {
            "CFBundleExecutable": "ACAwakeControl",
            "CFBundleIdentifier": f"{BUNDLE_ID}.control",
            "CFBundleName": "ACAwakeControl",
            "CFBundlePackageType": "XPC!",
            "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
        }),
    ):
        (path / "MacOS").mkdir(parents=True, exist_ok=True)
        with (path / "Info.plist").open("wb") as file:
            plistlib.dump(common | info, file)


if __name__ == "__main__":
    main()
