#!/usr/bin/env python3
"""Task benchmark for Ikago's MCP agent tools: what a real agent pays to finish whole tasks.

Each task (scripts/agent_eval_tasks.json) runs in a fresh debug Ikago (test mode, its own temporary profile and agent
port, never your Ikago) against a local fixture site (scripts/fixtures/agent-eval/) or the live web. The agent is the
Codex CLI (`--agent codex`, the default) or Claude Code CLI (`--agent claude`) with only the ikago tools. Per run it records success, turns, tool calls by name, tokens,
cost, wall time, tool errors and how many characters of tool results came back. Results land in
out/agent-eval/<label>-<timestamp>.json, with the raw streams in a .jsonl beside it.

  python3 scripts/agent_eval.py --tasks fixtures --label baseline                      # Codex, its default model
  python3 scripts/agent_eval.py --model gpt-6-luna --tasks fixtures --label baseline-luna
  python3 scripts/agent_eval.py --agent claude --model haiku --tasks fixtures --label baseline-haiku
  python3 scripts/agent_eval.py --compare out/agent-eval/before.json out/agent-eval/after.json

Tasks: a comma list of ids, or all, fixtures, live. The agent's token never reaches the output or the saved files.
Uses the agent CLI's own login (nothing is copied or changed in ~/.codex or ~/.claude) and spends real tokens. Codex runs with
--ignore-user-config, so none of the person's MCP servers, plugins or hooks load, and with its shell, web search and other
tools turned off; anything else it still calls is recorded as extra_tools. Codex reports no cost and no turn count.
"""
import argparse
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime

ROOT = pathlib.Path(__file__).resolve().parent.parent
TASKS_FILE = ROOT / 'scripts' / 'agent_eval_tasks.json'
FIXTURES = ROOT / 'scripts' / 'fixtures' / 'agent-eval'
FIXTURE_SERVER = ROOT / 'scripts' / 'browser-fixture-server.py'
OUT = ROOT / 'out' / 'agent-eval'
CLAUDE = os.environ.get('CLAUDE_BIN', '/Users/momo/.local/bin/claude')
CODEX = os.environ.get('CODEX_BIN', '/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex')
REAL_PORT = 47811  # the person's own Ikago: a test instance must never use it


# ---- Fixture site and Ikago instance ------------------------------------------------------------------------------

def start_fixture_server(work):
    port_file = work / 'fixture.port'
    process = subprocess.Popen([sys.executable, str(FIXTURE_SERVER), str(FIXTURES), str(port_file)],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(100):
        if port_file.exists() and port_file.read_text().strip():
            return process, f'http://127.0.0.1:{port_file.read_text().strip()}'
        time.sleep(0.05)
    process.kill()
    raise SystemExit('The fixture server did not start.')


def running_copies(app):
    executable = str(app / 'Contents' / 'MacOS' / 'Ikago')
    out = subprocess.run(['pgrep', '-f', executable], capture_output=True, text=True).stdout.split()
    return [int(p) for p in out]


def wait_for_no_copies(app, seconds=90):
    """Runs share one debug build: let an earlier instance of it finish first, but never kill it."""
    deadline = time.time() + seconds
    while running_copies(app) and time.time() < deadline:
        time.sleep(1)
    if running_copies(app):
        print('warning: another copy of this debug build is still running; launching a separate instance anyway', file=sys.stderr)


class Ikago:
    """One debug instance of the app with the agent server on, quit by the harness when the run is over."""

    def __init__(self, app, work, lifetime):
        self.log = work / 'ikago.log'
        self.profile = work / 'profile'
        self.profile.mkdir()
        actions = f'wait:1;agent:on;wait:{int(lifetime)};quit'
        command = ['open', '-n', '-g', '--stdout', str(self.log), '--stderr', str(work / 'ikago.err'),
                   '--env', 'IKAGO_TEST_MODE=1', '--env', f'IKAGO_TEST_PROFILE={self.profile}',
                   '--env', f'IKAGO_TEST_ACTIONS={actions}', str(app)]
        self.log.touch()
        subprocess.run(command, check=True)
        self.pid = self.endpoint = self.token = None
        deadline = time.time() + 60
        while time.time() < deadline and not (self.pid and self.token):
            text = self.log.read_text(errors='replace')
            if m := re.search(r'IKTEST pid (\d+)', text):
                self.pid = int(m.group(1))
            if m := re.search(r'IKTEST agent token (\S+) endpoint (\S+)', text):
                self.token, self.endpoint = m.group(1), m.group(2)
            time.sleep(0.2)
        if not (self.pid and self.token) or self.endpoint == 'none':
            self.stop()
            raise RuntimeError('Ikago did not report an agent endpoint within 60 s')
        if str(REAL_PORT) in self.endpoint:
            self.stop()
            raise RuntimeError('refusing to use the real Ikago port')

    def stop(self):
        """Quits this instance only (by its own pid), waiting until it is gone."""
        if not self.pid:
            return
        for sig, wait in ((signal.SIGTERM, 15), (signal.SIGKILL, 10)):
            try:
                os.kill(self.pid, sig)
            except ProcessLookupError:
                return
            deadline = time.time() + wait
            while time.time() < deadline:
                try:
                    os.kill(self.pid, 0)
                except ProcessLookupError:
                    return
                time.sleep(0.2)


# ---- One agent run -------------------------------------------------------------------------------------------------

def redact(text, secret):
    return text.replace(secret, '<token>') if secret else text


KEEP_CLAUDE_VARIABLES = {'CLAUDE_CODE_OAUTH_TOKEN', 'CLAUDE_CODE_USE_BEDROCK', 'CLAUDE_CODE_USE_VERTEX', 'CLAUDE_CODE_USE_FOUNDRY',
                         'CLAUDE_CODE_SKIP_BEDROCK_AUTH', 'CLAUDE_CODE_SKIP_VERTEX_AUTH', 'CLAUDE_CODE_SKIP_FOUNDRY_AUTH'}


def agent_environment():
    """The environment for the agent CLI: this process's, minus what a parent Claude Code session leaves behind (bare mode, SDK
    hooks, session ids), so a run started from inside an agent behaves like one started from a terminal."""
    env = {k: v for k, v in os.environ.items()
           if k in KEEP_CLAUDE_VARIABLES or not re.match(r'(CLAUDE_CODE_|CLAUDE_AGENT_|CLAUDECODE|CLAUDE_PID|CLAUDE_EFFORT|CLAUDE_PREVIEW|AI_AGENT|BAGGAGE)', k)}
    env.update(CLAUDE_CODE_DISABLE_AUTO_MEMORY='1', CLAUDE_CODE_DISABLE_CLAUDE_MDS='1', DISABLE_TELEMETRY='1')
    return env


def stream_process(command, env, cwd, prompt, timeout, secret, raw_out):
    """Runs an agent CLI with the prompt on stdin, saving its stdout lines as they come (token redacted).
    Returns (lines, wall seconds, timed_out, stderr)."""
    started = time.time()
    process = subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               text=True, start_new_session=True)
    timed_out = []

    def kill():
        timed_out.append(True)
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

    timer = threading.Timer(timeout, kill)
    timer.start()
    errors = []
    reader = threading.Thread(target=lambda: errors.append(process.stderr.read()))
    reader.start()
    try:
        process.stdin.write(prompt)
        process.stdin.close()
    except BrokenPipeError:
        pass
    lines = []
    for line in process.stdout:
        line = redact(line.rstrip('\n'), secret)
        if line:
            lines.append(line)
            raw_out.write(line + '\n')
            raw_out.flush()
    process.wait()
    reader.join()
    timer.cancel()
    return lines, time.time() - started, bool(timed_out), redact(''.join(errors), secret)


def run_claude(prompt, model, ikago, work, cwd, timeout, max_turns, raw_out):
    """The Claude Code CLI with only the ikago tools."""
    config = work / 'mcp.json'
    config.write_text(json.dumps({'mcpServers': {'ikago': {'type': 'http', 'url': ikago.endpoint,
                                                             'headers': {'Authorization': f'Bearer {ikago.token}'}}}}))
    config.chmod(0o600)
    command = [CLAUDE, '-p', '--output-format', 'stream-json', '--verbose', '--model', model, '--max-turns', str(max_turns),
               '--mcp-config', str(config), '--strict-mcp-config', '--tools=', '--allowedTools', 'mcp__ikago__*',
               '--setting-sources', 'project', '--disable-slash-commands', '--no-session-persistence']
    return stream_process(command, agent_environment(), cwd, prompt, timeout, ikago.token, raw_out)


# Codex features that give an agent tools other than Ikago's. The person's own config.toml (its MCP servers, plugins, hooks,
# memories) is skipped with --ignore-user-config, so nothing in ~/.codex is read or changed except the login.
CODEX_DISABLED_FEATURES = ['shell_tool', 'unified_exec', 'apps', 'plugins', 'browser_use', 'browser_use_external', 'computer_use',
                           'image_generation', 'view_image', 'multi_agent', 'memories', 'hooks', 'goals', 'shell_snapshot']


def codex_command(model, ikago):
    """The codex exec command line. It holds no secret: the token reaches Codex only through the environment."""
    command = [CODEX, 'exec', '--json', '--ephemeral', '--skip-git-repo-check', '-s', 'read-only', '--ignore-user-config',
               '--ignore-rules', '-c', 'approval_policy="never"', '-c', 'web_search="disabled"',
               '-c', f'mcp_servers.ikago.url="{ikago.endpoint}"', '-c', 'mcp_servers.ikago.bearer_token_env_var="IKAGO_EVAL_TOKEN"',
               '-c', 'mcp_servers.ikago.tool_timeout_sec=180', '-c', 'mcp_servers.ikago.default_tools_approval_mode="approve"', '-c', 'mcp_servers.ikago.startup_timeout_sec=30']
    for feature in CODEX_DISABLED_FEATURES:
        command += ['--disable', feature]
    if model:
        command += ['-m', model]
    return command + ['-']


def run_codex(prompt, model, ikago, work, cwd, timeout, max_turns, raw_out):
    env = {k: v for k, v in os.environ.items() if not re.match(r'(CODEX_SANDBOX|CODEX_THREAD|CODEX_INTERNAL)', k)}
    env['IKAGO_EVAL_TOKEN'] = ikago.token
    return stream_process(codex_command(model, ikago), env, cwd, prompt, timeout, ikago.token, raw_out)


AGENTS = {'claude': run_claude, 'codex': run_codex}


def text_of(content):
    """The text of a tool_result's content, and how many images it held."""
    if isinstance(content, str):
        return len(content), 0, content
    chars = images = 0
    parts = []
    for block in content or []:
        if block.get('type') == 'text':
            chars += len(block.get('text', ''))
            parts.append(block.get('text', ''))
        elif block.get('type') == 'image':
            images += 1
    return chars, images, '\n'.join(parts)


def analyze(lines):
    """Turns one stream-json run into the numbers the benchmark reports."""
    run = {'tool_calls': {}, 'tool_errors': 0, 'error_samples': [], 'result_chars': 0, 'result_chars_by_tool': {}, 'images': 0,
           'turns': None, 'final_text': '', 'result_subtype': None, 'is_error': None, 'permission_denials': 0,
           'input_tokens': 0, 'output_tokens': 0, 'cache_read_tokens': 0, 'cache_creation_tokens': 0,
           'cost_usd': None, 'agent_duration_ms': None, 'tools_available': [], 'ikago_connected': None}
    names = {}
    for line in lines:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        kind = event.get('type')
        if kind == 'system' and event.get('subtype') == 'init':
            run['tools_available'] = event.get('tools', [])
            servers = {s.get('name'): s.get('status') for s in event.get('mcp_servers', [])}
            run['ikago_connected'] = servers.get('ikago') == 'connected'
        elif kind == 'assistant':
            for block in event.get('message', {}).get('content', []):
                if block.get('type') == 'tool_use' and block['id'] not in names:
                    name = block['name'].removeprefix('mcp__ikago__')
                    names[block['id']] = name
                    run['tool_calls'][name] = run['tool_calls'].get(name, 0) + 1
        elif kind == 'user':
            content = event.get('message', {}).get('content', [])
            for block in content if isinstance(content, list) else []:
                if block.get('type') != 'tool_result':
                    continue
                chars, images, text = text_of(block.get('content'))
                name = names.get(block.get('tool_use_id'), '?')
                run['result_chars'] += chars
                run['images'] += images
                run['result_chars_by_tool'][name] = run['result_chars_by_tool'].get(name, 0) + chars
                if block.get('is_error'):
                    run['tool_errors'] += 1
                    if len(run['error_samples']) < 5:
                        run['error_samples'].append(f'{name}: {text[:200]}')
        elif kind == 'result':
            usage = event.get('usage', {})
            run.update(turns=event.get('num_turns'), final_text=event.get('result') or '', result_subtype=event.get('subtype'),
                       is_error=event.get('is_error'), cost_usd=event.get('total_cost_usd'), agent_duration_ms=event.get('duration_ms'),
                       permission_denials=len(event.get('permission_denials') or []),
                       input_tokens=usage.get('input_tokens', 0), output_tokens=usage.get('output_tokens', 0),
                       cache_read_tokens=usage.get('cache_read_input_tokens', 0),
                       cache_creation_tokens=usage.get('cache_creation_input_tokens', 0))
    run['extra_tools'] = [t for t in run['tools_available'] if not t.startswith('mcp__ikago__')]  # should be none
    run['tool_calls_total'] = sum(run['tool_calls'].values())
    run['input_total'] = run['input_tokens'] + run['cache_read_tokens'] + run['cache_creation_tokens']
    return run


def analyze_codex(lines):
    """Turns one `codex exec --json` run into the same numbers analyze() gives for Claude Code. Turns are not reported."""
    run = {'tool_calls': {}, 'other_calls': {}, 'tool_errors': 0, 'error_samples': [], 'result_chars': 0, 'result_chars_by_tool': {},
           'images': 0, 'turns': None, 'final_text': '', 'result_subtype': None, 'is_error': None, 'permission_denials': 0,
           'input_tokens': 0, 'output_tokens': 0, 'cache_read_tokens': 0, 'cache_creation_tokens': 0, 'reasoning_tokens': 0,
           'cost_usd': None, 'agent_duration_ms': None, 'tools_available': [], 'ikago_connected': None, 'events': 0, 'agent_errors': []}
    seen = set()
    for line in lines:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        run['events'] += 1
        kind = event.get('type')
        item = event.get('item') or {}
        if kind == 'item.completed' and item.get('id') not in seen:
            seen.add(item.get('id'))
            itype = item.get('type')
            if itype == 'agent_message':
                run['final_text'] = item.get('text', '')  # the last one is the answer
            elif itype == 'mcp_tool_call':
                name = item.get('tool', '?')
                if item.get('server') != 'ikago':
                    run['other_calls'][f"mcp:{item.get('server')}.{name}"] = run['other_calls'].get(f"mcp:{item.get('server')}.{name}", 0) + 1
                    continue
                run['tool_calls'][name] = run['tool_calls'].get(name, 0) + 1
                result = item.get('result') or {}
                chars = 0
                for block in result.get('content') or []:
                    if block.get('type') == 'text':
                        chars += len(block.get('text', ''))
                    elif block.get('type') == 'image':
                        run['images'] += 1
                run['result_chars'] += chars
                run['result_chars_by_tool'][name] = run['result_chars_by_tool'].get(name, 0) + chars
                failed = item.get('status') == 'failed' or item.get('error') or result.get('isError') or result.get('is_error')
                if failed:
                    run['tool_errors'] += 1
                    if len(run['error_samples']) < 5:
                        text = (item.get('error') or {}).get('message') if isinstance(item.get('error'), dict) else item.get('error')
                        first = next((b.get('text', '') for b in result.get('content') or [] if b.get('type') == 'text'), '')
                        run['error_samples'].append(f'{name}: {(text or first)[:200]}')
            elif itype not in ('reasoning', 'error', None):
                run['other_calls'][itype] = run['other_calls'].get(itype, 0) + 1
            elif itype == 'error':
                run['agent_errors'].append(str(item.get('message', ''))[:200])
        elif kind == 'turn.completed':
            usage = event.get('usage', {})
            cached = usage.get('cached_input_tokens', 0)
            run['input_tokens'] += usage.get('input_tokens', 0) - cached  # Codex counts cached tokens inside input_tokens
            run['cache_read_tokens'] += cached
            run['cache_creation_tokens'] += usage.get('cache_write_input_tokens', 0)
            run['output_tokens'] += usage.get('output_tokens', 0)
            run['reasoning_tokens'] += usage.get('reasoning_output_tokens', 0)
            run['result_subtype'] = 'completed'
        elif kind in ('turn.failed', 'error'):
            run['is_error'] = True
            run['agent_errors'].append(str((event.get('error') or {}).get('message') or event.get('message') or '')[:300])
            run['result_subtype'] = kind
    run['extra_tools'] = sorted(run['other_calls'])  # shell, web search, other MCP servers: should be none
    run['tool_calls_total'] = sum(run['tool_calls'].values())
    run['input_total'] = run['input_tokens'] + run['cache_read_tokens'] + run['cache_creation_tokens']
    run['ikago_connected'] = None if run['tool_calls_total'] else (False if run['is_error'] else None)
    return run


def check(task, run):
    """Success is judged on the last ANSWER: line only."""
    answers = re.findall(r'^\s*\**ANSWER:\**\s*(.*)$', run['final_text'], re.M | re.I)
    run['answer'] = answers[-1].strip() if answers else None
    if run['answer'] is None:
        run['ok'], run['why'] = False, 'no ANSWER line'
        return
    found = [e.lower() in run['answer'].lower() for e in task['expect']]
    run['ok'] = all(found) if task.get('match', 'all') == 'all' else any(found)
    run['why'] = '' if run['ok'] else 'wrong answer'


def run_task(task, rep, args, app, base, work, raw_out):
    started = datetime.now().isoformat(timespec='seconds')
    record = {'task': task['id'], 'rep': rep, 'started': started}
    run_dir = pathlib.Path(tempfile.mkdtemp(prefix='run.', dir=work))
    cwd = run_dir / 'cwd'  # empty: no project instructions get loaded
    cwd.mkdir()
    wait_for_no_copies(app)
    ikago = None
    try:
        ikago = Ikago(app, run_dir, args.timeout + 90)
        prompt = ' '.join([args.preface, task['prompt'].replace('{base}', base)])
        raw_out.write(json.dumps({'type': 'eval_run', 'task': task['id'], 'rep': rep, 'prompt': prompt}) + '\n')
        lines, wall, timed_out, stderr = AGENTS[args.agent](prompt, args.model, ikago, run_dir, cwd, args.timeout, args.max_turns, raw_out)
        record.update((analyze_codex if args.agent == 'codex' else analyze)(lines))
        record['wall_s'] = round(wall, 1)
        record['timed_out'] = timed_out
        if stderr.strip():
            record['stderr'] = stderr.strip()[:500]
        if record['extra_tools']:
            print(f"  warning: the agent also had built-in tools: {', '.join(record['extra_tools'])}", file=sys.stderr)
        if record['ikago_connected'] is False or (args.agent == 'codex' and not record['tool_calls_total']):
            print('  warning: the agent made no ikago tool calls (not connected?)', file=sys.stderr)
        check(task, record)
        if timed_out:
            record['why'] = 'timed out'
        elif record.get('is_error') and not record.get('tool_calls_total'):
            record['why'] = f"agent failed: {(record['final_text'] or ' '.join(record.get('agent_errors', [])))[:120]}"
            if re.search(r'not logged in|/login|invalid api key|log in|sign in|unauthorized', record['why'], re.I):
                record['fatal'] = True
    except Exception as error:  # a harness or app failure is recorded, never silently dropped
        record.update(ok=False, why=f'harness error: {error}', answer=None, wall_s=0)
    finally:
        if ikago:
            ikago.stop()
        shutil.rmtree(run_dir, ignore_errors=True)
    return record


# ---- Reporting -----------------------------------------------------------------------------------------------------

COLUMNS = [('task', 16), ('ok', 5), ('turns', 6), ('calls', 6), ('res chars', 10), ('in tok', 9), ('out tok', 8), ('cost $', 8), ('secs', 6)]


def row(label, ok, turns, calls, chars, tokens_in, tokens_out, cost, secs):
    values = [label, ok, turns, calls, chars, tokens_in, tokens_out, cost, secs]
    return '  '.join(str(v).ljust(w) if i < 2 else str(v).rjust(w) for i, (v, (_, w)) in enumerate(zip(values, COLUMNS)))


def fmt(record):
    cost = record.get('cost_usd')
    return row(record['task'] + (f"#{record['rep']}" if record['rep'] else ''), 'yes' if record['ok'] else 'NO',
               record.get('turns') if record.get('turns') is not None else '-', record.get('tool_calls_total', '-'),
               record.get('result_chars', '-'), record.get('input_total', '-'), record.get('output_tokens', '-'),
               f'{cost:.4f}' if cost is not None else '-', f"{record.get('wall_s', 0):.0f}")


def means(records):
    def mean(key):
        values = [r[key] for r in records if r.get(key) is not None]
        return sum(values) / len(values) if values else None
    return {key: mean(key) for key in ('turns', 'tool_calls_total', 'result_chars', 'input_total', 'output_tokens', 'cost_usd', 'wall_s')}


def table(records):
    header = row(*[name for name, _ in COLUMNS])
    out = [header, '-' * len(header)]
    out += [fmt(r) for r in records]
    out.append('-' * len(header))
    m = means(records)
    ok = sum(1 for r in records if r['ok'])
    show = lambda v, f: '-' if v is None else format(v, f)
    out.append(row('mean', f'{ok}/{len(records)}', show(m['turns'], '.1f'), show(m['tool_calls_total'], '.1f'), show(m['result_chars'], '.0f'),
                   show(m['input_total'], '.0f'), show(m['output_tokens'], '.0f'), show(m['cost_usd'], '.4f'), show(m['wall_s'], '.0f')))
    def total(key, f='d'):
        values = [r[key] for r in records if r.get(key) is not None]
        return format(sum(values), f) if values else '-'
    out.append(row('total', f'{ok}/{len(records)}', total('turns'), total('tool_calls_total'), total('result_chars'), total('input_total'),
                   total('output_tokens'), total('cost_usd', '.4f'), total('wall_s', '.0f')))
    return '\n'.join(out)


def by_task(data):
    grouped = {}
    for r in data['runs']:
        grouped.setdefault(r['task'], []).append(r)
    return grouped


def compare(path_a, path_b):
    """Per-task and total deltas between two saved runs (means per task when a task was repeated), over the tasks both have."""
    a, b = (json.loads(pathlib.Path(p).read_text()) for p in (path_a, path_b))
    print(f"A {a['label']}: {a.get('agent', 'claude')} {a['model']}, build {a.get('build', '?')}\nB {b['label']}: {b.get('agent', 'claude')} {b['model']}, build {b.get('build', '?')}")
    metrics = [('turns', 'turns', '{:.1f}'), ('calls', 'tool_calls_total', '{:.1f}'), ('res chars', 'result_chars', '{:,.0f}'),
               ('in tok', 'input_total', '{:,.0f}'), ('out tok', 'output_tokens', '{:,.0f}'), ('cost $', 'cost_usd', '{:.4f}'), ('secs', 'wall_s', '{:.0f}')]
    ga, gb = by_task(a), by_task(b)
    common = [t for t in ga if t in gb]
    for task in ga.keys() ^ gb.keys():
        print(f"note: {task} is only in {'A' if task in ga else 'B'}, left out")
    width = 26

    def pct(x, y):
        return f'{(y - x) / x * 100:+.0f}%' if x else 'n/a'

    def cell(x, y, fmt):
        if x is None or y is None:
            return '-'.rjust(width)
        return f'{fmt.format(x)} > {fmt.format(y)} {pct(x, y)}'.rjust(width)

    def rate(rs):
        return sum(1 for r in rs if r['ok']) / len(rs)

    header = 'task'.ljust(16) + 'ok'.rjust(12) + ''.join(name.rjust(width) for name, _, _ in metrics)
    print(header + '\n' + '-' * len(header))
    sums = {key: [0, 0] for _, key, _ in metrics}
    for task in common:
        ma, mb = means(ga[task]), means(gb[task])
        line = task.ljust(16) + f'{rate(ga[task]):.0%} > {rate(gb[task]):.0%}'.rjust(12)
        for _, key, fmt in metrics:
            line += cell(ma[key], mb[key], fmt)
            if ma[key] is not None and mb[key] is not None:
                sums[key][0] += ma[key]
                sums[key][1] += mb[key]
        print(line)
    print('-' * len(header))
    ra = [r for t in common for r in ga[t]]
    rb = [r for t in common for r in gb[t]]
    print('total (of means)'.ljust(16) + f'{rate(ra):.0%} > {rate(rb):.0%}'.rjust(12) + ''.join(cell(*sums[key], fmt) if any(sums[key]) else '-'.rjust(width) for _, key, fmt in metrics))


# ---- Main ----------------------------------------------------------------------------------------------------------

def build_description(app):
    parts = []
    try:
        plist = subprocess.run(['/usr/libexec/PlistBuddy', '-c', 'Print :CFBundleShortVersionString', str(app / 'Contents' / 'Info.plist')],
                               capture_output=True, text=True).stdout.strip()
        parts.append(plist)
    except OSError:
        pass
    git = lambda *a: subprocess.run(['git', '-C', str(ROOT), *a], capture_output=True, text=True).stdout.strip()
    parts.append(git('rev-parse', '--short', 'HEAD') + ('+dirty' if git('status', '--porcelain') else ''))
    mtime = datetime.fromtimestamp((app / 'Contents' / 'MacOS' / 'Ikago').stat().st_mtime).isoformat(timespec='minutes')
    return ' '.join(p for p in parts if p) + f' (binary built {mtime})'


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--agent', choices=sorted(AGENTS), default='codex', help='the agent CLI that drives the tools')
    parser.add_argument('--model', default=None, help='default: sonnet for claude, the CLI default for codex')
    parser.add_argument('--tasks', default='all', help='comma list of ids, or all, fixtures, live')
    parser.add_argument('--repeat', type=int, default=1)
    parser.add_argument('--label', default='run')
    parser.add_argument('--app', default=str(ROOT / 'build' / 'debug' / 'Ikago.app'))
    parser.add_argument('--timeout', type=int, default=600, help='seconds per run')
    parser.add_argument('--max-turns', type=int, default=40)
    parser.add_argument('--compare', nargs=2, metavar=('A', 'B'))
    args = parser.parse_args()
    if args.agent == 'claude' and not args.model:
        args.model = 'sonnet'
    if args.compare:
        return compare(*args.compare)

    spec = json.loads(TASKS_FILE.read_text())
    args.preface = spec['preface']
    tasks = spec['tasks']
    if args.tasks in ('fixtures', 'live'):
        tasks = [t for t in tasks if t['group'] == args.tasks[:-1] or t['group'] == args.tasks]
    elif args.tasks != 'all':
        wanted = args.tasks.split(',')
        unknown = set(wanted) - {t['id'] for t in tasks}
        if unknown:
            raise SystemExit(f'Unknown tasks: {", ".join(sorted(unknown))}')
        tasks = [next(t for t in tasks if t['id'] == w) for w in wanted]
    app = pathlib.Path(args.app).resolve()
    if not (app / 'Contents' / 'MacOS' / 'Ikago').exists():
        raise SystemExit(f'No app at {app}: build it with python3 scripts/build.py --flavor debug')
    binary = CODEX if args.agent == 'codex' else CLAUDE
    if not pathlib.Path(binary).exists():
        raise SystemExit(f'No {args.agent} CLI at {binary} (set {args.agent.upper()}_BIN)')

    OUT.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S')
    json_path, raw_path = OUT / f'{args.label}-{stamp}.json', OUT / f'{args.label}-{stamp}.jsonl'
    work = pathlib.Path(tempfile.mkdtemp(prefix='ikago-agent-eval.'))
    server, base = start_fixture_server(work)
    version = subprocess.run([binary, '--version'], capture_output=True, text=True).stdout.strip()
    data = {'label': args.label, 'agent': args.agent, 'model': args.model or 'default', 'created': datetime.now().isoformat(timespec='seconds'), 'build': build_description(app),
            'app': str(app), 'agent_version': version, 'repeat': args.repeat, 'max_turns': args.max_turns, 'runs': []}
    records = []
    try:
        with raw_path.open('w') as raw_out:
            for task in tasks:
                for rep in range(args.repeat):
                    label = task['id'] + (f'#{rep + 1}' if args.repeat > 1 else '')
                    print(f'running {label} ...', file=sys.stderr, flush=True)
                    record = run_task(task, rep + 1 if args.repeat > 1 else 0, args, app, base, work, raw_out)
                    records.append(record)
                    data['runs'] = records
                    json_path.write_text(json.dumps(data, indent=2))
                    print('  ' + fmt(record) + ('' if record['ok'] else f"   [{record.get('why')}]"), file=sys.stderr, flush=True)
                    if record.get('fatal'):
                        raise SystemExit(f"Stopping: {record['why']} (log in to the agent CLI, then run again)")
    finally:
        server.terminate()
        shutil.rmtree(work, ignore_errors=True)
    print()
    print(f'{args.label}: {args.agent} {args.model or "default model"}, build {data["build"]}')
    print(table(records))
    print(f'\nsaved {json_path}\ntranscripts {raw_path}')


if __name__ == '__main__':
    main()
