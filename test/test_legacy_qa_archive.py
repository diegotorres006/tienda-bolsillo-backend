from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


class LegacyQAArchiveTests(unittest.TestCase):
    def test_old_entrypoint_exits_before_loading_database_or_http_clients(self):
        entrypoint = Path(__file__).resolve().parent / "db-tests/probar_integracion_local.py"
        guard = """
import builtins, runpy, sys
original_import = builtins.__import__
def guarded_import(name, *args, **kwargs):
    if name in ('httpx', 'psycopg'):
        raise RuntimeError('El recorrido intentó cargar clientes de red')
    return original_import(name, *args, **kwargs)
builtins.__import__ = guarded_import
runpy.run_path(sys.argv[1], run_name='__main__')
"""
        with TemporaryDirectory() as cwd:
            run = subprocess.run(
                [sys.executable, "-I", "-B", "-O", "-X", "utf8", "-c", guard, str(entrypoint)],
                cwd=cwd, capture_output=True, text=True, encoding="utf-8", timeout=15,
            )
            self.assertEqual(list(Path(cwd).iterdir()), [])
        self.assertEqual(run.returncode, 1)
        self.assertIn("recorrido archivado", run.stderr.casefold())
        self.assertNotIn("intentó cargar", run.stderr)
