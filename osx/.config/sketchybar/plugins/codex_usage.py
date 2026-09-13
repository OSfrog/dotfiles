#!/usr/bin/env python3
"""Live remaining quota via Codex's app-server protocol; no session-log fallback."""
import fcntl
import json
import math
import os
from pathlib import Path
import selectors
import subprocess
import time

GREEN = '0xffa6da95'
YELLOW = '0xffeed49f'
RED = '0xffed8796'
MUTED = '0xff939ab7'


class CodexAccount:
    def __init__(self, timeout=25):
        self.timeout = timeout

    def __enter__(self):
        self.process = subprocess.Popen(
            ['codex', 'app-server'], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.selector = selectors.DefaultSelector()
        self.selector.register(self.process.stdout, selectors.EVENT_READ)
        self.buffer = b''
        self.request_id = 0
        self.deadline = time.monotonic() + self.timeout
        return self

    def send(self, message):
        self.process.stdin.write(json.dumps(message).encode() + b'\n')
        self.process.stdin.flush()

    def request(self, method, params=None):
        self.request_id += 1
        self.send({'id': self.request_id, 'method': method, 'params': params})
        while True:
            remaining = self.deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError('Codex usage timed out')
            if b'\n' not in self.buffer:
                if not self.selector.select(remaining):
                    raise TimeoutError('Codex usage timed out')
                chunk = os.read(self.process.stdout.fileno(), 65536)
                if not chunk:
                    raise RuntimeError('Codex exited before responding')
                self.buffer += chunk
                continue
            line, self.buffer = self.buffer.split(b'\n', 1)
            message = json.loads(line)
            if message.get('id') != self.request_id:
                continue
            if 'error' in message:
                # Do not log server errors: they may contain account information.
                raise RuntimeError('Codex account request failed')
            return message['result']

    def __exit__(self, *_):
        self.selector.close()
        self.process.terminate()
        try:
            self.process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.process.stdin.close()
        self.process.stdout.close()


def fetch_usage(timeout=25):
    with CodexAccount(timeout) as account:
        account.request('initialize', {
            'clientInfo': {'name': 'sketchybar_usage', 'version': '1.0.0'}})
        account.send({'method': 'initialized'})
        try:
            return account.request('account/rateLimits/read')
        except RuntimeError:
            # Let Codex refresh and persist its own credentials; retry only once.
            account.request('account/read', {'refreshToken': True})
            return account.request('account/rateLimits/read')


def format_usage(result):
    buckets = result.get('rateLimitsByLimitId')
    limits = (buckets.get('codex') if buckets else result.get('rateLimits'))
    if not isinstance(limits, dict):
        raise ValueError('No Codex quota')
    labels, usage = [], []
    for key in ('primary', 'secondary'):
        window = limits.get(key)
        if not window:
            continue
        used = window.get('usedPercent')
        if type(used) not in (int, float) or not math.isfinite(used):
            raise ValueError('Invalid quota')
        remaining = round(100 - max(0, min(100, used)))
        minutes = window.get('windowDurationMins')
        if minutes == 10080:
            label = f'{remaining}% wk'
        elif isinstance(minutes, int) and minutes > 0:
            duration = f'{minutes // 60}h' if minutes % 60 == 0 else f'{minutes}m'
            label = f'{remaining}% {duration}'
        else:
            label = f'{remaining}% left'
        labels.append(label)
        usage.append(used)
    if not labels:
        raise ValueError('No usage windows')
    color = RED if max(usage) >= 90 else YELLOW if max(usage) >= 70 else GREEN
    return ' · '.join(labels), color


def main():
    # Prevent timer/click/wake requests from racing token refresh or bar updates.
    state = Path(os.environ.get('XDG_CACHE_HOME', str(Path.home() / '.cache'))) / 'sketchybar'
    state.mkdir(parents=True, exist_ok=True)
    with (state / 'codex-usage.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        try:
            label, color = format_usage(fetch_usage())
        except (OSError, RuntimeError, TimeoutError, ValueError, KeyError, TypeError):
            label, color = 'stale', MUTED
        subprocess.run(['sketchybar', '--set', os.environ.get('NAME', 'codex_usage'),
                        f'label={label}', f'label.color={color}'], check=True)


if __name__ == '__main__':
    main()
