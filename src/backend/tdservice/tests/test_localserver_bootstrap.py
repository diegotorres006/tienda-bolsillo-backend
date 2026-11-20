import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[4]
BASELINE = 'esquema-base-antes-de-037.sql'
PREFIX = {
    34: '034_extend_detalles_oferta_nombre_producto.sql',
    35: '035_add_representante_to_clientes.sql',
    36: '036_add_roles_administrativos.sql',
}
SEEDS = (
    '001_populate_ecuador_locations.sql', '002_populate_banks_table.sql',
    '003_populate_sector_and_category_tables.sql', '004_parametros_sistema.sql',
    '005_activar_categorias_productos.sql',
)


def migration_fixture_names(latest=126, omit=None):
    return sorted([PREFIX.get(n, f'{n:03}_fixture.sql') for n in range(34, latest + 1) if n != omit]
                  + ['112_segunda.sql'])


@unittest.skipIf(os.name == "nt", "Bootstrap POSIX: ejecutar en Linux/WSL/CI")
class LocalDatabaseBootstrapTests(unittest.TestCase):
    def run_bootstrap(self, fail_migration='', *, fail_restore=False, name_conflict=False,
                      endpoint='unix:///fixture/docker.sock', omit=None, missing_baseline=False,
                      legacy=False):
        with tempfile.TemporaryDirectory(prefix='tienda-bootstrap-probe-') as directory:
            root = Path(directory)
            (root / 'test/db-tests').mkdir(parents=True)
            (root / 'database/schema').mkdir(parents=True)
            (root / 'database/migrations').mkdir(parents=True)
            (root / 'database/seeders').mkdir(parents=True)
            script = root / 'test/localserver.sh'
            script.write_bytes((ROOT / 'test/localserver.sh').read_bytes())
            archive = root / 'database/schema/tienda_bolsillo_backup.dump'
            if legacy or missing_baseline:
                archive.write_bytes(b'fixture')
            if not missing_baseline:
                (root / 'database/schema' / BASELINE).write_text(
                    f'-- {BASELINE}\nCREATE TABLE fixture (id integer);\n')
            (root / 'test/db-tests/create_test_users.sql').write_text('-- create_test_users.sql\nSELECT 1;')
            for name in migration_fixture_names(omit=omit):
                (root / 'database/migrations' / name).write_text(f'-- {name}\nSELECT 1;')
            (root / 'database/seeders/001_populate_ecuador_locations.sql').write_text(
                '-- 001_populate_ecuador_locations.sql\nSELECT 1;')
            (root / 'database/seeders/003_populate_sector_and_category_tables.sql').write_text(
                '-- categorias.sql\nSELECT 1;\nINSERT INTO\n    proveedor_categoria (id) VALUES (1);\n')
            for name in ['002_populate_banks_table.sql', '004_parametros_sistema.sql',
                         '005_activar_categorias_productos.sql']:
                (root / 'database/seeders' / name).write_text(f'-- {name}\nSELECT 1;')
            binary = root / 'bin'
            binary.mkdir()
            dispatcher = binary / 'dispatch'
            dispatcher.write_text('#!' + sys.executable + '\n' + '''
import json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
def record(kind, values):
    with open(os.environ['PROBE_LOG'], 'a') as out:
        out.write(json.dumps([kind, values]) + '\\n')
if name == 'docker':
    if args[:1] == ['--host']:
        args = args[2:]
    # Solo se registran opciones no sensibles del doble.
    record('docker', [a if not a.startswith('POSTGRES_PASSWORD=') else 'POSTGRES_PASSWORD=[fixture]' for a in args])
    if args[:2] == ['context', 'inspect']:
        print(os.environ['PROBE_ENDPOINT'])
        sys.exit(0)
    if args[:2] == ['network', 'create']:
        print('fixture-network-id')
        sys.exit(0)
    if args[:1] == ['exec']:
        name, *args = args[3 if args[1] == '-i' else 2:]
    elif any('registry.gitlab.com' in a for a in args):
        record('orchestrator', [])
        sys.exit(1)
    elif args[:1] == ['create']:
        if os.environ.get('NAME_CONFLICT'):
            sys.exit(1)
        print('fixture-db-id')
        sys.exit(0)
    else:
        sys.exit(0)
if name == 'pg_restore':
    record('restore', args)
    sys.exit(1 if os.environ.get('FAIL_RESTORE') else 0)
if name == 'psql':
    if '-c' in args:
        query = args[args.index('-c') + 1]
        if 'to_regclass' in query:
            print('usuarios_roles')
        if 'DELETE FROM bancos' in query:
            if 'IF EXISTS(SELECT 1 FROM cuentas)' not in query:
                sys.exit(1)
            record('sql', 'catalogo-bancos-vacio')
    if '-f' in args:
        file = args[args.index('-f') + 1]
        if file == '-':
            sql = sys.stdin.read()
            filename = sql.splitlines()[0].removeprefix('-- ')
            if 'proveedor_categoria' in sql:
                sys.exit(1)
        else:
            filename = pathlib.Path(file).name
        if filename == 'esquema-base-antes-de-037.sql':
            record('baseline', args)
            sys.exit(1 if os.environ.get('FAIL_RESTORE') else 0)
        record('sql', filename)
        if filename == os.environ.get('FAIL_MIGRATION'):
            sys.exit(1)
sys.exit(0)
''')
            dispatcher.chmod(0o755)
            for name in ['docker', 'psql', 'pg_restore', 'pg_isready']:
                (binary / name).symlink_to(dispatcher)
            log = root / 'calls.jsonl'
            env = {**os.environ, 'PATH': str(binary) + os.pathsep + os.environ['PATH'],
                   'PROBE_LOG': str(log), 'FAIL_MIGRATION': fail_migration,
                   'FAIL_RESTORE': '1' if fail_restore else '', 'NAME_CONFLICT': '1' if name_conflict else '',
                   'PROBE_ENDPOINT': endpoint}
            for var in ('DOCKER_CONTEXT', 'DOCKER_HOST', 'TB_TEST_DUMP'):
                env.pop(var, None)
            if legacy:
                env['TB_TEST_DUMP'] = str(archive)
            process = subprocess.Popen(['/bin/sh', str(script)], env=env,
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                       start_new_session=True)
            calls = []
            try:
                deadline = time.monotonic() + 20
                while time.monotonic() < deadline:
                    if log.exists():
                        calls = [json.loads(line) for line in log.read_text().splitlines()]
                    if process.poll() is not None or ['orchestrator', []] in calls:
                        break
                    time.sleep(0.02)
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGTERM)
                process.communicate(timeout=5)
            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.communicate()
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            return process.returncode, calls

    def test_snapshot_reconciles_customer_columns_and_staff_roles_before_new_migrations(self):
        code, calls = self.run_bootstrap()
        self.assertEqual(code, 0)
        migrations = migration_fixture_names()
        at_069 = migrations.index('069_fixture.sql')
        self.assertEqual([args for kind, args in calls if kind == 'sql'], [
            *migrations[:at_069], '001_populate_ecuador_locations.sql', *migrations[at_069:],
            'catalogo-bancos-vacio', '002_populate_banks_table.sql', 'categorias.sql',
            '004_parametros_sistema.sql', '005_activar_categorias_productos.sql', 'create_test_users.sql',
        ])
        [baseline] = [args for kind, args in calls if kind == 'baseline']
        self.assertLessEqual({'-X', '--single-transaction', 'ON_ERROR_STOP=1'}, set(baseline))
        self.assertNotIn('restore', [kind for kind, _ in calls])
        self.assertLess([kind for kind, _ in calls].index('baseline'), [kind for kind, _ in calls].index('sql'))
        [create] = [args for kind, args in calls if kind == 'docker' and args[0] == 'create' and args[-1] == 'postgres:17']
        self.assertIn('127.0.0.1:5432:5432', create)
        self.assertIn('--pull=never', create)
        removes = [args[-1] for kind, args in calls if kind == 'docker' and args[0] == 'rm']
        self.assertEqual(removes, ['fixture-db-id'])

    def test_staff_role_reconciliation_failure_aborts_before_later_migrations(self):
        code, calls = self.run_bootstrap('036_add_roles_administrativos.sql')
        self.assertEqual(code, 1)
        self.assertNotIn(['sql', '037_fixture.sql'], calls)

    def test_restore_failure_aborts_without_applying_sql(self):
        code, calls = self.run_bootstrap(fail_restore=True)
        self.assertEqual(code, 1)
        self.assertIn('baseline', [kind for kind, _ in calls])
        self.assertNotIn('sql', [kind for kind, _ in calls])

    def test_missing_baseline_does_not_fall_back_to_the_old_dump(self):
        code, calls = self.run_bootstrap(missing_baseline=True)
        self.assertEqual(code, 1)
        self.assertEqual(calls, [])

    def test_explicit_legacy_override_still_restores_only_the_schema(self):
        code, calls = self.run_bootstrap(missing_baseline=True, legacy=True, fail_restore=True)
        self.assertEqual(code, 1)
        [restore] = [args for kind, args in calls if kind == 'restore']
        self.assertLessEqual({'--schema-only', '--single-transaction', '--exit-on-error'}, set(restore))
        self.assertNotIn('baseline', [kind for kind, _ in calls])
        self.assertNotIn('sql', [kind for kind, _ in calls])

    def test_existing_container_is_not_removed(self):
        code, calls = self.run_bootstrap(name_conflict=True)
        self.assertEqual(code, 1)
        self.assertTrue(any(kind == 'docker' and args[0] == 'create' for kind, args in calls))
        self.assertFalse(any(kind == 'docker' and args[0] == 'rm' for kind, args in calls))

    def test_nonlocal_docker_is_rejected_before_running_any_container(self):
        code, calls = self.run_bootstrap(endpoint='ssh://fixture.invalid')
        self.assertEqual(code, 1)
        self.assertEqual([args[:2] for kind, args in calls if kind == 'docker'], [['context', 'inspect']])

    def test_incomplete_migration_plan_does_not_contact_docker(self):
        for missing in (125, 126):
            with self.subTest(missing=missing):
                code, calls = self.run_bootstrap(omit=missing)
                self.assertEqual(code, 1)
                self.assertEqual(calls, [])


@unittest.skipUnless(shutil.which('pwsh'), 'La validación estática del arranque requiere PowerShell')
class WindowsDatabaseBootstrapTests(unittest.TestCase):
    def validate_plan(self, omit=None, latest=126, missing_baseline=False):
        with tempfile.TemporaryDirectory(prefix='tienda-bootstrap-ps-') as temp:
            root = Path(temp)
            script = root / 'Levantar-Base-Pruebas.ps1'
            shutil.copyfile(ROOT / script.name, script)
            for folder in ('database/migrations', 'database/schema', 'database/seeders', 'test/db-tests'):
                (root / folder).mkdir(parents=True)
            if missing_baseline:
                (root / 'database/schema/tienda_bolsillo_backup.dump').touch()
            else:
                (root / 'database/schema' / BASELINE).write_text('CREATE TABLE fixture (id integer);')
            (root / 'test/db-tests/create_test_users.sql').touch()
            for name in SEEDS:
                if name.startswith('003_'):
                    (root / 'database/seeders' / name).write_text(
                        'INSERT INTO proveedor_categoria VALUES (1, 1);', encoding='utf8')
                else:
                    (root / 'database/seeders' / name).touch()
            for name in migration_fixture_names(latest, omit):
                (root / 'database/migrations' / name).touch()
            return subprocess.run(
                ['pwsh', '-NoProfile', '-NonInteractive', '-File', str(script), '-ValidateOnly'],
                capture_output=True, text=True, encoding='utf8', timeout=15)

    def test_plan_includes_current_and_later_migrations_and_retains_duplicate_prefixes(self):
        for latest in (126, 127):
            with self.subTest(latest=latest):
                result = self.validate_plan(latest=latest)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f'034-{latest} disponibles ({latest - 32} archivos)', result.stdout)

    def test_plan_requires_history_otp_and_reminder_threshold(self):
        for missing in (125, 126):
            with self.subTest(missing=missing):
                result = self.validate_plan(omit=missing)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f'Falta la migracion {missing}', result.stderr)

    def test_validate_only_requires_the_plain_baseline_not_the_old_dump(self):
        result = self.validate_plan(missing_baseline=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(BASELINE, result.stderr)

    def stop_with_mock_docker(self, host, context='', context_endpoint=''):
        with tempfile.TemporaryDirectory(prefix='tienda-bootstrap-docker-') as temp:
            root = Path(temp)
            script = root / 'Levantar-Base-Pruebas.ps1'
            harness = root / 'stop-fixture.ps1'
            log = root / 'docker.jsonl'
            shutil.copyfile(ROOT / script.name, script)
            harness.write_text(r'''
param([string]$ScriptPath)
function docker {
    $record = @{ arguments = @($args); context = $env:DOCKER_CONTEXT; host = $env:DOCKER_HOST }
    $record | ConvertTo-Json -Depth 3 -Compress | Add-Content -LiteralPath $env:FIXTURE_LOG
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'context' -and $args[1] -eq 'inspect') { $env:FIXTURE_ENDPOINT }
}
try {
    & $ScriptPath -Stop
    $code = $LASTEXITCODE
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    $code = 1
}
Write-Output "context=$env:DOCKER_CONTEXT host=$env:DOCKER_HOST"
exit $code
''', encoding='utf8')
            env = {**os.environ, 'DOCKER_HOST': host, 'DOCKER_CONTEXT': context,
                   'FIXTURE_LOG': str(log), 'FIXTURE_ENDPOINT': context_endpoint}
            result = subprocess.run(
                ['pwsh', '-NoProfile', '-NonInteractive', '-File', str(harness), '-ScriptPath', str(script)],
                capture_output=True, text=True, encoding='utf8', timeout=15, env=env)
            calls = [json.loads(line) for line in log.read_text(encoding='utf8').splitlines()] if log.exists() else []
            return result, calls

    def test_stop_rejects_nonlocal_effective_docker_endpoint(self):
        cases = [
            ('ssh://fixture.invalid', '', '', []),
            ('unix:///fixture.sock', 'fixture-context', 'tcp://fixture.invalid:2375',
             [['context', 'inspect', 'fixture-context']]),
        ]
        for host, context, endpoint, expected in cases:
            with self.subTest(context=context):
                result, calls = self.stop_with_mock_docker(host, context, endpoint)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn('motor Docker local', result.stderr)
                self.assertEqual([call['arguments'][:3] for call in calls], expected)

    def test_stop_pins_local_context_and_restores_caller_environment(self):
        endpoint = 'npipe:////./pipe/fixture-engine'
        context = 'fixture-context'
        host = 'ssh://fixture.invalid'
        result, calls = self.stop_with_mock_docker(host, context, endpoint)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[0]['arguments'][:3], ['context', 'inspect', context])
        self.assertEqual([call['arguments'][:3] for call in calls[1:]],
                         [['--host', endpoint, 'info'], ['--host', endpoint, 'ps']])
        self.assertTrue(all(not call['context'] and not call['host'] for call in calls[1:]))
        self.assertIn(f'context={context} host={host}', result.stdout)


if __name__ == '__main__':
    unittest.main()
