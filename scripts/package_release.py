#!/usr/bin/env python3
"""Build a release and give the distribution artifact a Chinese filename."""

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

"""
Android  python3 scripts/package_release.py android
Windows  python3 scripts/package_release.py windows
Linux  python3 scripts/package_release.py linux
"""

PROJECT = Path(__file__).resolve().parents[1]
OUTPUT = PROJECT / "build" / "distribution"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("android", "windows", "linux"))
    parser.add_argument("--flutter", default="flutter", help="Path to the Flutter executable")
    parser.add_argument("--skip-build", action="store_true", help="Package an existing release build")
    args = parser.parse_args()

    try:
        if not args.skip_build:
            target = "apk" if args.platform == "android" else args.platform
            subprocess.run([args.flutter, "build", target, "--release"], cwd=PROJECT, check=True)

        OUTPUT.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=OUTPUT) as temp:
            staging = Path(temp)
            if args.platform == "android":
                apk = PROJECT / "build/app/outputs/flutter-apk/app-release.apk"
                artifact = staging / "轻取.apk"
                shutil.copyfile(apk, artifact)
            else:
                if args.platform == "windows":
                    candidates = sorted((PROJECT / "build/windows").glob("*/runner/Release"))
                    archive_format = "zip"
                else:
                    candidates = sorted((PROJECT / "build/linux").glob("*/release/bundle"))
                    archive_format = "gztar"

                if not candidates:
                    raise FileNotFoundError(f"No {args.platform} release bundle under {PROJECT / 'build'}")
                for bundle in candidates:
                    architecture = bundle.relative_to(PROJECT / "build" / args.platform).parts[0]
                    name = f"轻取-{args.platform}-{architecture}"
                    artifact = Path(
                        shutil.make_archive(str(staging / name), archive_format, root_dir=bundle.parent, base_dir=bundle.name)
                    )
                    artifact.replace(OUTPUT / artifact.name)
                    print(OUTPUT / artifact.name)
                return 0
            artifact.replace(OUTPUT / artifact.name)
            print(OUTPUT / artifact.name)
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"打包失败：{error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
