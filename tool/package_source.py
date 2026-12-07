"""Review or export the RC's PUBLIC sources only; no Git, network, keys or SDK needed.

  python tool/package_source.py                      # check; write nothing
  python tool/package_source.py --list               # review exact paths
  python tool/package_source.py --output ../RC.zip   # new file outside source

When adding an intentional source file, review it first, then add its relative
path to package_source.fork.txt. Do not replace this with a recursive zip.
"""

import argparse
import hashlib
from pathlib import Path, PurePosixPath
import re
import stat
import sys
import zipfile


ROOT = Path(__file__).resolve().parent.parent
MANIFESTS = ('tool/package_source.upstream.txt', 'tool/package_source.fork.txt')
WRAPPER = 'android/gradle/wrapper/gradle-wrapper.jar'
WRAPPER_SHA256 = '497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7'
BLOCK_DIR = {'.git', '.github', '.gradle', '.kotlin', '.dart_tool', '.pub-cache',
             '.codex', '.codex-attachments', '.agents', '.vscode', '.idea',
             'build', 'dist', 'ephemeral', '.symlinks', '.plugin_symlinks',
             'xcuserdata', 'pods', 'screenshots', 'captures', '__pycache__'}
BLOCK_FILE = {'local.properties', 'key.properties', 'generated.xcconfig',
              'generatedpluginregistrant.java', 'generatedpluginregistrant.h',
              'generatedpluginregistrant.m', 'generatedpluginregistrant.swift',
              'flutter_export_environment.sh', '.flutter-plugins-dependencies'}
BLOCK_SUFFIX = {'.keystore', '.jks', '.p12', '.pfx', '.key', '.pem', '.apk',
                '.aab', '.hive', '.sqlite', '.db', '.log', '.dmp', '.zip', '.har', '.pyc'}
IMAGES_AND_FONTS = {'.png', '.jpeg', '.jpg', '.webp', '.gif', '.ico', '.ttf'}
PRIVATE = re.compile(rb'-----BEGIN (?:RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----|'
                     rb'(?:gh[pousr]_|github_pat_)[a-zA-Z0-9_]{32,}|'
                     rb'(?i:SESSDATA|bili_jct)=[a-zA-Z0-9%._-]{25,}|'
                     rb'(?i:[A-Z]:[\\/]Users[\\/](?!Public[\\/])[^<>"\r\n/\\]{1,64}[\\/])')


def public_name(name):
    parts = name.split('/')
    lower = name.lower()
    leaf = parts[-1].lower()
    suffix = PurePosixPath(leaf).suffix
    if (not name.isascii() or '\\' in name or ':' in name or name != name.strip()
            or any(x in ('', '.', '..') for x in parts)
            or any(x.lower() in BLOCK_DIR for x in parts)
            or leaf in BLOCK_FILE or leaf == '.env' or leaf.startswith('.env.')
            or leaf.startswith('generated_plugin_registrant') or suffix in BLOCK_SUFFIX
            or (suffix == '.jar' and name != WRAPPER)
            or lower.startswith('android/.cxx/')):
        raise ValueError('not a public-source path: ' + name)


def read_regular(root, name):
    public_name(name)
    path = root
    for part in name.split('/'):
        path /= part
        info = path.lstat()
        if (stat.S_ISLNK(info.st_mode) or
                getattr(info, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT):
            raise ValueError('refusing linked source: ' + name)
    if not stat.S_ISREG(info.st_mode):
        raise ValueError('not a regular source file: ' + name)
    return path.read_bytes()


def sources(root):
    result = {}
    folded = set()
    total = 0
    approved_assets = {}
    for line in read_regular(root, 'tool/package_source.assets.txt').decode('ascii').splitlines():
        if line and not line.startswith('#'):
            digest, path = line.split('  ', 1)
            approved_assets[path] = digest
    for manifest in MANIFESTS:
        for name in read_regular(root, manifest).decode('utf-8').splitlines():
            if not name or name.startswith('#'):
                continue
            data = read_regular(root, name)
            if name.casefold() in folded:
                raise ValueError('duplicate or ambiguous path: ' + name)
            folded.add(name.casefold())
            suffix = PurePosixPath(name).suffix.lower()
            if suffix in IMAGES_AND_FONTS:
                if (manifest != MANIFESTS[0] or
                        hashlib.sha256(data).hexdigest() != approved_assets.pop(name, None)):
                    raise ValueError('image/font differs from approved upstream source: ' + name)
            elif name == WRAPPER:
                if hashlib.sha256(data).hexdigest() != WRAPPER_SHA256:
                    raise ValueError('wrapper JAR differs from the official Gradle 9.5.0 checksum')
            elif PRIVATE.search(data):
                raise ValueError('possible secret or machine-specific path (contents hidden): ' + name)
            elif b'\0' in data:
                raise ValueError('unexpected binary in source: ' + name)
            result[name] = data
            total += len(data)
    required = set(MANIFESTS) | {'LICENSE', 'README.md', 'pubspec.lock', WRAPPER,
        'android/gradlew', 'android/gradlew.bat', 'tool/package_source.py',
        'tool/prepare_android.ps1', 'lib/utils/local_like_marks.dart',
        'lib/utils/local_watch_marks.dart', 'test/utils/local_watch_marks_test.dart',
        'lib/pages/video/widgets/video_end_panel.dart',
        'lib/pages/video/widgets/video_end_viewport.dart',
        'lib/plugin/pl_player/utils/btr/NOTICE.md',
        'lib/plugin/pl_player/utils/btr/LICENSE-MIT.txt'}
    missing = sorted(required.difference(result))
    if approved_assets:
        raise ValueError('unused asset checksums; verify the manifests')
    if missing:
        raise ValueError('required paths missing from public source: ' + ', '.join(missing))
    return result, total


def write_new_zip(filename, files):
    if filename.suffix.lower() != '.zip':
        raise ValueError('specify an output filename ending in .zip')
    outdir = filename.parent.resolve(strict=True)
    if outdir == ROOT or ROOT in outdir.parents:
        raise ValueError('output must be outside the project directory')
    target = outdir / filename.name
    # Exclusive creation will also refuse an existing file, junction or symlink.
    with target.open('xb') as output:
        try:
            with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
                for name in sorted(files):
                    entry = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
                    entry.create_system = 3
                    entry.external_attr = ((0o100755 if name == 'android/gradlew' else 0o100644) << 16)
                    archive.writestr(entry, files[name], compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
            output.flush()
            with zipfile.ZipFile(target) as check:
                if check.namelist() != sorted(files) or check.testzip() is not None:
                    raise ValueError('archive verification failed')
            digest = hashlib.sha256(target.read_bytes()).hexdigest()
        except BaseException:
            output.close()
            target.unlink()
            raise
    return target, digest


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args = parser.add_mutually_exclusive_group()
    args.add_argument('--list', action='store_true', help='print the exact inclusion manifest')
    args.add_argument('--output', metavar='FILE.zip', type=Path, help='create a new zip outside this tree')
    options = parser.parse_args()
    try:
        files, size = sources(ROOT)
        if options.list:
            print('\n'.join(sorted(files)))
        else:
            print(f'Checked {len(files)} allowlisted public files, {size:,} uncompressed bytes.')
            if options.output:
                target, digest = write_new_zip(options.output, files)
                print(f'{target}\nSHA-256 {digest}')
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        print(f'Public source check failed: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
