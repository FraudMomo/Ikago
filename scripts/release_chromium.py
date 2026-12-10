#!/usr/bin/env python3
"""A Chromium security release, made on the maintainer's own Mac without anyone's help.

  python3 scripts/release_chromium.py --check             whether the last release's Chromium is behind
  python3 scripts/release_chromium.py --trial             build, test, notarize and sign, publish nothing
  python3 scripts/release_chromium.py                     the release itself, without asking
  python3 scripts/release_chromium.py --scheduled         the same, after a dialog asks (what the schedule runs)
  python3 scripts/release_chromium.py --install-schedule  run it daily with a LaunchAgent (launchctl bootstrap)
  python3 scripts/release_chromium.py --remove-schedule   stop and delete that LaunchAgent

It runs here, not on a CI runner, because releases need Ikago's own CEF (scripts/build_cef.py: H.264, HEVC and AAC
decoded by macOS), which only a local build has. Signing, notarization and the update key are the Mac's own: the
Developer ID certificate, the `ikago-notary` profile and the update key in the login keychain.

It starts from the last published release's tag, never from main, so unfinished work on main can't ship (only the
release tooling and the Chromium checks come from main). There it pins the latest stable CEF (verified against the CEF
index), builds Ikago's own CEF for it, refuses to go on without the platform-codec marker, builds and runs the Chromium
checks, and hands over to release.py with the next patch version, marked as a security update. Then main gets the same
Chromium, version and BUILDS.md entry, so the next feature release builds on it; pull before new work. Any failure
stops before anything is published.

Each run writes out/chromium-release-logs/<time>.log, and a lock file keeps two runs from overlapping. A failed run
(not a trial) posts a macOS notification and opens one GitHub issue, once, until it is closed. Not being able to reach
the network is not a failure: the next run looks again.

The schedule is a LaunchAgent (daily, 21:00, in the logged-in user's session, so the login keychain is available). A
run missed while the Mac sleeps starts when it wakes (launchd's behavior for StartCalendarInterval); one missed while
it is off or logged out is simply the next day's. A scheduled run asks first: when a new Chromium is out it shows a
dialog (Release, In 1 hour, Skip today), and nothing is built or published without Release. Unanswered for half an
hour counts as Skip today; the next day asks again.
"""
import argparse
import datetime
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'scripts'))
import chromium_lock  # noqa: E402

WORK = ROOT/'out/chromium-release'
MAIN_WORK = ROOT/'out/chromium-release-main'
LOCK_FILE = ROOT/'out/chromium-release.lock'
LOGS = ROOT/'out/chromium-release-logs'
KEEP_LOGS = 30
LABEL = 'app.ikago.chromium-release'
SCHEDULE = {'Hour': 21, 'Minute': 0}
ASK_AGAIN = 3600  # "In 1 hour"
MAX_DELAYS = 3
CODEC_SUPPORT = 'scripts/build_cef.py'  # a release that has it ships the private CEF with platform codecs
MARKER = 'ikago-codecs.json'  # build_cef.py writes it into the private CEF; release.py refuses to publish without it
# The release machinery comes from main, so signing, notarization, the signed feed and the CEF build are always the
# current ones; the app's sources, the build and its checks stay exactly as they were in the release.
TOOLING = ['scripts/release.py', 'scripts/chromium_lock.py', 'scripts/package_app.py', 'scripts/fetch_sparkle.py',
           'scripts/build_cef.py', 'scripts/fetch_cef.py', 'CEF/patches', 'CEF/sparkle-lock.json']
# The Chromium checks come from main too, so a fix to a check counts on the next run instead of waiting for a release.
# They never ship (release builds leave Checks/ out). If main's checks don't build against the release's code, the
# release's own checks run instead.
CHECKS = ['Ikago/Checks/Chromium', 'scripts/run_chromium_checks.py', 'scripts/cookie_fixture.py', 'scripts/fixtures']

stage = 'starting'  # what the run was doing, for the failure report


def git(*args, cwd=ROOT, capture=True):
    result = subprocess.run(['git', *args], cwd=cwd, text=True, capture_output=capture)
    if result.returncode:
        raise SystemExit(f'git {" ".join(args)} failed:\n{result.stderr}')
    return result.stdout.strip() if capture else ''


def step(title, command, cwd, retries=0):
    global stage
    stage = title
    print(f'\n== {title}', flush=True)
    for attempt in range(retries + 1):
        if subprocess.run(command, cwd=cwd).returncode == 0:
            return
        if attempt < retries:
            print(f'{title} failed; trying once more in case it was a timing problem.', flush=True)
    raise SystemExit(f'{title} failed.')


def from_main(paths):
    """Puts main's committed copy (origin/main, the published one) of `paths` into the work tree, never the files of a
    checkout, so uncommitted edits can't ship."""
    for path in paths:
        if subprocess.run(['git', 'cat-file', '-e', f'origin/main:{path}'], cwd=WORK, capture_output=True).returncode:
            raise SystemExit(f'{path} is not on origin/main.')
        git('checkout', 'origin/main', '--', path, cwd=WORK)


def use_checks(ref):
    """Puts the Chromium checks at `ref` (origin/main, or HEAD for the release tag's own) into the work tree."""
    for path in CHECKS:
        target = WORK/path
        if target.is_dir(): shutil.rmtree(target)
        elif target.exists(): target.unlink()
        if subprocess.run(['git', 'cat-file', '-e', f'{ref}:{path}'], cwd=WORK, capture_output=True).returncode == 0:
            git('checkout', ref, '--', path, cwd=WORK)


def build_checks():
    """Builds the checks flavor with main's checks, falling back to the release's own when those don't build."""
    global stage
    stage = 'Building the checks'
    command = [sys.executable, 'scripts/build.py', '--flavor', 'checks', '--jobs', '4']
    use_checks('origin/main')
    print('\n== Building the checks (with main\'s Chromium checks)', flush=True)
    if subprocess.run(command, cwd=WORK).returncode == 0:
        return
    print('Main\'s checks did not build against this release; using the release\'s own checks.', flush=True)
    use_checks('HEAD')
    step('Building the checks', command, WORK)


def require_codecs():
    """Never ship a release without the platform codecs: the CEF in .cef/distribution must be Ikago's own build."""
    if not (WORK/'.cef/distribution'/MARKER).exists():
        raise SystemExit(f'.cef/distribution has no {MARKER}: it is the stock CEF, without the platform codecs. '
                         'build_cef.py did not produce a private CEF for this Chromium.')


# MARK: Versions

def last_release_tag():
    tags = [t for t in git('tag', '--list', 'v*').split() if re.fullmatch(r'v\d+\.\d+\.\d+', t)]
    if not tags:
        raise SystemExit('There is no release tag to start from.')
    return max(tags, key=lambda t: tuple(int(p) for p in t[1:].split('.')))


def file_at(tag, path):
    return json.loads(git('show', f'{tag}:{path}'))


def next_patch(tag):
    major, minor, patch = (int(p) for p in tag[1:].split('.'))
    return f'{major}.{minor}.{patch + 1}'


def look():
    """The last release's tag and lock, and the latest stable CEF. None when GitHub or the CEF index can't be reached."""
    if subprocess.run(['git', 'fetch', '--tags', 'origin', 'main'], cwd=ROOT, capture_output=True).returncode:
        return None
    tag = last_release_tag()
    lock = file_at(tag, chromium_lock.LOCK)
    try:
        return tag, lock, chromium_lock.latest_release(lock)
    except OSError:
        return None


def check():
    found = look()
    if not found:
        raise SystemExit('Could not reach GitHub or the CEF index.')
    tag, lock, latest = found
    print(f'{tag} has Chromium {lock["chromium_version"]}; the latest stable is {latest["chromium_version"]}.')
    print(f'needed={"true" if chromium_lock.is_behind(lock, latest) else "false"}')


# MARK: Release

def builds_entry(version, chromium):
    return (f'## {version} — {datetime.date.today().isoformat()}\n\n'
            f'- **Chromium {chromium}:** the latest security and stability fixes from the Chromium project.\n\n')


def update_main(version, build, lock, changes):
    """Main gets the release's Chromium (unless it already has a newer one), version and BUILDS.md entry. It is made in
    its own work tree and pushed, so the maintainer's checkout is never touched."""
    shutil.rmtree(MAIN_WORK, ignore_errors=True)
    subprocess.run(['git', 'worktree', 'prune'], cwd=ROOT)
    git('worktree', 'add', '--detach', str(MAIN_WORK), 'origin/main')
    try:
        current = chromium_lock.read_lock(MAIN_WORK)
        if chromium_lock.version_key(lock) > chromium_lock.version_key(current):
            chromium_lock.apply_version(MAIN_WORK, lock)
        config_file = MAIN_WORK/'scripts/release.json'
        config = json.loads(config_file.read_text())
        config['build'] = max(int(config['build']), build)
        if tuple(int(p) for p in version.split('.')) > tuple(int(p) for p in config['version'].split('.')):
            config['version'] = version
        config_file.write_text(json.dumps(config, indent=2) + '\n')
        builds = MAIN_WORK/'BUILDS.md'
        text = builds.read_text()
        head, marker, rest = text.partition('## Unreleased\n')
        if marker:
            unreleased, heading, older = rest.partition('\n## ')
            text = head + marker + unreleased.rstrip('\n') + '\n\n' + changes + (('## ' + older) if heading else '')
        else:
            text = text.rstrip('\n') + '\n\n' + changes
        builds.write_text(text.rstrip('\n') + '\n')
        git('add', '-u', cwd=MAIN_WORK)
        git('commit', '-m', f'chore(release): {version} (Chromium {lock["chromium_version"]})', cwd=MAIN_WORK)
        for attempt in range(2):
            if subprocess.run(['git', 'push', 'origin', 'HEAD:main'], cwd=MAIN_WORK).returncode == 0:
                return
            git('fetch', 'origin', 'main', cwd=MAIN_WORK)
            git('rebase', 'origin/main', cwd=MAIN_WORK)
        raise SystemExit('Could not bring main up to date; the release itself is published.')
    finally:
        subprocess.run(['git', 'worktree', 'remove', '--force', str(MAIN_WORK)], cwd=ROOT, capture_output=True)


def approved(chromium):
    """Asks the person before a scheduled release. True for Release; In 1 hour asks again later; anything else skips."""
    script = ['on run argv', 'set answer to display dialog (item 1 of argv) with title "Ikago" buttons '
              '{"Skip today", "In 1 hour", "Release"} default button "Release" giving up after 1800',
              'return (button returned of answer) & "|" & (gave up of answer)', 'end run']
    message = (f'Chromium {chromium} is out. Build, check and publish the Ikago security release now? '
               'It takes about half an hour and keeps the Mac busy.')
    for delay in range(MAX_DELAYS + 1):
        result = subprocess.run(['osascript', *sum((['-e', line] for line in script), []), message],
                                capture_output=True, text=True)
        button, _, gave_up = result.stdout.strip().partition('|')
        if result.returncode or gave_up == 'true' or button == 'Skip today':
            break
        if button == 'Release':
            return True
        if delay < MAX_DELAYS:
            print(f'Asked again in {ASK_AGAIN // 60} minutes.', flush=True)
            time.sleep(ASK_AGAIN)
    print('Not approved; the next scheduled run asks again.')
    return False


def release(trial, ask=False):
    """Returns True when it published (or, for a trial, finished), False when there was nothing to do or no network."""
    global stage
    found = look()
    if not found:
        print('Could not reach GitHub or the CEF index; the next run looks again.')
        return False
    tag, lock, latest = found
    if not chromium_lock.is_behind(lock, latest) and not trial:
        print(f'{tag} already has the latest stable Chromium ({lock["chromium_version"]}); nothing to release.')
        return False
    if ask and not approved(latest['chromium_version']):
        return False
    version = next_patch(tag)
    python = sys.executable
    shutil.rmtree(WORK, ignore_errors=True)
    subprocess.run(['git', 'worktree', 'prune'], cwd=ROOT)
    git('worktree', 'add', '--detach', str(WORK), tag)
    try:
        if subprocess.run(['git', 'cat-file', '-e', f'HEAD:{CODEC_SUPPORT}'], cwd=WORK, capture_output=True).returncode:
            raise SystemExit(f'{tag} predates the platform codecs; make a feature release first (release.py).')
        from_main(TOOLING)
        # The Mac's credentials first: a missing certificate or key must not cost a long build.
        step('Checking the signing and notarization credentials', [python, 'scripts/release.py', '--check'], WORK)
        step('Checking the GitHub CLI', ['gh', 'auth', 'status'], WORK)
        lock = chromium_lock.bump(WORK) or chromium_lock.read_lock(WORK)
        step('Building Ikago\'s own CEF', [python, 'scripts/build_cef.py'], WORK)
        step('Installing the CEF', [python, 'scripts/fetch_cef.py'], WORK)
        require_codecs()
        build_checks()
        step('Running the Chromium checks', [python, 'scripts/run_chromium_checks.py'], WORK, retries=1)
        main_build = json.loads(git('show', 'origin/main:scripts/release.json'))['build']
        build = max(int(file_at(tag, 'scripts/release.json')['build']), int(main_build)) + 1
        changes = builds_entry(version, lock['chromium_version'])
        notes = WORK/'out/chromium-notes.md'
        notes.parent.mkdir(parents=True, exist_ok=True)
        notes.write_text(changes.split('\n', 2)[2].strip() + '\n')
        command = [python, 'scripts/release.py', '--version', version, '--build', str(build), '--security',
                   '--notes', str(notes)]
        if not trial:
            command += ['--publish', '--tag-only']
        step('Releasing', command, WORK)
        if trial:
            print(f'\nTrial finished: Ikago {version} with Chromium {lock["chromium_version"]} built, passed its checks, '
                  'and was notarized and signed. Nothing was published.')
            return True
        stage = 'Updating main (the release itself is published)'
        update_main(version, build, lock, changes)
        print(f'\nPublished Ikago {version} with Chromium {lock["chromium_version"]}.')
        notify('Ikago released', f'Ikago {version} with Chromium {lock["chromium_version"]} is published.')
        return True
    finally:
        subprocess.run(['git', 'worktree', 'remove', '--force', str(WORK)], cwd=ROOT, capture_output=True)


# MARK: Running unattended

def notify(title, message):
    """A macOS notification; the text goes in as arguments, never into the script."""
    subprocess.run(['osascript', '-e', 'on run argv', '-e', 'display notification (item 1 of argv) with title (item 2 of argv)',
                    '-e', 'end run', message, title], capture_output=True)


def report_failure(reason):
    """A notification, and one open GitHub issue (not one per day) until it is closed."""
    notify('Ikago Chromium release failed', f'{stage}: {reason}'[:200])
    title = 'Automatic Chromium release failed'
    repo = json.loads((ROOT/'scripts/release.json').read_text())['repository']
    open_issues = subprocess.run(['gh', 'issue', 'list', '--repo', repo, '--state', 'open', '--search', f'{title} in:title',
                                  '--json', 'number', '--jq', '.[].number'], text=True, capture_output=True)
    if open_issues.returncode or open_issues.stdout.strip():
        return
    published = stage.startswith('Updating main')
    body = ('A new stable Chromium is out, but the automatic release stopped'
            + (' after publishing, while updating main' if published else ' before publishing')
            + f' (at: {stage}). The log is in out/chromium-release-logs on the maintainer\'s Mac. '
            + ('Installed copies have the new release; main still needs its Chromium, version and BUILDS.md entry. '
               if published else
               'Installed copies keep the previous release until this is fixed. Feature releases also wait '
               '(release.py refuses an outdated Chromium).'))
    subprocess.run(['gh', 'issue', 'create', '--repo', repo, '--title', title, '--body', body], capture_output=True)


def start_log():
    """Copies everything printed, and everything the steps print, into out/chromium-release-logs/<time>.log."""
    LOGS.mkdir(parents=True, exist_ok=True)
    for old in sorted(LOGS.glob('2*.log'))[:-KEEP_LOGS + 1]:
        old.unlink()
    path = LOGS/f'{datetime.datetime.now():%Y-%m-%d-%H%M%S}.log'
    tee = subprocess.Popen(['tee', str(path)], stdin=subprocess.PIPE)
    saved = os.dup(1), os.dup(2)
    sys.stdout.flush()
    sys.stderr.flush()
    os.dup2(tee.stdin.fileno(), 1)
    os.dup2(tee.stdin.fileno(), 2)
    tee.stdin.close()
    sys.stdout.reconfigure(line_buffering=True)
    sys.stderr.reconfigure(line_buffering=True)

    def stop():
        sys.stdout.flush()
        sys.stderr.flush()
        os.dup2(saved[0], 1)  # the pipe's last writers: tee sees the end and finishes
        os.dup2(saved[1], 2)
        tee.wait(timeout=30)
    return path, stop


def run_unattended(trial, ask=False):
    LOCK_FILE.parent.mkdir(parents=True, exist_ok=True)
    lock = LOCK_FILE.open('w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise SystemExit('Another Chromium release run is in progress.')
    path, stop = start_log()
    awake = subprocess.Popen(['caffeinate', '-i', '-w', str(os.getpid())], stdout=subprocess.DEVNULL)  # no sleep mid-build
    print(f'Chromium release run, {datetime.datetime.now():%Y-%m-%d %H:%M}{" (trial)" if trial else ""}. Log: {path}')
    code = 0
    try:
        release(trial, ask)
    except (Exception, SystemExit) as error:  # a failed step ends the run; the report says where
        code = 1
        reason = str(error.code if isinstance(error, SystemExit) else error or type(error).__name__)
        print(f'\nFAILED at "{stage}": {reason}')
        if not trial:
            report_failure(reason.strip().splitlines()[0] if reason.strip() else type(error).__name__)
    finally:
        awake.terminate()
        stop()
    sys.exit(code)


# MARK: Schedule

def main_checkout():
    """The main checkout, also from a worktree: the schedule always runs the main checkout's copy of this script."""
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=ROOT,
                            capture_output=True, text=True, check=True).stdout.strip()
    return Path(common).parent


def build_launcher(main, python):
    """Compiles and signs a tiny native executable named 'Ikago Chromium Release' so macOS Login Items & Extensions
    displays it clearly by name (and Developer ID) instead of 'python3'."""
    launcher = main/'out/Ikago Chromium Release'
    launcher.parent.mkdir(parents=True, exist_ok=True)
    source = main/'out/ikago-chromium-release-launcher.c'
    esc = lambda s: s.replace('\\', '\\\\').replace('"', '\\"')
    source.write_text(
        '#include <unistd.h>\n'
        'int main(void) {\n'
        f'    char *argv[] = {{"{esc(python)}", "{esc(str(main/"scripts/release_chromium.py"))}", "--scheduled", NULL}};\n'
        '    execv(argv[0], argv);\n'
        '    return 1;\n'
        '}\n'
    )
    subprocess.run(['cc', '-O2', str(source), '-o', str(launcher)], check=True)
    source.unlink(missing_ok=True)
    identities = subprocess.run(['security', 'find-identity', '-v', '-p', 'codesigning'], capture_output=True, text=True).stdout
    match = re.search(r'"(Developer ID Application: [^"]+)"', identities)
    if match:
        subprocess.run(['codesign', '--force', '--sign', match.group(1), '--options', 'runtime', str(launcher)], check=True)
    return launcher


def launch_agent_plist(main=None, python=None, program=None):
    main = main or main_checkout()
    args = [str(program)] if program else [python or sys.executable, str(main/'scripts/release_chromium.py'), '--scheduled']
    return plistlib.dumps({
        'Label': LABEL,
        'AssociatedBundleIdentifiers': ['app.ikago.browser'],
        'ProgramArguments': args,
        'WorkingDirectory': str(main),
        'StartCalendarInterval': SCHEDULE,
        # launchd's own PATH has no gh, cmake, ninja or Homebrew; use the one the person installed from.
        'EnvironmentVariables': {'PATH': os.environ.get('PATH', '/usr/bin:/bin:/usr/sbin:/sbin')},
        'StandardOutPath': str(main/'out/chromium-release-logs/launchd.log'),
        'StandardErrorPath': str(main/'out/chromium-release-logs/launchd.log'),
        'ProcessType': 'Background',
    })


def agent_path():
    return Path.home()/'Library/LaunchAgents'/f'{LABEL}.plist'


def launchctl(*args):
    return subprocess.run(['launchctl', *args], capture_output=True, text=True)


def install_schedule():
    main = main_checkout()
    (main/'out/chromium-release-logs').mkdir(parents=True, exist_ok=True)
    launcher = build_launcher(main, sys.executable)
    path = agent_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(launch_agent_plist(main, program=launcher))
    domain = f'gui/{os.getuid()}'
    launchctl('bootout', f'{domain}/{LABEL}')  # replaces an older copy; fails harmlessly when none is loaded
    result = launchctl('bootstrap', domain, str(path))
    if result.returncode:
        raise SystemExit(f'launchctl bootstrap failed: {result.stderr.strip()}')
    print(f'Scheduled: daily at {SCHEDULE["Hour"]:02d}:{SCHEDULE["Minute"]:02d}, from {main}. Plist: {path}')
    print('Manage it in System Settings ▸ General ▸ Login Items & Extensions (under "Ikago Chromium Release").')


def remove_schedule():
    launchctl('bootout', f'gui/{os.getuid()}/{LABEL}')
    agent_path().unlink(missing_ok=True)
    (main_checkout()/'out/Ikago Chromium Release').unlink(missing_ok=True)
    print('The daily Chromium release schedule is removed.')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    what = parser.add_mutually_exclusive_group()
    what.add_argument('--check', action='store_true', help='Only say whether a release is needed')
    what.add_argument('--trial', action='store_true', help='Everything but publishing')
    what.add_argument('--scheduled', action='store_true', help='Ask before releasing (what the schedule runs)')
    what.add_argument('--install-schedule', action='store_true', help='Run daily with a LaunchAgent')
    what.add_argument('--remove-schedule', action='store_true', help='Remove that LaunchAgent')
    args = parser.parse_args()
    if args.check:
        check()
    elif args.install_schedule:
        install_schedule()
    elif args.remove_schedule:
        remove_schedule()
    else:
        run_unattended(args.trial, ask=args.scheduled)


if __name__ == '__main__':
    main()
