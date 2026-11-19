"""Regression check in an explicitly selected isolated rehearsal container only."""
import json
import os
from pathlib import Path
import subprocess
import unittest
from uuid import uuid4

CONTAINER = os.getenv('MIGRATION_TEST_CONTAINER')
DATABASE = os.getenv('MIGRATION_TEST_DATABASE', '')
MIGRATION = Path(os.getenv('MIGRATION_117_PATH') or Path(__file__).parents[4] / 'database/migrations/117_password_resets_timestamptz.sql')


@unittest.skipUnless(CONTAINER, 'Select a network-isolated migration rehearsal container')
class PasswordResetMigrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not CONTAINER.startswith('tb-migration-rehearsal-') or not DATABASE.startswith('tb_rehearsal_'):
            raise RuntimeError('Only dedicated rehearsal containers and databases are allowed')
        details = json.loads(subprocess.check_output(['docker', 'inspect', CONTAINER], text=True))[0]
        if details['HostConfig']['NetworkMode'] != 'none':
            raise RuntimeError('Rehearsal container must have networking disabled')
        if not details['Config']['Labels'].get('tiendabolsillo.purpose', '').startswith('migration-rehearsal-'):
            raise RuntimeError('Missing rehearsal ownership label')

    def sql(self, query):
        result = subprocess.run(['docker', 'exec', '-i', CONTAINER, 'psql', '-X', '-U', 'admin', '-d', DATABASE,
            '-qAt', '-v', 'ON_ERROR_STOP=1'], input=query, encoding='utf-8', capture_output=True, check=True)
        return result.stdout.strip()

    def test_repeat_preserves_timestamps_and_new_active_codes_in_both_timezones(self):
        migration = MIGRATION.read_text(encoding='utf-8-sig')
        for zone in ('UTC', 'America/Guayaquil'):
            with self.subTest(zone=zone):
                schema = 'tb_reset_' + uuid4().hex
                self.sql('CREATE SCHEMA ' + schema)
                prefix = "SET search_path TO " + schema + "; SET timezone TO '" + zone + "';\n"
                try:
                    self.sql(prefix + """
                        CREATE TABLE password_resets (
                            id INTEGER PRIMARY KEY, estado TEXT NOT NULL,
                            expires_at TIMESTAMP, used_at TIMESTAMP,
                            created_at TIMESTAMP, updated_at TIMESTAMP
                        );
                        INSERT INTO password_resets VALUES
                            (1,'ACTIVO','2026-11-19 12:00',NULL,'2026-11-19 11:00','2026-11-19 11:00'),
                            (2,'INACTIVO','2026-11-18 12:00','2026-11-18 11:30','2026-11-18 11:00','2026-11-18 11:30');
                    """)
                    self.sql(prefix + migration)
                    checks = json.loads(self.sql(prefix + """
                        SELECT json_build_object(
                            'converted', (SELECT expires_at = '2026-11-19 17:00+00'::timestamptz FROM password_resets WHERE id=1),
                            'invalidated', (SELECT estado='INACTIVO' FROM password_resets WHERE id=1),
                            'used_preserved', (SELECT used_at = '2026-11-18 16:30+00'::timestamptz FROM password_resets WHERE id=2),
                            'updated_now', (SELECT abs(extract(epoch FROM (updated_at-now()))) < 60 FROM password_resets WHERE id=1),
                            'types', (SELECT count(*)=4 FROM information_schema.columns
                                WHERE table_schema=current_schema() AND table_name='password_resets'
                                AND data_type='timestamp with time zone')
                        );
                    """))
                    self.assertTrue(all(checks.values()), checks)
                    self.sql(prefix + "INSERT INTO password_resets VALUES (3,'ACTIVO',now()+interval '1 hour',NULL,now(),now());")
                    snapshot = "SELECT json_agg(t ORDER BY id)::text FROM password_resets t;"
                    before = self.sql(prefix + snapshot)
                    self.sql(prefix + migration)
                    self.assertEqual(self.sql(prefix + snapshot), before)
                finally:
                    self.sql('DROP SCHEMA ' + schema + ' CASCADE')


if __name__ == '__main__':
    unittest.main(verbosity=2)
