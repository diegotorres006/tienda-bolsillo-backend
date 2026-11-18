import os,sys,json,time,unittest,importlib.util
from pathlib import Path
from dotenv import dotenv_values
import psycopg
from psycopg import sql
BACKEND=Path(__file__).resolve().parents[1];R=BACKEND.parent;B=BACKEND/'src/backend/tdservice'
cfg={k:v for k,v in dotenv_values(B/'staging.env').items() if v is not None}
source=os.environ['QA_SOURCE_DATABASE']
assert source.startswith('tb_qa_') or source.startswith('tb_test_')
database='tb_observations_'+str(int(time.time()))
conn=dict(host='127.0.0.1',port=5432,user=cfg['DB_USER'],password=cfg['DB_PASSWORD'],connect_timeout=5)
out=Path(os.getenv('QA_REPORT_DIR',str(R/'backend/documentacion/validacion-recordatorios-2026-11-17')))
out.mkdir(parents=True,exist_ok=True)
with psycopg.connect(**conn,dbname='postgres',autocommit=True) as admin:
    admin.execute(sql.SQL('CREATE DATABASE {} TEMPLATE {}').format(sql.Identifier(database),sql.Identifier(source)))
    try:
        with psycopg.connect(**conn,dbname=database,autocommit=True) as db:
            for number in ('120_chas_subscription_payments.sql','121_business_email_outbox.sql','122_subscription_email_reminders.sql','122_subscription_email_reminders.sql'):
                db.execute((R/'backend/database/migrations'/number).read_text(encoding='utf-8'))
        os.environ.update({**cfg,'DB_HOST':'127.0.0.1','DB_PORT':'5432','DB_NAME':database,
            'ENVIRONMENT':'test','FIREBASE_ENABLED':'false','SEED_ADMIN_ENABLED':'false','BACKGROUND_WORKERS_ENABLED':'false','BUSINESS_EMAIL_WORKER_ENABLED':'false',
            'SMTP_EMAIL_API_URL':'http://127.0.0.1:9/disabled','SMTP_EMAIL_API_KEY':'test-placeholder',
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
            database='Disposable localhost clone; removed after execution',provider='Simulated SMTP2GO; no external email',
            migration='122 applied twice successfully')
        (out/'resultados.json').write_text(json.dumps(summary,indent=2),encoding='utf-8')
        print(json.dumps(summary))
        if not result.wasSuccessful():
            print((out/'backend-tests.txt').read_text(encoding='utf-8')[-12000:])
        sys.exit(0 if result.wasSuccessful() else 1)
    finally:
        admin.execute(sql.SQL('DROP DATABASE {} WITH (FORCE)').format(sql.Identifier(database)))
