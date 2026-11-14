import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[4]


@unittest.skipIf(os.name == "nt", "Bootstrap POSIX: ejecutar en Linux/WSL/CI")
class LocalDatabaseBootstrapTests(unittest.TestCase):
    def run_bootstrap(self, fail_migration=''):
        with tempfile.TemporaryDirectory(prefix='tienda-bootstrap-probe-') as directory:
            root = Path(directory)
            (root / 'test/db-tests').mkdir(parents=True)
            (root / 'database/schema').mkdir(parents=True)
            (root / 'database/migrations').mkdir(parents=True)
            script = root / 'test/localserver.sh'
            script.write_bytes((ROOT / 'test/localserver.sh').read_bytes())
            (root / 'database/schema/tienda_bolsillo_backup.dump').write_bytes(b'fixture')
            (root / 'test/db-tests/create_test_users.sql').write_text('SELECT 1;')
            for name in ['035_add_representante_to_clientes.sql', '036_add_roles_administrativos.sql', '037_fixture.sql']:
                (root / 'database/migrations' / name).write_text('SELECT 1;')
            binary = root / 'bin'
            binary.mkdir()
            dispatcher = binary / 'dispatch'
            dispatcher.write_text('#!' + sys.executable + '\n' + '''
import json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
if name == 'docker':
    sys.exit(1 if any('registry.gitlab.com' in a for a in args) else 0)
if name == 'psql':
    if '-c' in args:
        query = args[args.index('-c') + 1]
        if 'to_regclass' in query:
            print('usuarios_roles')
    if '-f' in args:
        filename = pathlib.Path(args[args.index('-f') + 1]).name
        with open(os.environ['PROBE_LOG'], 'a') as out:
            out.write(json.dumps(filename) + '\\n')
        if filename == os.environ.get('FAIL_MIGRATION'):
            sys.exit(1)
sys.exit(0)
''')
            dispatcher.chmod(0o755)
            for name in ['docker', 'psql', 'pg_restore', 'pg_isready']:
                (binary / name).symlink_to(dispatcher)
            log = root / 'calls.jsonl'
            env = {**os.environ, 'PATH': str(binary) + os.pathsep + os.environ['PATH'],
                   'PROBE_LOG': str(log), 'FAIL_MIGRATION': fail_migration}
            process = subprocess.Popen(['/bin/sh', str(script)], env=env,
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                       start_new_session=True)
            calls = []
            try:
                for _ in range(150):
                    if log.exists():
                        calls = [json.loads(line) for line in log.read_text().splitlines()]
                    if process.poll() is not None or 'create_test_users.sql' in calls:
                        break
                    time.sleep(0.02)
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGTERM)
                process.communicate(timeout=5)
            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.communicate()
            return process.returncode, calls

    def test_snapshot_reconciles_customer_columns_and_staff_roles_before_new_migrations(self):
        code, calls = self.run_bootstrap()
        self.assertEqual(code, 0)
        self.assertEqual(calls, [
            '035_add_representante_to_clientes.sql',
            '036_add_roles_administrativos.sql', '037_fixture.sql', 'create_test_users.sql',
        ])

    def test_staff_role_reconciliation_failure_aborts_before_later_migrations(self):
        code, calls = self.run_bootstrap('036_add_roles_administrativos.sql')
        self.assertEqual(code, 1)
        self.assertNotIn('037_fixture.sql', calls)


if __name__ == '__main__':
    unittest.main()
