#!/usr/bin/env python3
"""Ask Chromium, in a Debug build, for every web feature that may need Chrome's own UI, one launch per feature.

Ikago's Chromium pages have no Chrome tab, so a feature that opens Chrome's dialog, bubble or chooser can crash, hang or
put a Chromium window on screen (FedCM's sign-in crashed). Chromium's own dialogs, such as Sign in, are fine attached
to Ikago's window (`ChromiumWindowGuard`); a free one fails. Each probe in scripts/fixtures/web-features.html runs as if
from a click; the sweep reports any launch that died, hung or showed a Chromium window.

    python3 scripts/web_feature_sweep.py [probe ...]      # all probes, or only those named
    python3 scripts/web_feature_sweep.py --focus          # also the ones that take the screen (fullscreen, eyedropper, print)

Probes run on fresh disposable profiles, so features that only appear with saved state (a signed-in account, paired
devices, saved passkeys) need a fixture of their own, as FedCM's check has.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os, re, shutil, signal, subprocess, sys, tempfile, threading, time

ROOT = Path(__file__).resolve().parents[1]
APP = Path(os.environ.get('IKAGO_APP_PATH', str(ROOT/'build/debug/Ikago.app')))
PAGE = (ROOT/'scripts/fixtures/web-features.html').read_text()
# They take the screen or the pointer, or make sound, so only with --focus.
FOCUS_ONLY = {'eyedropper', 'fullscreenKeyboard', 'keyboardLock', 'speak', 'print', 'pointerLock'}
NAVIGATIONS = {'httpAuth': ('/auth', 6), 'pdf': ('/doc.pdf', 6), 'translate': ('/fr', 8)}
PDF = (b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj "
       b"3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF")
FRENCH = "<!doctype html><html lang=fr><title>fr</title><p>" + "Bonjour, ceci est une page en francais pour la traduction. " * 40


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def send(self, code, body, kind, headers=()):
        data = body if isinstance(body, bytes) else body.encode()
        self.send_response(code); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(data)))
        for key, value in headers: self.send_header(key, value)
        self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        path = self.path.split('?')[0]
        if path == '/auth': return self.send(401, 'Sign-in required', 'text/plain', [('WWW-Authenticate', 'Basic realm="sweep"')])
        if path == '/doc.pdf': return self.send(200, PDF, 'application/pdf')
        if path == '/fr': return self.send(200, FRENCH, 'text/html; charset=utf-8')
        if path == '/manifest.json': return self.send(200, '{"name":"Sweep","start_url":"/","display":"standalone"}', 'application/json')
        self.send(200, PAGE, 'text/html')
    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length') or 0))
        self.send(200, '<p>Received', 'text/html')


def launch(profile, actions, log, limit, focus):
    log.write_text('')
    subprocess.run(['open', '-n', *([] if focus else ['-g']), '--env', 'IKAGO_TEST_MODE=1', '--env', f'IKAGO_TEST_PROFILE={profile}',
                    '--env', f'IKAGO_TEST_ACTIONS={actions}', '--stdout', str(log), '--stderr', str(log), str(APP)], check=True)
    pid, start = None, time.time()
    while time.time() - start < limit:
        text = log.read_text(errors='replace')
        if 'IKTEST exit' in text: return 'ok', text
        if found := re.search(r'IKTEST pid (\d+)', text): pid = int(found.group(1))
        if pid:
            try: os.kill(pid, 0)
            except ProcessLookupError: return 'DIED', text
        time.sleep(0.5)
    if pid:
        try: os.kill(pid, signal.SIGKILL)
        except ProcessLookupError: pass
    return 'HUNG', log.read_text(errors='replace')


def main():
    focus = '--focus' in sys.argv
    chosen = [a for a in sys.argv[1:] if not a.startswith('--')]
    names = re.findall(r'^  ([a-zA-Z]+):', PAGE, re.M) + list(NAVIGATIONS)
    names = [n for n in names if (not chosen or n in chosen) and (focus or n not in FOCUS_ONLY)]
    server = ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f'http://localhost:{server.server_port}'
    failures = []
    with tempfile.TemporaryDirectory(prefix='ikago-sweep-') as work:
        work = Path(work)
        template = work/'template'; template.mkdir()
        launch(template, 'wait:3;engine:chromium;wait:2;quit', work/'template.log', 40, False)
        for name in names:
            profile = work/name; shutil.copytree(template, profile)
            path, wait = NAVIGATIONS.get(name, ('/', 30 if name == 'hang' else 8))
            step = '' if name in NAVIGATIONS else f';cdpeval:probes.{name}()'
            actions = f'wait:4;open:{base}{path};wait:4;pagekind{step};wait:{wait};js:return location.href;quit'
            result, text = launch(profile, actions, work/f'{name}.log', wait + 40, focus)
            if 'engine=chromium' not in text: result = 'NOT-CHROMIUM'
            shown = sorted(set(re.findall(r'IKTEST windowclose (\S*NativeWidget\S*) main=\S+ visible=true attached=false', text)))
            if shown and result == 'ok': result = 'WINDOW'
            print(f'{name:20} {result}{"  " + ", ".join(shown) if shown else ""}', flush=True)
            if result != 'ok':
                failures.append(name); shutil.copy(work/f'{name}.log', ROOT/f'out/sweep-{name}.log')
            shutil.rmtree(profile, ignore_errors=True)
    server.shutdown()
    if failures: raise SystemExit(f'{len(failures)} of {len(names)} probes failed: {", ".join(failures)} (logs in out/)')
    print(f'All {len(names)} probes passed.')


if __name__ == '__main__':
    (ROOT/'out').mkdir(exist_ok=True)
    main()
