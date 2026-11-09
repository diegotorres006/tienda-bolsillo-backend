"""Pruebas contra API y PostgreSQL locales. No usar contra produccion.

Usa los usuarios sinteticos del paquete. Conserva una solicitud pendiente y su
cuenta bancaria ficticia como evidencia; restaura nombre, local y direccion.
"""
import concurrent.futures
import json
import os
from pathlib import Path
import struct
import sys
import time
from urllib.parse import urlparse
import zlib

import httpx
import psycopg
from psycopg.rows import dict_row

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'documentacion/pruebas-integracion-2026-11-09'
OUT.mkdir(parents=True, exist_ok=True)
URL = os.getenv('TEST_API_URL', 'http://127.0.0.1:8082')
DBURL = os.getenv('TEST_DATABASE_URL', 'postgresql://admin:PostgresSecure123!@127.0.0.1:5432/mi_app_db')
assert urlparse(URL).hostname in ('localhost', '127.0.0.1')
assert urlparse(DBURL).hostname in ('localhost', '127.0.0.1')
assert urlparse(DBURL).path == '/mi_app_db'
db = psycopg.connect(DBURL, autocommit=True, row_factory=dict_row)
api = httpx.Client(base_url=URL, timeout=25)
results = []


def record(name, ok, detail):
    results.append({'caso': name, 'resultado': 'APROBADO' if ok else 'DEFECTO', 'detalle': detail})
    print(results[-1]['resultado'], name, detail)


def check(name, response, expected):
    ok = response.status_code in expected
    detail = f'HTTP {response.status_code}; esperado {expected}'
    if not ok:
        detail += '; ' + response.text[:250]
    record(name, ok, detail)
    return ok


def scalar(sql, params=()):
    return next(iter(db.execute(sql, params).fetchone().values()))


def counts():
    return {t: scalar('SELECT count(*) FROM ' + t) for t in
            ('solicitudes_actualizacion_identidad', 'cuentas', 'documentos')}


def login(email):
    r = api.post('/api/auth/login', json={'email': email, 'password': 'Test1234!'})
    check('Login ' + email, r, [200])
    return {'Authorization': 'Bearer ' + r.json()['access_token']}


def png():
    def chunk(kind, data):
        return struct.pack('!I', len(data)) + kind + data + struct.pack('!I', zlib.crc32(kind + data) & 0xffffffff)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('!2I5B', 24, 24, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress((b'\x00' + b'\xcc\x00\x00' * 24) * 24)) + chunk(b'IEND', b''))


fixture = png()
(OUT / 'DOCUMENTO_FICTICIO_PRUEBA.png').write_bytes(fixture)
provider = db.execute("SELECT p.id,p.usuario_id FROM proveedores p JOIN usuarios u ON u.id=p.usuario_id WHERE u.email='proveedor@example.com'").fetchone()
assert provider, 'Falta proveedor@example.com; corregir el seeder antes de probar.'
pid, uid = provider['id'], provider['usuario_id']
store = db.execute('SELECT id,nombre_local FROM locales_proveedor WHERE proveedor_id=%s ORDER BY id LIMIT 1', (pid,)).fetchone()
address = db.execute('SELECT id,referencia,detalles,latitud,longitud FROM direcciones WHERE local_proveedor_id=%s ORDER BY id LIMIT 1', (store['id'],)).fetchone()
original_name = scalar('SELECT nombre_comercial FROM proveedores WHERE id=%s', (pid,))
original_categories = [r['categoria_id'] for r in db.execute('SELECT categoria_id FROM proveedor_categoria WHERE proveedor_id=%s ORDER BY categoria_id', (pid,))]
assert counts()['solicitudes_actualizacion_identidad'] == 0, 'Este recorrido necesita no tener solicitudes previas; no se borran datos automaticamente.'

try:
    ph = login('proveedor@example.com')
    ch = login('cliente@example.com')
    for path in ('/api/bancos/', '/api/categorias', '/api/ubicaciones/provincias',
                 '/api/ubicaciones/provincias/1/cantones', '/api/ubicaciones/cantones/1/parroquias'):
        r = api.get(path)
        check('Catalogo ' + path, r, [200])
        record('Catalogo no vacio ' + path, bool(r.json()), 'Elementos=' + str(len(r.json())))
    check('Login con clave incorrecta', api.post('/api/auth/login', json={'email': 'proveedor@example.com', 'password': 'Incorrecta123!'}), [401])
    check('Login sin campos', api.post('/api/auth/login', json={}), [422])
    check('Login correo invalido', api.post('/api/auth/login', json={'email': 'correo-invalido', 'password': 'Test1234!'}), [422])
    check('Dominio .local rechazado', api.post('/api/auth/login', json={'email': 'proveedor@test.local', 'password': 'Test1234!'}), [422])
    check('Sin token no leer proveedor', api.get('/api/providers/'), [401,403])
    check('Token invalido rechazado', api.get('/api/providers/', headers={'Authorization': 'Bearer invalido'}), [401,403])
    check('Consultar perfil propio', api.get('/api/providers/', headers=ph), [200])
    check('Cliente no modifica proveedor', api.put(f'/api/providers/{pid}', headers=ch, json={'nombre_comercial': 'NO GUARDAR'}), [403])
    check('Cliente no modifica local', api.put(f'/api/stores/{store["id"]}', headers=ch, json={'nombre_local': 'NO GUARDAR'}), [403])
    check('Cliente no consulta direccion ajena', api.get(f'/api/addresses/{address["id"]}', headers=ch), [403])
    check('Cliente no consulta banca privada ajena', api.get(f'/api/cuentas/usuario/{uid}', headers=ch), [403])
    check('Proveedor no accede a revisiones admin', api.get('/api/identity-updates/admin/pending', headers=ph), [403])
    cors = api.options('/api/auth/login', headers={'Origin': 'http://localhost:3000', 'Access-Control-Request-Method': 'POST', 'Access-Control-Request-Headers': 'content-type'})
    record('CORS permite frontend local', cors.status_code == 200 and cors.headers.get('access-control-allow-origin') == 'http://localhost:3000', f'HTTP {cors.status_code}')
    cors_other = api.options('/api/auth/login', headers={'Origin': 'https://example.org', 'Access-Control-Request-Method': 'POST'})
    record('CORS rechaza origen no permitido', cors_other.headers.get('access-control-allow-origin') != 'https://example.org', f'HTTP {cors_other.status_code}')

    n_before = scalar('SELECT count(*) FROM proveedores')
    for name in ('QA integracion A', 'QA integracion B'):
        check('Actualizar nombre comercial ' + name[-1], api.put(f'/api/providers/{pid}', headers=ph, json={'nombre_comercial': name}), [200])
    record('Nombre persistido sin duplicar proveedor', scalar('SELECT nombre_comercial FROM proveedores WHERE id=%s', (pid,)) == 'QA integracion B' and scalar('SELECT count(*) FROM proveedores') == n_before, 'Dos PUT, una fila de proveedor')
    check('Actualizar categorias validas', api.put('/api/providers/me/categories', headers=ph, json={'categoria_ids': original_categories}), [200])
    category_before = scalar('SELECT count(*) FROM proveedor_categoria WHERE proveedor_id=%s', (pid,))
    check('Categoria inexistente rechazada', api.put('/api/providers/me/categories', headers=ph, json={'categoria_ids': [999999999]}), [400,404,422])
    record('Fallo de categorias conserva relaciones', scalar('SELECT count(*) FROM proveedor_categoria WHERE proveedor_id=%s', (pid,)) == category_before, 'Conteo antes/despues')
    check('Actualizar local existente', api.put(f'/api/stores/{store["id"]}', headers=ph, json={'nombre_local': 'Local QA persistencia'}), [200])
    hours = {'TiendaBolsillo': {'version': 1, 'localId': 'matriz', 'ruc': '0100000017001', 'horarios': {
        'weekdays': {'closed': False, 'open': '08:30', 'close': '18:00'},
        'saturday': {'closed': False, 'open': '09:00', 'close': '13:00'},
        'sunday': {'closed': True, 'open': '09:00', 'close': '13:00'}}, 'horario_texto': 'PRUEBA QA'}}
    details = json.dumps(hours)
    check('Guardar direccion y horario JSON', api.put(f'/api/addresses/{address["id"]}', headers=ph, json={'referencia': 'Direccion ficticia QA', 'detalles': details}), [200])
    saved = db.execute('SELECT referencia,detalles FROM direcciones WHERE id=%s', (address['id'],)).fetchone()
    record('SQL confirma direccion y horario', saved['referencia'] == 'Direccion ficticia QA' and json.loads(saved['detalles']) == hours, 'Lectura independiente desde PostgreSQL')
    reread = api.get(f'/api/addresses/{address["id"]}', headers=ph)
    record('GET nuevo recupera horario guardado', reread.status_code == 200 and json.loads(reread.json().get('detalles','{}')) == hours, f'HTTP {reread.status_code}')
    bad_geo = api.put(f'/api/addresses/{address["id"]}', headers=ph, json={'provincia_id': 1, 'canton_id': 999999999})
    check('Geografia invalida rechazada', bad_geo, [400,404,422])
    record('Direccion conserva referencia tras error', scalar('SELECT referencia FROM direcciones WHERE id=%s', (address['id'],)) == 'Direccion ficticia QA', 'Sin cambio tras rechazo')

    # Datos calculados para pasar el checksum; solo representan una identidad sintetica.
    base = '010000001'
    total = sum((n*2-9 if n*2>9 else n*2) if i%2==0 else n for i,n in enumerate(map(int,base)))
    cedula = base + str((-total)%10)
    bank_id = scalar('SELECT min(id) FROM bancos')
    payload = {'pre_tipo_persona': 'N', 'pre_ruc': cedula+'001', 'pre_cedula': cedula,
               'pre_razon_social': 'PRUEBA FICTICIA INTEGRACION', 'pre_fecha_inicio_actividad_comercial': '2020-01-01',
               'fecha_nacimiento_representante': '1990-01-01', 'cuenta_banco_id': bank_id,
               'cuenta_numero_cuenta': '99000020261109', 'cuenta_tipo_cuenta': 'AHORROS',
               'cuenta_nombre_titular': 'TITULAR FICTICIO QA', 'cuenta_ci_ruc': cedula,
               'cuenta_email': 'qa.banca@example.com'}

    def files(marker='QA_FICTICIO.png', invalid=False):
        return [(key, (marker if not invalid else 'archivo.txt', fixture if not invalid else b'archivo de texto', 'image/png' if not invalid else 'text/plain'))
                for key in ['documento_ruc','documento_cedula','documento_cert_bancario'] + ['documento_fotos_establecimiento']*4]

    def submit(data, docs=None, headers=ph):
        return api.post(f'/api/identity-updates/provider/{pid}', headers=headers,
                        data={'payload': json.dumps(data)}, files=docs)

    baseline = counts()
    check('Identidad vacia rechazada', submit({}), [400,422])
    bad_birth = dict(payload, pre_fecha_inicio_actividad_comercial='1990-01-01')
    check('Inicio igual al nacimiento rechazado', submit(bad_birth, files()), [400,422])
    check('Inicio futuro rechazado', submit(dict(payload, pre_fecha_inicio_actividad_comercial='2099-01-01'), files()), [400,422])
    check('RUC invalido rechazado', submit(dict(payload, pre_ruc='123'), files()), [400,422])
    check('Banco inexistente rechazado', submit(dict(payload, cuenta_banco_id=999999999), files()), [400,404,422])
    check('Documentacion faltante rechazada', submit(payload), [400,422])
    check('Archivo no permitido rechazado', submit(payload, files(invalid=True)), [400,422])
    check('Cliente no envia identidad de proveedor', submit(payload, files(), ch), [403])
    record('Validaciones fallidas no crean filas', counts() == baseline, 'Sin cuentas, solicitudes o documentos nuevos')

    # Provocar un fallo despues de crear cuenta/solicitud, solo para este archivo QA.
    assert scalar("SELECT count(*) FROM pg_proc WHERE proname='tb_qa_fallo_documento_20261109'") == 0
    db.execute("""CREATE FUNCTION tb_qa_fallo_documento_20261109() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN IF NEW.nombre_archivo='QA_ROLLBACK_20261109.png' THEN RAISE EXCEPTION 'FALLO_QA_ROLLBACK'; END IF; RETURN NEW; END $$""")
    try:
        db.execute('CREATE TRIGGER tb_qa_fallo_documento_20261109 BEFORE INSERT ON documentos FOR EACH ROW EXECUTE FUNCTION tb_qa_fallo_documento_20261109()')
        failed = submit(payload, files('QA_ROLLBACK_20261109.png'))
        check('Fallo SQL inducido en documento', failed, [500])
        record('Rollback API elimina escritura parcial', counts() == baseline, 'Cuenta, solicitud y documentos mantienen el conteo anterior')
    finally:
        db.execute('DROP TRIGGER IF EXISTS tb_qa_fallo_documento_20261109 ON documentos')
        db.execute('DROP FUNCTION IF EXISTS tb_qa_fallo_documento_20261109()')

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
        responses = list(executor.map(lambda _: submit(payload, files()), range(2)))
    codes = sorted(r.status_code for r in responses)
    record('Doble envio concurrente no duplica', codes == [201,409], 'HTTP ' + str(codes))
    final_counts = counts()
    record('Un solo expediente y una cuenta', final_counts['solicitudes_actualizacion_identidad'] == baseline['solicitudes_actualizacion_identidad']+1 and final_counts['cuentas'] == baseline['cuentas']+1 and final_counts['documentos'] == baseline['documentos']+7, str(final_counts))
    check('Solicitud propia recuperable', api.get('/api/identity-updates/my/provider', headers=ph), [200])
    r = api.get(f'/api/cuentas/usuario/{uid}?incluir_pendientes=true', headers=ph)
    check('Cuenta propia recuperable', r, [200])
    account = db.execute('SELECT id,numero_cuenta_encrypted,numero_cuenta_hash,nombre_titular_encrypted,ci_ruc_encrypted,estado FROM cuentas WHERE usuario_id=%s ORDER BY id DESC LIMIT 1', (uid,)).fetchone()
    if account:
        record('Cuenta pendiente de revision', account['estado'] == 'PENDIENTE_VERIFICACION', account['estado'])
        record('Datos bancarios cifrados en reposo',
               account['numero_cuenta_encrypted'] != payload['cuenta_numero_cuenta'] and
               account['nombre_titular_encrypted'] != payload['cuenta_nombre_titular'] and
               account['ci_ruc_encrypted'] != cedula and len(account['numero_cuenta_hash'])==64,
               'Comparacion sin mostrar datos ni claves; HMAC de 64 caracteres')
        check('Cliente no obtiene cuenta privada del proveedor', api.get(f'/api/cuentas/{account["id"]}', headers=ch), [403])
        record('Cuenta pendiente no se publica para pagos', api.get(f'/api/cuentas/proveedor/{pid}', headers=ch).json() == [], 'Cuenta aun no aprobada')
        before = scalar('SELECT banco_id FROM cuentas WHERE id=%s', (account['id'],))
        fk_rejected = False
        try:
            with db.transaction():
                db.execute('UPDATE cuentas SET banco_id=999999999 WHERE id=%s', (account['id'],))
        except psycopg.errors.ForeignKeyViolation:
            fk_rejected = True
        record('FK bancaria y rollback SQL', fk_rejected and scalar('SELECT banco_id FROM cuentas WHERE id=%s', (account['id'],)) == before, 'Banco inexistente rechazado sin alterar cuenta')
    # La interfaz hace PUT independientes antes del POST de identidad: no hay rollback global.
    record('No hay registros huerfanos de documentos', scalar('SELECT count(*) FROM documentos d LEFT JOIN solicitudes_actualizacion_identidad s ON s.id=d.solicitud_actualizacion_id WHERE d.solicitud_actualizacion_id IS NOT NULL AND s.id IS NULL') == 0, 'Consulta LEFT JOIN')
finally:
    api.put(f'/api/providers/{pid}', headers=locals().get('ph',{}), json={'nombre_comercial': original_name})
    api.put(f'/api/stores/{store["id"]}', headers=locals().get('ph',{}), json={'nombre_local': store['nombre_local']})
    api.put(f'/api/addresses/{address["id"]}', headers=locals().get('ph',{}), json={'referencia': address['referencia'], 'detalles': address['detalles']})
    db.close()
    api.close()
    (OUT / 'resultados-api-postgres.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf-8')
    print('TOTAL',len(results),'DEFECTOS',sum(r['resultado']=='DEFECTO' for r in results))
sys.exit(1 if any(r['resultado']=='DEFECTO' for r in results) else 0)
