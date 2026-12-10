#!/usr/bin/env python3
"""Build Ikago's own CEF from the pinned release (CEF/cef-lock.json), unforked, with H.264, AAC and HEVC decoded by
macOS (VideoToolbox and AudioToolbox). Ikago ships no H.264 or AAC decoder of its own: FFmpeg keeps Chromium's branding
(no H.264/AAC decoders or parsers), OpenH264 and WebRTC's software H.264 stay off, and an audit below fails the build
if any of them got in.

  python3 scripts/build_cef.py              sync, patch, build and install the distribution (resumes where it stopped)
  python3 scripts/build_cef.py --sync-only  only bring the Chromium and CEF checkout to the pinned release
  python3 scripts/build_cef.py --fast       normal priority, every core (hot); --gentle few, at background priority
  python3 scripts/build_cef.py --jobs N     exactly N jobs (with --fast: N jobs at normal priority)
  python3 scripts/build_cef.py --clean      delete the checkout and build output (~70 GB) and stop

The checkout and build output stay in the main checkout's out/cef-build between builds, so a security update only
recompiles what changed. Spotlight and Time Machine skip that folder. The result goes to .cef/private/ with
cef-private.json; fetch_cef.py prefers it over the public download whenever both name the same Chromium. The app build
itself never compiles Chromium.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
PATCHES = ROOT/'CEF/patches'
# Codec marker inside the distribution: package_app.py turns on platform codecs only when it is there.
MARKER = 'ikago-codecs.json'
CONFIG = 'Release_GN_arm64'
GN_DEFINES = [
    # Official builds also turn on Chrome's own speed work: profile-guided optimization (with Google's published
    # profile for this Chromium) and ThinLTO, as in Chrome.
    'is_official_build=true', 'is_component_build=false',
    'symbol_level=0', 'blink_symbol_level=0', 'v8_symbol_level=0', 'enable_dsyms=false',
    # The codecs: demuxers and parsers in Chromium, decoders from macOS. HEVC follows proprietary_codecs on macOS.
    'proprietary_codecs=true', 'ffmpeg_branding="Chromium"', 'media_use_openh264=false', 'rtc_use_h264=false',
]


def common_root():
    """The main checkout, also from a worktree: the kept checkout and the private build are shared by all of them."""
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=ROOT,
                            capture_output=True, text=True, check=True).stdout.strip()
    return Path(common).parent


SHARED = common_root()
WORK = SHARED/'out/cef-build'
PRIVATE = SHARED/'.cef/private'
SRC = WORK/'chromium/src'
OUT = SRC/'out'/CONFIG


def run(command, cwd, env=None, check=True):
    print('→', ' '.join(str(part) for part in command), flush=True)
    result = subprocess.run([str(part) for part in command], cwd=cwd, env=env)
    if check and result.returncode:
        raise SystemExit(f'{Path(str(command[0])).name} failed ({result.returncode}). Rerun to resume.')
    return result.returncode


def pinned():
    lock = json.loads((ROOT/'CEF/cef-lock.json').read_text())
    match = re.fullmatch(r'[\d.]+\+g([0-9a-f]+)\+chromium-([\d.]+)', lock['cef_version'])
    if not match or match.group(2) != lock['chromium_version']:
        raise SystemExit(f'Unexpected CEF version in the lock: {lock["cef_version"]}')
    # CEF's release branch is named after Chromium's build number (158.0.8127.108 → 8127).
    return lock, lock['chromium_version'].split('.')[2], lock.get('cef_commit') or match.group(1)


def environment():
    env = dict(os.environ)
    env.update(GN_DEFINES=' '.join(GN_DEFINES), GN_OUT_CONFIGS=CONFIG, CEF_USE_GN='1',
               DEPOT_TOOLS_UPDATE='0', DEPOT_TOOLS_METRICS='0')
    env['PATH'] = f'{WORK/"depot_tools"}:{env["PATH"]}'
    return env


def prepare_folder():
    WORK.mkdir(parents=True, exist_ok=True)
    (WORK/'.metadata_never_index').touch()
    try:
        excluded = subprocess.run(['tmutil', 'isexcluded', str(WORK)], capture_output=True, text=True, timeout=20)
        if '[Excluded]' not in excluded.stdout:
            subprocess.run(['tmutil', 'addexclusion', str(WORK)], capture_output=True, timeout=60)
    except subprocess.TimeoutExpired:
        print('Time Machine did not answer; the build folder may be backed up.', flush=True)


def sync(branch, commit, env):
    """CEF's own checkout tool: Chromium without its history (the biggest saving), CEF at the pinned commit. It resets
    Chromium to the pristine tree with CEF's patches, so ours is applied again afterwards."""
    automate = WORK/'automate-git.py'
    url = f'https://raw.githubusercontent.com/chromiumembedded/cef/{branch}/tools/automate/automate-git.py'
    with urllib.request.urlopen(url, timeout=60) as response:
        automate.write_bytes(response.read())
    # The sync also generates build files, before our patch lifts media/'s branding assert: generate them with FFmpeg's
    # default branding here; build() generates them again with ours.
    env = env | {'GN_DEFINES': ' '.join(d for d in GN_DEFINES if not d.startswith('ffmpeg_branding'))}
    run([sys.executable, automate, f'--download-dir={WORK}', f'--branch={branch}', f'--checkout={commit}',
         '--arm64-build', '--no-chromium-history', '--with-pgo-profiles', '--no-build', '--no-distrib',
         '--no-debug-build'], WORK, env)


def fetch_pgo_profile(env):
    """The profiles PGO needs, which syncs made before PGO was on lack: Chrome's (named in
    chrome/build/mac-arm.pgo.txt) and V8's builtins'."""
    gclient = WORK/'chromium/.gclient'
    gclient.write_text(gclient.read_text().replace("'checkout_pgo_profiles': False", "'checkout_pgo_profiles': True"))
    name = (SRC/'chrome/build/mac-arm.pgo.txt').read_text().strip()
    if not (SRC/'chrome/build/pgo_profiles'/name).exists():
        run([sys.executable, 'tools/update_pgo_profiles.py', '--target=mac-arm', 'update',
             '--gs-url-base=chromium-optimization-profiles/pgo_profiles'], SRC, env)
    if not (SRC/'v8/tools/builtins-pgo/profiles/x64.profile').exists():
        run([sys.executable, 'v8/tools/builtins-pgo/download_profiles.py', 'download', '--depot-tools',
             WORK/'depot_tools', '--check-v8-revision', '--quiet'], SRC, env)


def apply_patches():
    for patch in sorted(PATCHES.glob('*.patch')):
        quiet = dict(cwd=SRC, capture_output=True)
        if subprocess.run(['git', 'apply', '--reverse', '--check', patch], **quiet).returncode == 0:
            print(f'{patch.name}: already applied')
            continue
        if subprocess.run(['git', 'apply', '--check', patch], **quiet).returncode:
            raise SystemExit(f'{patch.name} no longer applies to this Chromium; update it (git apply -3 shows where).')
        run(['git', 'apply', patch], SRC)


def jobs(args):
    cores = os.cpu_count() or 8
    # Five jobs by default: a third of the cores, about 7 GB for the compilers, so the Mac stays cool and usable.
    # --fast is normal priority (the fastest cores first), with every core unless --jobs says how many.
    if args.fast:
        return args.jobs or cores, []
    if args.jobs:
        return args.jobs, ['taskpolicy', '-c', 'utility']
    if args.gentle:
        return max(2, cores // 5), ['taskpolicy', '-b']
    return min(5, cores), ['taskpolicy', '-c', 'utility']


def build(args, env):
    # With its own updates off, depot_tools also skips setting up its Python; do that once.
    if not (WORK/'depot_tools/python3_bin_reldir.txt').exists():
        run([WORK/'depot_tools/ensure_bootstrap'], WORK/'depot_tools', env)
    run([sys.executable, 'tools/gclient_hook.py'], SRC/'cef', env)
    count, policy = jobs(args)
    # caffeinate keeps an idle Mac awake until the build ends; Ctrl-C stops it, and the next run resumes.
    run(['caffeinate', '-i', *policy, WORK/'depot_tools/autoninja', '-j', count, '-C', OUT, 'cefclient'], SRC, env)


def audit():
    """Fails unless the build has no H.264 or AAC decoder of its own."""
    args = (OUT/'args.gn').read_text()
    for expected in ('proprietary_codecs=true', 'ffmpeg_branding="Chromium"', 'media_use_openh264=false',
                     'rtc_use_h264=false'):
        if expected not in args.replace(' ', ''):
            raise SystemExit(f'Audit: args.gn is missing {expected}.')
    config = SRC/'third_party/ffmpeg/chromium/config/Chromium/mac/arm64/config_components.h'
    text = config.read_text()
    for flag in ('CONFIG_H264_DECODER', 'CONFIG_AAC_DECODER', 'CONFIG_H264_PARSER', 'CONFIG_AAC_PARSER'):
        if not re.search(rf'#define {flag} 0\b', text):
            raise SystemExit(f'Audit: FFmpeg has {flag} on.')
    # Chromium's own H.264/HEVC parsers and its hardware decoder drivers (media/gpu: they sort frames and hand every
    # slice to VideoToolbox) stay: they decode nothing themselves. What must be missing is any software decoder:
    # FFmpeg's, OpenH264, and WebRTC's (compiled empty without rtc_use_h264).
    # (FFmpeg's h2645_parse only splits NAL units for its demuxers; stock Chromium has it too.)
    software = re.compile(r'(h264|hevc|aac|sbr|ps_)', re.I)
    found = [path.name for path in (OUT/'obj/third_party/ffmpeg').rglob('*.o')
             if software.match(path.name) and path.name != 'h2645_parse.o']
    found += [path.name for path in (OUT/'obj').rglob('*.o') if 'openh264' in str(path)]
    for path in (OUT/'obj/third_party/webrtc').rglob('h264_*_impl.o'):
        symbols = subprocess.run(['nm', path], capture_output=True, text=True).stdout
        if any(line.split()[-2:-1] == ['T'] for line in symbols.splitlines()):
            found.append(path.name)
    if found:
        raise SystemExit(f'Audit: software decoders were compiled in: {", ".join(sorted(found)[:8])}')
    print('Audit passed: H.264 and AAC decode only through macOS.')


def package(lock):
    stage = WORK/'distrib'
    shutil.rmtree(stage, ignore_errors=True)
    run([sys.executable, 'tools/make_distrib.py', f'--output-dir={stage}', '--ninja-build', '--arm64-build',
         '--minimal', '--allow-partial', '--no-docs', '--no-symbols', '--no-archive'], SRC/'cef', environment())
    built = next(stage.glob('cef_binary_*'))
    header = (built/'include/cef_version.h').read_text()
    if f'#define CHROME_VERSION_BUILD {lock["chromium_version"].split(".")[2]}' not in header:
        raise SystemExit('The built CEF is not the pinned Chromium.')
    (built/MARKER).write_text(json.dumps({'decoders': 'macOS', 'codecs': ['h264', 'hevc', 'aac']}, indent=2) + '\n')
    PRIVATE.mkdir(parents=True, exist_ok=True)
    target = PRIVATE/'distribution'
    shutil.rmtree(target, ignore_errors=True)
    shutil.move(str(built), target)
    shutil.rmtree(stage, ignore_errors=True)
    record = {key: lock[key] for key in ('cef_version', 'chromium_version')}
    (PRIVATE/'cef-private.json').write_text(json.dumps(record, indent=2) + '\n')
    print(f'Installed the system-decoder CEF for Chromium {lock["chromium_version"]}: run fetch_cef.py, then build.')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    speed = parser.add_mutually_exclusive_group()
    speed.add_argument('--fast', action='store_true', help='Use every core')
    speed.add_argument('--gentle', action='store_true', help='Few jobs at background priority')
    parser.add_argument('--jobs', type=int, choices=range(1, 65), metavar='N', help='Exactly N compile jobs')
    parser.add_argument('--sync-only', action='store_true', help='Only sync the checkout')
    parser.add_argument('--clean', action='store_true', help='Delete the checkout and build output, then stop')
    args = parser.parse_args()
    if args.clean:
        shutil.rmtree(WORK, ignore_errors=True)
        print(f'Removed {WORK}.')
        return
    lock, branch, commit = pinned()
    env = environment()
    prepare_folder()
    current = SRC/'cef'
    synced = current.exists() and subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=current, capture_output=True,
                                                 text=True).stdout.startswith(commit)
    if not synced:
        sync(branch, commit, env)
    if args.sync_only:
        return
    fetch_pgo_profile(env)
    apply_patches()
    build(args, env)
    audit()
    package(lock)


if __name__ == '__main__':
    main()
