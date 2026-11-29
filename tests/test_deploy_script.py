"""Pruebas Linux del despliegue con Docker/Git simulados, sin sudo ni red."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


@unittest.skipUnless(os.name == 'posix' and shutil.which('bash'), 'Necesita Bash en Linux')
class DeployScriptTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.app = self.root / 'app'
        self.state = self.root / 'state'
        self.bin = self.root / 'bin'
        for path in (self.app / 'config', self.app / 'releases', self.app / 'repo/.git', self.state, self.bin):
            path.mkdir(parents=True, exist_ok=True)
        (self.app / 'config/backend.env').write_text('MONGODB_URI=unused\n')
        self.old, self.previous, self.new, self.extra = [letter * 40 for letter in 'abce']
        for revision in (self.old, self.previous, self.new, self.extra):
            release = self.app / 'releases' / revision
            release.mkdir()
            (release / 'compose.yaml').write_text('services: {}\n')
        (self.app / 'releases/keep-this-directory').mkdir()
        (self.state / 'revisions').write_text(f'{self.old}\n{self.previous}\n')
        self.log = self.root / 'docker.jsonl'
        original = (Path(__file__).resolve().parents[1] / 'deploy/contabo/deploy.sh').read_text()
        # Ejecutar la misma lógica en un sandbox temporal sin exigir root.
        original = original.replace('[[ $EUID -eq 0 && $# -eq 1 ]]', '[[ $# -eq 1 ]]')
        original = original.replace('readonly app=/home/fernando/apps/almacenVilagro', f'readonly app={self.app}')
        original = original.replace('readonly state=/var/lib/almacen-deploy', f'readonly state={self.state}')
        original = original.replace('export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
                                    f'export PATH={self.bin}:/usr/local/bin:/usr/bin:/bin')
        self.script = self.root / 'deploy.sh'
        self.script.write_text(original)
        docker = self.bin / 'docker'
        docker.write_text('''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ['COMMAND_LOG'], 'a') as log:
    log.write(json.dumps({'args': args, 'revision': os.environ.get('IMAGE_TAG')}) + '\\n')
if args[:2] == ['image', 'inspect'] and os.environ.get('NO_IMAGE') == '1':
    sys.exit(1)
if args[:2] == ['buildx', 'build'] and os.environ.get('BUILD_FAIL') == '1':
    sys.exit(1)
if args[0] == 'compose' and 'up' in args and os.environ.get('IMAGE_TAG') == os.environ.get('FAIL_REVISION'):
    sys.exit(1)
if args[:2] == ['image', 'ls']:
    for letter in 'abce': print('almacen-backend:' + letter * 40)
    print('tesistool-backend:important')
''')
        git = self.bin / 'git'
        git.write_text('''#!/usr/bin/env python3
import os, sys
if 'get-url' in sys.argv: print('https://github.com/joferdev2022/almacenBack.git')
if 'rev-parse' in sys.argv: print(os.environ['LATEST_SHA'])
''')
        for executable in (docker, git):
            executable.chmod(0o755)

    def run_deploy(self, argument=None, **variables):
        env = dict(os.environ, COMMAND_LOG=str(self.log), LATEST_SHA=self.new, **variables)
        result = subprocess.run(['bash', str(self.script), argument or self.new], env=env,
                                text=True, capture_output=True, timeout=15)
        commands = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, commands

    def revisions(self):
        return (self.state / 'revisions').read_text().splitlines()

    def test_healthy_release_keeps_current_and_previous_only(self):
        result, commands = self.run_deploy(NO_IMAGE='1')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.revisions(), [self.new, self.old])
        build = next(i for i, entry in enumerate(commands) if entry['args'][:2] == ['buildx', 'build'])
        up = next(i for i, entry in enumerate(commands) if 'up' in entry['args'])
        self.assertLess(build, up)
        removed = [entry['args'][2] for entry in commands if entry['args'][:2] == ['image', 'rm']]
        self.assertEqual(set(removed), {'almacen-backend:' + self.previous, 'almacen-backend:' + self.extra})
        self.assertTrue((self.app / 'releases' / self.new).exists())
        self.assertTrue((self.app / 'releases' / self.old).exists())
        self.assertTrue((self.app / 'releases/keep-this-directory').exists())
        self.assertFalse((self.app / 'releases' / self.previous).exists())
        self.assertFalse((self.app / 'releases' / self.extra).exists())
        self.assertFalse(any('system' in entry['args'] or 'volume' in entry['args'] for entry in commands))
        prune = next(entry['args'] for entry in commands if entry['args'][:2] == ['buildx', 'prune'])
        self.assertIn('almacen-builder', prune)

    def test_unhealthy_release_restores_old_without_cleaning_it(self):
        result, commands = self.run_deploy(FAIL_REVISION=self.new)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.revisions(), [self.old, self.previous])
        attempts = [entry['revision'] for entry in commands if 'up' in entry['args']]
        self.assertEqual(attempts, [self.new, self.old])
        self.assertFalse(any('prune' in entry['args'] for entry in commands))

    def test_build_failure_does_not_replace_current_container(self):
        result, commands = self.run_deploy(NO_IMAGE='1', BUILD_FAIL='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.revisions(), [self.old, self.previous])
        self.assertFalse(any('up' in entry['args'] for entry in commands))

    def test_rollback_swaps_current_and_previous(self):
        result, commands = self.run_deploy('--rollback')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.revisions(), [self.previous, self.old])
        self.assertEqual([entry['revision'] for entry in commands if 'up' in entry['args']], [self.previous])

    def test_stale_commit_does_not_deploy(self):
        result, commands = self.run_deploy('d' * 40)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(commands, [])
        self.assertEqual(self.revisions(), [self.old, self.previous])
