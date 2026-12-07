"""Offline checks for this fork's Android release. Does not connect to a device.

python -B tool/check_android_release_privacy.py
python -B tool/check_android_release_privacy.py --apk APP.apk --build-tools PATH

The compiled checks inspect the *merged* manifest and APK contents. They do not
establish provenance of the signing key or absence of third-party vulnerabilities.
"""

import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile


PACKAGE = 'io.github.pilipluscommunity.likemarks'
ROOT = Path(__file__).resolve().parent.parent
ANDROID = '{http://schemas.android.com/apk/res/android}'
PRIVATE_PROVIDER = ('BiliDocumentsProvider', 'MTDataFilesProvider',
                    'android.content.action.DOCUMENTS_PROVIDER')
PRIVATE_TOGGLE = ('enableDocProvider', 'updateDocProvider')


def source_checks():
    src = ROOT / 'android/app/src/main'
    manifest = (src / 'AndroidManifest.xml').read_text(encoding='utf-8')
    app = ET.fromstring(manifest).find('application')
    gradle = (ROOT / 'android/app/build.gradle.kts').read_text(encoding='utf-8')
    toggle_files = (src / 'java/com/example/piliplus/AndroidHelper.java',
                    ROOT / 'lib/pages/setting/models/extra_settings.dart',
                    ROOT / 'lib/utils/android/bindings.g.dart')
    toggle = '\n'.join(p.read_text(encoding='utf-8') for p in toggle_files)
    return {
        'release app ID is separate from upstream and debug':
            f'applicationId = "{PACKAGE}"' in gradle,
        'release build requires an explicit release key':
            'preReleaseBuild' in gradle and 'Android release signing missing' in gradle
            and 'signingConfig = config' in gradle
            and 'androiddebugkey' in gradle,
        'OS backup disabled': app is not None
            and app.get(ANDROID + 'allowBackup') == 'false'
            and app.get(ANDROID + 'fullBackupContent') == 'false',
        'no private documents provider or enable switch':
            not any(t in manifest for t in PRIVATE_PROVIDER)
            and not (src / 'kotlin/com/example/piliplus/BiliDocumentsProvider.kt').exists()
            and not any(t in toggle for t in PRIVATE_TOGGLE),
    }


def apk_checks(apk, build_tools):
    aapt = build_tools / ('aapt.exe' if os.name == 'nt' else 'aapt')

    def dump(*args):
        return subprocess.check_output([str(aapt), 'dump', *args], timeout=60,
                                       encoding='utf-8', errors='replace')

    badging = dump('badging', str(apk))
    manifest = dump('xmltree', str(apk), 'AndroidManifest.xml')
    with zipfile.ZipFile(apk) as archive:
        files = archive.namelist()
    # A debug banner is only emitted inside Flutter assertions; insist on an
    # AOT build without a JIT kernel as well as Android's non-debuggable flag.
    return {
        'APK has the release ID': f"package: name='{PACKAGE}' " in badging,
        'APK not Android-debuggable': 'application-debuggable' not in badging,
        'APK contains AOT app/engine, no Flutter debug kernel':
            any(re.fullmatch(r'lib/[^/]+/libapp\.so', p) for p in files)
            and any(re.fullmatch(r'lib/[^/]+/libflutter\.so', p) for p in files)
            and not any(p.endswith('/kernel_blob.bin') for p in files),
        'merged manifest forbids OS backup':
            bool(re.search(r'android:allowBackup\([^)]*\)=\(type 0x12\)0x0\b', manifest)),
        'merged manifest has no private documents provider':
            not any(t in manifest for t in PRIVATE_PROVIDER),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk', type=Path)
    parser.add_argument('--build-tools', type=Path)
    args = parser.parse_args()
    if bool(args.apk) != bool(args.build_tools):
        parser.error('--apk and --build-tools must be supplied together')
    checks = source_checks()
    if args.apk:
        checks.update(apk_checks(args.apk, args.build_tools))
    for name, passed in checks.items():
        print(f'{"PASS" if passed else "FAIL"}: {name}')
    return int(not all(checks.values()))


if __name__ == '__main__':
    sys.exit(main())
