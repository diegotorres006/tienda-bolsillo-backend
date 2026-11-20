Análisis de Comentarios y Documentación — tienda_bolsillo
Resumen Ejecutivo
Métrica	Valor
Total archivos .dart	265
Archivos con Dartdoc	~185 (70%)
Archivos sin Dartdoc	~80 (30%)
TODO/FIXME/HACK activos	0
Código muerto deprecado	1 (verifyAndRegister)
Comentarios contradictorios/misleading	8
Bloques Dartdoc excesivamente largos (>15 líneas)	5
Inconsistencias de estilo	10
Comentarios redundantes identificados	~113
1. Comentarios Redundantes (que solo describen el código)
Hallazgo principal: El proyecto tiene ~113 comentarios redundantes, distribuidos en 5 categorías:
a) Divisores de sección vacíos (~26 instancias)
Archivos: form_widgets.dart, active_call_screen.dart, buscar_producto_screen.dart, crear_oferta_screen.dart
// ─────────────────────────────────────────────────────────────────────
//  ↑ Sin texto, solo ruido visual. La línea en blanco entre métodos basta.
b) Etiquetas que repiten el nombre del método (~25 instancias)
Archivos: call_service.dart, notification_service.dart, chat_service.dart, app_bootstrap.dart
// [CLIENTE] Iniciar llamada
Future<void> initiateCall({...})  // ↑ El nombre ya lo dice
c) Etiquetas que repiten el nombre de la clase (~24 instancias)
Archivos: active_call_screen.dart, notifications_screen.dart, orden_proveedor_screen.dart
// Panel de cancelar — visible mientras se llama / conecta
class _CancelCallPanel extends StatelessWidget  // ↑ El nombre ya lo dice
d) Etiquetas de grupo de variables (~22 instancias)
Archivos: chat_service.dart, client_address_sheet.dart, registro_negocio_screen.dart
// Reconexión
int _reconnectAttempts = 0;  // ↑ El nombre ya dice "reconnect"
e) Etiquetas "Build" sobre build() (~4 instancias)
// ── Build ──────────────────────────────────────
Widget build(BuildContext context)  // ↑ Todo StatefulWidget tiene build()
2. Documentación Dartdoc Útil (NO eliminar)
Ejemplares de excelencia — explican el por qué, no el qué:
Archivo	Qué documenta bien
battery_optimization_service.dart:11-37	Por qué se necesita exención de batería (OEM Android silencian notificaciones), evidencia de debugging, intervalo de re-prompt
fcm/fcm_registration_service.dart:12-27	Escenario de bug real: rotación de token FCM durante cold start, flujo de 5 pasos
image_carousel.dart:1-31	Decisión arquitectónica: lazy loading por imágenes, parámetros de layout con justificación
app_bootstrap.dart:34-35	Condición de carrera en cold start
utils/image_policy.dart:1-29	Contrato client-server: "Espejo de app/utils/imagen_policy.py. Los dos archivos tienen que moverse en el mismo despliegue"
core/session/session_service.dart	Refresh token sliding window, lock contra refreshes concurrentes
nav_badge_signal.dart:11-29	Reconciliación dual (FCM real-time + backend al reanudar)
core/errors/app_error_messages.dart:1-20	Resolución de 3 niveles con razonamiento
3. Documentación Ausente en APIs Importantes
Prioridad ALTA:
Archivo	Líneas	Por qué necesita docs
models/user_model.dart	451	6+ clases de registro, campos con reglas de negocio (aceptaTerminos, esExtranjero)
models/traspaso_model.dart	101	Operación de negocio compleja (transferencia entre sucursales)
service/entrega_service.dart	111	Queries paginadas, filtros, estados de entrega
service/provider_address_service.dart	242	CRUD con geo-lookup y jerarquía distrito/provincia
widgets/document_upload_widget.dart	706	Widget complejo con modos PDF/foto, slots, validación
widgets/agregar_producto_form.dart	285	Formulario con modo edición, flags no obvios
controllers/solicitudes_tracker_controller.dart	--	Timer desincronizado (127s) sin Dartdoc de clase
controllers/pagos_tracker_controller.dart	--	Timer desincronizado (133s) sin Dartdoc de clase
controllers/delivery_tracker_controller.dart	--	Timer desincronizado (121s) sin Dartdoc de clase
Prioridad MEDIA:
- models/store_member_model.dart — concepto matrizId (sucursal matriz vs. sucursal) no documentado
- models/provider_offer_model.dart — OfertaItem.esValido necesita explicación de lógica de validación
- models/nota_interna_model.dart — notas internas invisibles al cliente requieren contexto
- widgets/app_bottom_nav.dart — flag dark, animación de selección
- widgets/form/strict_readonly_field.dart — concepto "strict readonly"
4. TODO/FIXME Obsoletos
Hallazgo limpio: No hay TODO/FIXME/HACK activos.
1 código muerto deprecado:
- service/signup_service.dart:339-352 — método verifyAndRegister() con @Deprecated y 0 callers. Código muerto seguro para eliminar.
5. Comentarios Contradictorios con la Implementación
Archivo: Línea	Problema
crear_oferta_screen.dart:3873	Dartdoc truncado a mitad de frase: "Banner de requisitos pendientes (cuenta bancaria, coordenadas del" — nunca cierra el paréntesis
chat_model.dart:138	Fragmento suelto: "/// para no bajar todas las fotos al abrir el chat." — falta la primera oración
login_controller.dart:121	Sugiere que este controller es el único punto de persistencia de tokens, pero SessionService también persiste por separado
deep_link_service.dart:13	Referencia "(Fase 2 / HU-2a)" para feature ya implementada — lectura confusa
proveedor_perfil_screen.dart:723	"visual únicamente por ahora" sin número de issue de tracking
utils/delivery_methods_enum.dart:50	"debería ser más específico" — implementación conocida-incorrecta sin tracking
login_screen.dart:152	_rememberAccount es no-op documentado como code smell preservado para refactorizar
widgets/app_dialog.dart:170	"funciones aún no implementadas" podría confundirse con que el método en sí es un stub
6. Bloques de Documentación Excesivamente Largos
Archivo	Líneas	Contenido problemático
nav_badge_signal.dart:11-29	19 líneas	Voca nombres de miembros privados (_ofertasSeen, _entregasLastState) en docs públicas
widgets/form_widgets.dart:572-589	18 líneas	Ejemplo de 9 líneas trivial para uso obvio desde parámetros
widgets/app_image_viewer.dart:238-254	17 líneas	Ejemplo de 9 líneas redundante con la superficie de la API
fcm/fcm_registration_service.dart:12-27	16 líneas	Lista de SOLID que pertenece a docs de arquitectura, no a docs de clase
utils/delivery_methods_enum.dart:35-47	13 líneas	Formato JavaDoc no idiomático con ejemplo trivial
7. Inconsistencias de Estilo
#	Inconsistencia	Ejemplo
1	Mezcla // vs /// para el mismo propósito	app_theme.dart: comentarios descriptivos usan // en líneas 21, 30, 39 y /// en líneas 72, 174
2	3 estilos de divisores de sección	// ====== (app_theme), // ── name ── (chat_service), // ------ (inicializar_app_notificaciones)
3	Formato JavaDoc vs Dart idiomático	delivery_methods_enum.dart: "Parámetros:\n- [value]:..." vs. session_service.dart: "/// [param] description"
4	Docs públicas como // en controllers	Los 3 tracker controllers tienen su lógica de diseño en // (no aparecerá en docs generadas)
5	Enum values con // vs /// inconsistente	enums.dart:4-9 usa /// para EstadoOfertaEnum, // para EstadoProveedorEnum
6	/// truncado vs completo	chat_model.dart:138 empieza con minúsculas "para no bajar..."
7	Acentos inconsistente	api_config.dart:32 — "Version del backend que esta compilacion..." sin acentos
8	Inglés vs Español en docs	fcm_registration_service.dart usa English para SOLID; todo el resto en Español
9	Comentario inline después de campo	suscripcion_model.dart:6 — `"String estado; // ACTIVA
10	Densidad de docs desigual	battery_optimization_service.dart tiene 27 líneas de doc; user_model.dart (451 líneas, 6 clases) tiene 0
Política de Documentación Propuesta
POLÍTICA DE DOCUMENTACIÓN — tienda_bolsillo
=============================================

1. REGLA DE ORO
   Documenta el POR QUÉ, no el QUÉ. Si el código es autoexplicativo,
   no documentes. Si explica una decisión, un edge case, o un contrato,
   documenta.

2. DARTDOC (///) — Solo para la API pública
   • Clases: requerido. Breve: qué problema resuelve, no cómo.
   • Constructores: requerido solo si los parámetros tienen comportamiento
     no obvio (ej. "bottomInset: pantallas que superponen barra de acciones").
   • Métodos públicos: requerido solo si hay edge cases, side effects,
     o contratos no evidentes.
   • No documentar: getters/setters autoexplicativos, constructores con
     parámetros autoexplicativos, métodos cuyo nombre describe el comportamiento.

3. COMENTARIOS INLINE (//) — Para implementación interna
   • Usar para: lógica no obvia, razones de implementación, workarounds,
     condiciones de carrera, bugs conocidos.
   • No usar para: "inicializar variable", "llamar función", "retornar valor".
   • Estos NO aparecen en docs generadas → usar /// si es información
     que un desarrollador externo necesita.

4. DIVISORES DE SECCIÓN — Eliminar o estandarizar
   • No usar divisores vacíos (solo rayas sin texto).
   • Si se usan, un solo estilo: `// --- Nombre de Sección ---`
   • No documentar con divisores lo que el nombre del método/clase ya dice.

5. ESTILO
   • Idioma: Español (consistente con el resto del proyecto).
   • Formato Dartdoc: `/// [param] descripción` (no JavaDoc).
   • Mayúscula inicial en comentarios.
   • Nunca votar nombres de miembros privados en Dartdoc público.

6. BLOQUES LARGOS
   • Máximo 10 líneas de Dartdoc. Si es más largo, mover a:
     - Archivo de arquitectura (para decisiones de diseño)
     - README del módulo (para contexto de negocio)
   • Ejemplos de código: solo si el uso NO es obvio desde la API.

7. TRACKING DE DEUDA TÉCNICA
   • No usar "por ahora", "temporal", "fase 2" sin número de issue.
   • Todo comentario que describe algo pendiente debe tener:
     `// TODO(#issue): descripción` o eliminarse.
   • Revisar cada release si los TODOs siguen siendo relevantes.

8. AUDITORÍA PERIÓDICA
   • Antes de cada merge a main: verificar que no hay Dartdoc
     que contradiga la implementación.
   • Cada sprint: eliminar comentarios redundantes identificados
     por el linter (dart analyze sin warnings de docs).
Plan de Implementación (por orden de impacto)
1. Eliminar ~113 comentarios redundantes — Mayor impacto visual, bajo riesgo
2. Completar Dartdoc truncado — 2 archivos (crear_oferta_screen.dart:3873, chat_model.dart:138)
3. Corregir docs contradictorias — 8 hallazgos listados en la sección 5
4. Eliminar verifyAndRegister deprecado — Código muerto en signup_service.dart
5. Agregar Dartdoc a los 3 tracker controllers — Mover la lógica de diseño de // a ///
6. Agregar Dartdoc a modelos prioritarios — user_model.dart, traspaso_model.dart, provider_offer_model.dart
7. Estilizar divisores — Unificar a un solo formato en todo el proyecto
8. Reducir bloques >15 líneas — Mover SOLID de fcm_registration_service.dart a docs de arquitectura
