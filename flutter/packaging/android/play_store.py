"""Google Play bundle: prepares the generated Android project, then checks what was built.

python3 packaging/android/play_store.py prepare         (after the GitHub APK, before flutter build appbundle)
python3 packaging/android/play_store.py check FILE.aab  (after the build)
"""
import os
import re
import struct
import sys
import zipfile

GRADLE = 'android/app/build.gradle.kts'
MANIFEST = 'android/app/src/main/AndroidManifest.xml'
PICTURES = '    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />\n'
DEBUG = 'signingConfig = signingConfigs.getByName("debug")'
MIN_TARGET = 36  # required by Google Play since August 31, 2026
PAGE = 16384  # 16 KB memory pages, required by Google Play


def replace(path, old, new):
    text = open(path, encoding='utf-8').read()
    if text.count(old) != 1:
        sys.exit(f'{path}: expected exactly one {old.strip()!r}, found {text.count(old)}')
    open(path, 'w', encoding='utf-8').write(text.replace(old, new))


def prepare():
    # Google Play reserves this permission for photo apps (see lib/play_store.dart).
    replace(MANIFEST, PICTURES, '')
    # Signed with the upload key when its secrets exist, never with the debug key (Google Play refuses it).
    if os.environ.get('PLAY_KEYSTORE'):
        replace(GRADLE, '    buildTypes {', '''    signingConfigs {
        create("upload") {
            storeFile = file(System.getenv("PLAY_KEYSTORE"))
            storePassword = System.getenv("PLAY_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("PLAY_KEY_ALIAS")
            keyPassword = System.getenv("PLAY_KEYSTORE_PASSWORD")
        }
    }

    buildTypes {''')
        replace(GRADLE, DEBUG, 'signingConfig = signingConfigs.getByName("upload")')
    else:
        replace(GRADLE, DEBUG, 'signingConfig = null')


def merged_manifest():
    for folder, _, files in os.walk('build/app/intermediates/merged_manifests/release'):
        if 'AndroidManifest.xml' in files:
            return open(os.path.join(folder, 'AndroidManifest.xml'), encoding='utf-8').read()
    sys.exit('Merged manifest not found')


def alignment(elf):
    """Smallest alignment of the loaded segments of a 64-bit library."""
    start, size, count = struct.unpack_from('<Q', elf, 32)[0], *struct.unpack_from('<HH', elf, 54)
    headers = [start + i * size for i in range(count)]
    return min(struct.unpack_from('<Q', elf, h + 48)[0] for h in headers if struct.unpack_from('<I', elf, h)[0] == 1)


def check(path):
    manifest = merged_manifest()
    permissions = sorted(set(re.findall(r'<uses-permission[^>]*android:name="([^"]+)"', manifest)))
    print('Permissions:', *permissions, sep='\n  ')
    problems = [p for p in permissions if p.endswith(('READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'MANAGE_EXTERNAL_STORAGE'))]
    target = int(re.search(r'android:targetSdkVersion="(\d+)"', manifest).group(1))
    print('Target API level:', target)
    if target < MIN_TARGET:
        problems.append(f'target API level {target}, Google Play requires {MIN_TARGET}')
    with zipfile.ZipFile(path) as bundle:
        names = bundle.namelist()
        for name in names:
            if re.search(r'lib/(arm64-v8a|x86_64)/.*\.so$', name):
                page = alignment(bundle.read(name))
                print(f'{name}: {page}')
                if page < PAGE:
                    problems.append(f'{name} is not aligned for 16 KB pages')
    signed = any(re.match(r'META-INF/.*\.(RSA|EC|DSA)$', n) for n in names)
    print('Signed:', signed)
    if bool(os.environ.get('PLAY_KEYSTORE')) != signed:
        problems.append('unexpected signature state')
    if problems:
        sys.exit('Not ready for Google Play: ' + '; '.join(problems))


if __name__ == '__main__':
    if sys.argv[1] == 'prepare':
        prepare()
    else:
        check(sys.argv[2])
