"""Run: PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s sketchybar/tests -v"""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

PLUGIN = Path(__file__).resolve().parents[1] / 'plugins/codex_usage.sh'
spec = importlib.util.spec_from_file_location('codex_usage', PLUGIN.with_suffix('.py'))
usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(usage)


def quota(used=2, minutes=10080):
    return {'rateLimits': {'primary': {
        'usedPercent': used, 'windowDurationMins': minutes}, 'secondary': None}}


class CodexUsageTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='codex usage ')
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        bin_dir = self.home / 'bin'
        bin_dir.mkdir()
        self.env = dict(os.environ, HOME=str(self.home), NAME='codex_usage',
                        XDG_CACHE_HOME=str(self.home / '.cache'),
                        PATH=f'{bin_dir}:{os.environ["PATH"]}',
                        TEST_QUOTA=json.dumps(quota()), TEST_MODE='success',
                        TEST_CALLS=str(self.home / 'calls'))
        stub = bin_dir / 'sketchybar'
        stub.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
        stub.chmod(0o755)
        codex = bin_dir / 'codex'
        codex.write_text('''#!/usr/bin/env python3
import json, os, sys, time
refreshed = False
for line in sys.stdin:
    request = json.loads(line)
    method = request['method']
    with open(os.environ['TEST_CALLS'], 'a') as log:
        log.write(method + '\\n')
    if 'id' not in request:
        continue
    mode = os.environ['TEST_MODE']
    if mode == 'timeout':
        time.sleep(10)
    if mode == 'exit':
        sys.exit(1)
    reply = {'id': request['id'], 'result': {}}
    if method == 'account/read':
        assert request['params']['refreshToken'] is True
        refreshed = True
    if method == 'account/rateLimits/read':
        if mode == 'error' or (mode == 'refresh' and not refreshed):
            reply = {'id': request['id'], 'error': {'code': -32603}}
        else:
            reply['result'] = json.loads(os.environ['TEST_QUOTA'])
    # Interleave a notification with the reply to test buffered protocol reads.
    print(json.dumps({'method': 'account/updated'}) + '\\n' + json.dumps(reply), flush=True)
''')
        codex.chmod(0o755)

    def output(self, mode='success', result=None):
        self.env['TEST_MODE'] = mode
        if result is not None:
            self.env['TEST_QUOTA'] = json.dumps(result)
        return subprocess.run(['zsh', str(PLUGIN)], env=self.env,
                              capture_output=True, text=True, check=True, timeout=5).stdout

    def test_live_remaining_weekly(self):
        output = self.output()
        self.assertIn('label=98% wk', output)
        self.assertIn(f'label.color={usage.GREEN}', output)

    def test_low_remaining_is_red(self):
        output = self.output(result=quota(98))
        self.assertIn('label=2% wk', output)
        self.assertIn(f'label.color={usage.RED}', output)

    def test_authentication_refresh_retry(self):
        self.assertIn('label=98% wk', self.output(mode='refresh'))
        calls = (self.home / 'calls').read_text().splitlines()
        self.assertEqual(calls.count('account/read'), 1)
        self.assertEqual(calls.count('account/rateLimits/read'), 2)

    def test_failed_refresh_is_stale(self):
        self.assertIn('label=stale', self.output(mode='error'))

    def test_process_failure_is_stale(self):
        self.assertIn('label=stale', self.output(mode='exit'))

    def test_missing_quota_is_stale(self):
        self.assertIn('label=stale', self.output(result={'rateLimits': {}}))

    def test_codex_bucket_not_other_model(self):
        result = quota(90)
        result['rateLimitsByLimitId'] = {'codex': quota(2)['rateLimits'],
                                       'other': quota(99)['rateLimits']}
        self.assertIn('label=98% wk', self.output(result=result))

    def test_multiple_windows(self):
        result = quota(10, 300)
        result['rateLimits']['secondary'] = quota(2)['rateLimits']['primary']
        self.assertIn('label=90% 5h · 98% wk', self.output(result=result))

    def test_timeout_cleans_up_process(self):
        self.env['TEST_MODE'] = 'timeout'
        with patch.dict(os.environ, self.env):
            with usage.CodexAccount(timeout=0.1) as account:
                with self.assertRaises(TimeoutError):
                    account.request('initialize')
            self.assertIsNotNone(account.process.poll())

    def test_refresh_interval(self):
        config = (PLUGIN.parents[1] / 'sketchybarrc-laptop').read_text()
        block = config.split('--set codex_usage', 1)[1].split('--subscribe', 1)[0]
        self.assertIn('update_freq=300', block)
