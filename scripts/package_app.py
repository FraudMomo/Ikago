#!/usr/bin/env python3
"""Assemble and sign Ikago.app: Info.plist, assets, the CEF framework and its helper apps."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import tempfile
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
RELEASE = json.loads((ROOT/'scripts/release.json').read_text())
VERSION, BUILD = RELEASE['version'], str(RELEASE['build'])
# Release builds made by scripts/release.py: signed for notarization and updated through Sparkle.
DISTRIBUTION = os.environ.get('IKAGO_DISTRIBUTION') == '1'
# A copy for trying changes next to the installed Ikago (`install_test.sh`): its own name, app ID and data, so it never
# reads or changes the person's Ikago (`AppIdentity`).
TEST_BUILD = os.environ.get('IKAGO_TEST_BUILD') == '1'
if DISTRIBUTION and TEST_BUILD:
    raise SystemExit('A test build is never a release.')
BUNDLE_ID = 'app.ikago.browser.test' if TEST_BUILD else 'app.ikago.browser'
HELPERS = ['', ' (Alerts)', ' (GPU)', ' (Plugin)', ' (Renderer)']


def signing_identity(flavor):
    """IKAGO_SIGN_IDENTITY wins. Distribution needs Developer ID; release prefers Developer ID, then Apple
    Development; otherwise ad hoc."""
    if identity := os.environ.get('IKAGO_SIGN_IDENTITY'):
        return identity
    found = subprocess.run(['security', 'find-identity', '-v', '-p', 'codesigning'], capture_output=True, text=True).stdout
    if DISTRIBUTION:
        if 'Developer ID Application' not in found:
            raise SystemExit('A distribution build needs a "Developer ID Application" certificate in your keychain.')
        return 'Developer ID Application'
    if flavor != 'release':
        return '-'
    # Local builds use the same certificate as published ones when it's here: the Keychain trusts the app by its
    # signature, so switching between the two would ask for the keychain password each time.
    if 'Developer ID Application' in found:
        return 'Developer ID Application'
    return 'Apple Development' if 'Apple Development' in found else '-'


def sign(path, identity, entitlements=None, deep=False):
    # A locked keychain would wait forever for someone to answer, so this has a time limit. Notarization needs
    # Apple's secure timestamp and the hardened runtime on all code; local builds skip the network timestamp.
    command = ['codesign', '--force', '--timestamp' if DISTRIBUTION else '--timestamp=none', '--sign', identity]
    if deep:
        command.append('--deep')
    if identity != '-':
        command += ['--options', 'runtime']
    if entitlements:
        command += ['--entitlements', str(entitlements)]
    subprocess.run(command + [str(path)], check=True, timeout=300 if DISTRIBUTION else 120, capture_output=True)


def team_id(identity):
    """The team a signing identity belongs to, read from a signature it makes; None for ad hoc."""
    if identity == '-':
        return None
    with tempfile.TemporaryDirectory() as folder:
        probe = Path(folder)/'probe'
        shutil.copyfile('/usr/bin/true', probe)  # not copy2: system flags would block signing
        probe.chmod(0o755)
        sign(probe, identity)
        details = subprocess.run(['codesign', '-dv', str(probe)], capture_output=True, text=True).stderr
    match = re.search(r'^TeamIdentifier=([A-Z0-9]{10})$', details, re.MULTILINE)
    return match.group(1) if match else None


def with_app_group(entitlements, team, extra=None):
    """Adds the team-prefixed app group whose container macOS locks to this team (ProtectedStorage)."""
    if not team and not extra:
        return entitlements
    values = plistlib.loads(Path(entitlements).read_bytes())
    if team:
        values['com.apple.security.application-groups'] = [f'{team}.{BUNDLE_ID}']
    if extra:
        values.update(extra)
    suffix = f'-{team}' if team else ''
    if extra:
        suffix += '-cxp'
    out = ROOT/'out'/f'{Path(entitlements).stem}{suffix}.entitlements'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(plistlib.dumps(values))
    return out


def find_provisioning_profile(bundle_id, team):
    """Finds a matching macOS provisioning profile with the AutoFill Credential Provider capability."""
    if not team:
        return None
    target_app_id = f'{team}.{bundle_id}'
    roots = [
        ROOT/'.profiles',
        Path.home()/'Downloads',
        Path.home()/'Library/Developer/Xcode/UserData/Provisioning Profiles',
        Path.home()/'Library/MobileDevice/Provisioning Profiles',
    ]
    candidates = []
    for folder in roots:
        if not folder.is_dir():
            continue
        for ext in ('*.provisionprofile', '*.mobileprovision'):
            candidates.extend(folder.glob(ext))
    best = None
    for path in sorted(candidates, key=lambda p: p.stat().st_mtime, reverse=True):
        decoded = subprocess.run(['security', 'cms', '-D', '-i', str(path)], capture_output=True).stdout
        if not decoded:
            continue
        try:
            profile = plistlib.loads(decoded)
        except Exception:
            continue
        ent = profile.get('Entitlements', {})
        app_id = ent.get('com.apple.application-identifier') or ent.get('application-identifier')
        if app_id == target_app_id and ent.get('com.apple.developer.authentication-services.autofill-credential-provider'):
            best = path
            break
    return best


def embed_credential_provider(app, identity, team):
    """Embeds IkagoCredentialProvider.appex when matching provisioning profiles are present."""
    plug_in = app/'Contents/PlugIns/IkagoCredentialProvider.appex'
    main_profile_dst = app/'Contents/embedded.provisionprofile'
    shutil.rmtree(plug_in, ignore_errors=True)
    main_profile_dst.unlink(missing_ok=True)
    if identity == '-' or not team:
        return False
    ext_bundle_id = f'{BUNDLE_ID}.credential-provider'
    main_profile = find_provisioning_profile(BUNDLE_ID, team)
    ext_profile = find_provisioning_profile(ext_bundle_id, team)
    if not main_profile or not ext_profile:
        return False
    ext_contents = plug_in/'Contents'
    (ext_contents/'MacOS').mkdir(parents=True, exist_ok=True)
    subprocess.run([
        'xcrun', 'swiftc', '-module-cache-path', str(ROOT/'out/ModuleCache'), '-swift-version', '6', '-O',
        '-target', 'arm64-apple-macos26.0', '-application-extension',
        '-module-name', 'IkagoCredentialProvider',
        '-Xlinker', '-e', '-Xlinker', '_NSExtensionMain',
        '-framework', 'Foundation', '-framework', 'AppKit', '-framework', 'AuthenticationServices',
        '-o', str(ext_contents/'MacOS/IkagoCredentialProvider'),
        str(ROOT/'CredentialProvider/CredentialProviderViewController.swift'),
    ], check=True)
    (ext_contents/'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleDevelopmentRegion': 'en',
        'CFBundleDisplayName': 'Ikago Passwords',
        'CFBundleExecutable': 'IkagoCredentialProvider',
        'CFBundleIdentifier': ext_bundle_id,
        'CFBundleInfoDictionaryVersion': '6.0',
        'CFBundleName': 'IkagoCredentialProvider',
        'CFBundlePackageType': 'XPC!',
        'CFBundleShortVersionString': VERSION,
        'CFBundleVersion': BUILD,
        'LSMinimumSystemVersion': '26.0',
        'NSExtension': {
            'NSExtensionPointIdentifier': 'com.apple.authentication-services-credential-provider-ui',
            'NSExtensionPrincipalClass': 'CredentialProviderViewController',
            'NSExtensionAttributes': {
                'ASCredentialProviderExtensionCapabilities': {
                    'ProvidesPasswords': True,
                    'SupportsCredentialExchange': True,
                    'SupportedCredentialExchangeVersions': ['1.0'],
                },
            },
        },
    }))
    shutil.copy2(ext_profile, ext_contents/'embedded.provisionprofile')
    ext_entitlements = ROOT/'out'/f'credential-provider-{team}.entitlements'
    ext_entitlements.parent.mkdir(parents=True, exist_ok=True)
    ext_entitlements.write_bytes(plistlib.dumps({
        'com.apple.security.app-sandbox': True,
        'com.apple.developer.authentication-services.autofill-credential-provider': True,
        'com.apple.application-identifier': f'{team}.{ext_bundle_id}',
        'com.apple.developer.team-identifier': team,
    }))
    sign(plug_in, identity, ext_entitlements)
    shutil.copy2(main_profile, main_profile_dst)
    print(f'Embedded Credential Exchange extension ({ext_bundle_id})')
    return True


def sign_bundle(app, framework, identity, entitlements):
    # --deep doesn't reach the framework's Libraries folder, and library validation rejects
    # anything left with a different team (such as libcef_sandbox.dylib), so sign those first.
    for library in (framework/'Libraries').rglob('*.dylib'):
        if not library.is_symlink():
            sign(library, identity)
    sign(framework, identity, deep=True)
    # Sparkle's installer pieces first, then its framework (no --deep: each part gets the hardened runtime).
    sparkle = app/'Contents/Frameworks/Sparkle.framework'
    for part in ('Versions/B/Autoupdate', 'Versions/B/Updater.app'):
        if (sparkle/part).exists():
            sign(sparkle/part, identity)
    sign(sparkle, identity)
    restricted = ROOT/('CEF/helper-restricted.entitlements' if identity != '-' else 'CEF/helper-restricted-development.entitlements')
    # Helpers read and write the Chromium profiles, so they need the same group as the app.
    team = team_id(identity)
    has_cxp = embed_credential_provider(app, identity, team)
    app_extra = {
        'com.apple.developer.authentication-services.autofill-credential-provider': True,
        'com.apple.application-identifier': f'{team}.{BUNDLE_ID}',
        'com.apple.developer.team-identifier': team,
    } if has_cxp else None
    app_entitlements = with_app_group(entitlements, team, extra=app_extra)
    helper_entitlements = with_app_group(entitlements, team)
    restricted = with_app_group(restricted, team)
    for helper in (app/'Contents/Frameworks').glob('Ikago Helper*.app'):
        # Only the base helper hosts Chromium's capture service; the others never need the devices.
        sign(helper, identity, helper_entitlements if helper.name == 'Ikago Helper.app' else restricted)
    # The stdio bridge for agents that only start local programs (AgentBridge/): no entitlements.
    if (app/'Contents/Helpers/ikago-mcp').exists():
        sign(app/'Contents/Helpers/ikago-mcp', identity)
    sign(app, identity, app_entitlements)


def package_cef_locales(framework, source_framework):
    """Match Ikago's English UI; preserve ICU and the engine's required fallback strings."""
    resources, source = framework/'Resources', source_framework/'Resources'
    english = [folder for folder in source.glob('*.lproj')
               if folder.stem == 'en' or folder.stem.startswith('en_')]
    if not (source/'en.lproj/locale.pak').is_file():
        raise SystemExit('CEF is missing its required English fallback locale.')
    # Restore retained resources when reusing a bundle that was packaged differently.
    for folder in english:
        target = resources/folder.name
        if not target.exists():
            shutil.copytree(folder, target)
    keep = {folder.name for folder in english}
    removed = 0
    for folder in resources.glob('*.lproj'):
        if folder.name not in keep:
            removed += sum(path.stat().st_size for path in folder.rglob('*') if path.is_file())
            shutil.rmtree(folder)
    print(f'CEF locale resources: English fallbacks retained; removed {removed / 1024**2:.2f} MiB', flush=True)


def package_acknowledgements(folder):
    """The licenses a distributed build must carry: Chromium's generated credits and every bundled component's."""
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    files = {
        'Ikago License.txt': ROOT/'LICENSE',
        'Third-Party Notices.md': ROOT/'THIRD_PARTY_NOTICES.md',
        'Chromium Credits.html': ROOT/'.cef/distribution/CREDITS.html',
        'CEF License.txt': ROOT/'.cef/distribution/LICENSE.txt',
        'Sparkle License.txt': ROOT/'.sparkle/Sparkle/LICENSE',
    }
    for name, source in files.items():
        if not source.is_file():
            raise SystemExit(f'Missing license file for the build: {source}')
        shutil.copyfile(source, folder/name)


def main():
    app, flavor = Path(sys.argv[1]), sys.argv[2]
    cef_build = Path(sys.argv[3]) if len(sys.argv) > 3 else ROOT/'out/cef'
    contents = app/'Contents'
    for folder in ('MacOS', 'Resources', 'Frameworks'):
        (contents/folder).mkdir(parents=True, exist_ok=True)

    info = plistlib.loads((ROOT/'Ikago/Resources/Info.plist').read_bytes())
    info.update(CFBundleExecutable='Ikago', CFBundleIdentifier=BUNDLE_ID, CFBundleName='Ikago', CFBundleDisplayName='Ikago',
                CFBundlePackageType='APPL', CFBundleShortVersionString=VERSION, CFBundleVersion=BUILD,
                NSPrincipalClass='IKCEFApplication', LSMinimumSystemVersion='26.0')
    if TEST_BUILD:
        # Build 0 so Launch Services prefers the installed Ikago for links and the default browser.
        info.update(CFBundleName='Ikago Test', CFBundleDisplayName='Ikago Test', CFBundleVersion='0', IkagoTestBuild=True)
    if DISTRIBUTION:
        # Sparkle: the feed, the key updates and the feed must be signed with, a check twice a day, and no system profiling.
        info.update(SUFeedURL=RELEASE['feed'], SUPublicEDKey=RELEASE['updatePublicKey'], SUEnableAutomaticChecks=True,
                    SUScheduledCheckInterval=43200, SUAllowsAutomaticUpdates=True, SUEnableSystemProfiling=False,
                    # Only a feed signed with the update key is believed, and a download is verified before it opens.
                    SURequireSignedFeed=True, SUVerifyUpdateBeforeExtraction=True)
    if flavor == 'debug':
        # The hands-on demo (scripts/demo.sh) serves sites like accounts.ikago-demo.localhost over plain HTTP on this Mac;
        # App Transport Security exempts only localhost itself. Debug builds only.
        info['NSAppTransportSecurity'] = {'NSExceptionDomains': {'localhost': {
            'NSIncludesSubdomains': True, 'NSExceptionAllowsInsecureHTTPLoads': True}}}
    (contents/'Info.plist').write_bytes(plistlib.dumps(info))

    if flavor == 'release':
        binary = contents/'MacOS/Ikago'
        # Keep a matching unstripped image for atos/sample symbolication outside the distributed app.
        digest = hashlib.sha256(binary.read_bytes()).hexdigest()[:16]
        symbols = ROOT/'out/symbols'/digest
        symbols.mkdir(parents=True, exist_ok=True)
        shutil.copy2(binary, symbols/'Ikago')
        subprocess.run(['xcrun', 'strip', '-x', str(binary)], check=True, capture_output=True)

    # Password matching groups sites by registrable domain (PublicSuffix.swift).
    shutil.copyfile(ROOT/'Ikago/Resources/public_suffix_list.dat', contents/'Resources/public_suffix_list.dat')
    shutil.copyfile(ROOT/'Ikago/Resources/webkit-logo.svg', contents/'Resources/webkit-logo.svg')
    # The marks of the agents Ikago recognizes (AgentLogos.swift).
    shutil.rmtree(contents/'Resources/agent-logos', ignore_errors=True)
    shutil.copytree(ROOT/'Ikago/Resources/agent-logos', contents/'Resources/agent-logos')
    # Ikago Home's own background pictures (HomeBackground.Preset).
    shutil.rmtree(contents/'Resources/home-backgrounds', ignore_errors=True)
    shutil.copytree(ROOT/'Ikago/Resources/home-backgrounds', contents/'Resources/home-backgrounds')

    # Sparkle checks for and installs updates. Ikago isn't sandboxed, so its XPC services aren't needed.
    sparkle = contents/'Frameworks/Sparkle.framework'
    shutil.rmtree(sparkle, ignore_errors=True)
    shutil.copytree(ROOT/'.sparkle/Sparkle/Sparkle.framework', sparkle, symlinks=True)
    shutil.rmtree(sparkle/'Versions/B/XPCServices', ignore_errors=True)
    if (sparkle/'XPCServices').is_symlink():
        (sparkle/'XPCServices').unlink()
    package_acknowledgements(contents/'Resources/Acknowledgements')

    framework = contents/'Frameworks/Chromium Embedded Framework.framework'
    source_framework = ROOT/'.cef/distribution/Release/Chromium Embedded Framework.framework'
    # Reused app bundles must pick up SDK updates too, rather than keep an older signed framework. The stock and the
    # system-decoder CEF share a version, so the copy is tied to the installed SDK's own binary, not its version.
    source_binary = (source_framework/'Chromium Embedded Framework').resolve().stat()
    installed = f'{source_binary.st_size}:{source_binary.st_mtime_ns}'
    stamp = ROOT/'out/cef-framework'/(hashlib.sha256(str(app.resolve()).encode()).hexdigest()[:16] + '.stamp')
    if framework.exists() and (not stamp.exists() or stamp.read_text() != installed):
        shutil.rmtree(framework)
    if not framework.exists():
        shutil.copytree(source_framework, framework, symlinks=True)
        stamp.parent.mkdir(parents=True, exist_ok=True)
        stamp.write_text(installed)
    package_cef_locales(framework, source_framework)
    for suffix in HELPERS:
        name = 'Ikago Helper' + suffix
        helper = contents/'Frameworks'/(name + '.app')/'Contents'
        (helper/'MacOS').mkdir(parents=True, exist_ok=True)
        shutil.copy2(cef_build/'IkagoHelper', helper/'MacOS'/name)
        role = suffix.replace(' (', '.').replace(')', '').lower()
        (helper/'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleExecutable': name, 'CFBundleIdentifier': f'{BUNDLE_ID}.helper{role}', 'CFBundleName': name,
            'CFBundlePackageType': 'APPL', 'LSBackgroundOnly': True, 'LSMinimumSystemVersion': '26.0'}))
    subprocess.run(['xcrun', 'actool', str(ROOT/'Ikago/Resources/Assets.xcassets'), '--compile', str(contents/'Resources'),
                    '--platform', 'macosx', '--minimum-deployment-target', '26.0', '--app-icon', 'IkagoAppIcon',
                    '--output-partial-info-plist', str(ROOT/'out/asset-info.plist')], check=True, capture_output=True)

    identity = signing_identity(flavor)
    # Ad hoc signatures have no team, so only they need library validation turned off.
    entitlements = ROOT/('Ikago/Resources/Ikago.entitlements' if identity != '-' else 'CEF/development.entitlements')
    try:
        sign_bundle(app, framework, identity, entitlements)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as error:
        if identity == '-':
            raise
        print(f'Signing with {identity} failed ({error}); signing ad hoc instead.', flush=True)
        identity = '-'
        sign_bundle(app, framework, identity, ROOT/'CEF/development.entitlements')
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
    # macOS keeps an app's icon cached until the bundle's own date changes, and this folder is reused between builds.
    # Dating it now (the signature doesn't cover it) lets a copy from the DMG show its current icon.
    os.utime(app)
    # A privacy API without its Info.plist key makes macOS end the app on first use (0.7.2's Google sign-in crash).
    subprocess.run([sys.executable, str(ROOT/'scripts/check_crash_risks.py'), str(app)], check=True)
    print(f'Signed {app} with {"an ad hoc signature" if identity == "-" else identity}')


if __name__ == '__main__':
    main()
