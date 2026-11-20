import os,sys,json,unittest,importlib.util
from pathlib import Path
from re import fullmatch
from secrets import token_urlsafe
from tempfile import mkdtemp
from uuid import uuid4

import psycopg
from psycopg import sql

BACKEND = Path(__file__).resolve().parents[1]
B = BACKEND / 'src/backend/tdservice'
required = ('QA_DB_USER', 'QA_DB_PASSWORD', 'QA_DB_PORT', 'QA_SOURCE_DATABASE')
for variable in required:
    if not os.getenv(variable):
        sys.exit(f'{variable} es obligatorio; usa solo un PostgreSQL local descartable.')
source = os.environ['QA_SOURCE_DATABASE']
if not fullmatch(r'tb_(qa|test)_[a-z0-9_]+', source) or len(source) > 63:
    sys.exit('QA_SOURCE_DATABASE debe ser una plantilla de QA: tb_qa_* o tb_test_*.')
port = os.environ['QA_DB_PORT']
if not port.isascii() or not port.isdecimal() or len(port) > 5 or not 0 < int(port) <= 65535:
    sys.exit('QA_DB_PORT debe ser un puerto TCP válido publicado solo en loopback.')
database = 'tb_observations_' + uuid4().hex
conn = dict(host='127.0.0.1', port=int(port), user=os.environ['QA_DB_USER'],
            password=os.environ['QA_DB_PASSWORD'], connect_timeout=5)
out = Path(os.getenv('QA_REPORT_DIR') or mkdtemp(prefix='tb-reminders-qa-'))
out.mkdir(parents=True,exist_ok=True)
with psycopg.connect(**conn,dbname='postgres',autocommit=True) as admin:
    admin.execute(sql.SQL('CREATE DATABASE {} TEMPLATE {}').format(sql.Identifier(database),sql.Identifier(source)))
    try:
        with psycopg.connect(**conn,dbname=database,autocommit=True) as db:
            for number in ('120_chas_subscription_payments.sql','121_business_email_outbox.sql',
                           '122_subscription_email_reminders.sql','126_subscription_reminder_threshold_7.sql',
                           '122_subscription_email_reminders.sql','126_subscription_reminder_threshold_7.sql'):
                db.execute((BACKEND/'database/migrations'/number).read_text(encoding='utf-8'))
        os.environ.update({'DB_HOST':conn['host'],'DB_PORT':port,'DB_NAME':database,
            'DB_USER':conn['user'],'DB_PASSWORD':conn['password'],'JWT_SECRET_KEY':token_urlsafe(32),
            'ENVIRONMENT':'test','FIREBASE_ENABLED':'false','SEED_ADMIN_ENABLED':'false','BACKGROUND_WORKERS_ENABLED':'false','BUSINESS_EMAIL_WORKER_ENABLED':'false',
            'SMTP_EMAIL_API_URL':'http://127.0.0.1:9/disabled','SMTP_EMAIL_API_KEY':'test-placeholder',
            'SMTP_EMAIL_FROM':'qa-sender@example.invalid','SMTP_EMAIL_FROM_NAME':'QA',
            'EMAIL_PROVIDER':'smtp2go'})
        sys.path[:0]=[str(B/'src'),str(B/'tests')]
        spec=importlib.util.spec_from_file_location('observations_qa',B/'tests/test_observations_delivery_postgres.py')
        m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
        suite=unittest.defaultTestLoader.loadTestsFromModule(m)
        import test_subscription_email_reminders_postgres as reminder_tests
        suite.addTests(unittest.defaultTestLoader.loadTestsFromModule(reminder_tests))
        with (out/'backend-tests.txt').open('w',encoding='utf-8') as stream:
            result=unittest.TextTestRunner(stream=stream,verbosity=2).run(suite)
        summary=dict(tests=result.testsRun,failures=len(result.failures),errors=len(result.errors),skipped=len(result.skipped),
            database='Disposable localhost clone',provider='Simulated SMTP2GO; no external email',
            migration='122 and 126 applied twice successfully', report_dir=str(out.resolve()))
        (out/'resultados.json').write_text(json.dumps(summary,indent=2),encoding='utf-8')
        print(json.dumps(summary))
        if not result.wasSuccessful():
            print((out/'backend-tests.txt').read_text(encoding='utf-8')[-12000:])
        sys.exit(0 if result.wasSuccessful() else 1)
    finally:
        admin.execute(sql.SQL('DROP DATABASE {} WITH (FORCE)').format(sql.Identifier(database)))
