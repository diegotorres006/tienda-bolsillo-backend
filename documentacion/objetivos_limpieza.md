Quiero ejecutar una limpieza profesional de comentarios y
documentación Dart en este proyecto Flutter.

Existe un análisis previo del proyecto que debes utilizar como
criterio de referencia.

OBJETIVO

Eliminar ruido documental y establecer Dartdoc profesional
sin modificar el comportamiento del sistema.

REGLA FUNDAMENTAL

Documentar el POR QUÉ, no el QUÉ.

Si el código es autoexplicativo, no agregar documentación.

Si un comentario explica una decisión arquitectónica, edge case,
workaround, condición de carrera, contrato externo o comportamiento
no obvio, conservarlo.

ALCANCE

Esta tarea afecta exclusivamente a comentarios y documentación.

NO modificar:
- lógica de negocio
- comportamiento
- arquitectura
- nombres de clases
- nombres de métodos
- nombres de variables
- imports
- APIs
- contratos
- modelos
- endpoints
- tests
- configuración

No realizar refactors de código.

REGLAS DARTDOC

Usar /// exclusivamente para documentación de API pública.

Las clases públicas deben tener documentación breve cuando su
responsabilidad no sea completamente obvia.

Los métodos públicos deben documentarse cuando tengan:
- side effects
- edge cases
- contratos no evidentes
- comportamiento importante para consumidores

No documentar getters/setters triviales ni métodos cuyo nombre
explique completamente su comportamiento.

Usar formato idiomático Dartdoc.

Idioma: español.

Primera letra en mayúscula.

No utilizar formato JavaDoc.

No mencionar miembros privados en Dartdoc público.

REGLAS DE COMENTARIOS INTERNOS

Mantener // únicamente cuando explique:
- decisiones de implementación
- lógica no obvia
- workarounds
- condiciones de carrera
- bugs conocidos
- restricciones externas

Eliminar comentarios que simplemente narren el código.

Eliminar comentarios como:
"Inicializar..."
"Obtener..."
"Llamar..."
"Retornar..."
"Construir..."
"Build..."
cuando el código ya expresa claramente esas acciones.

DIVISORES

Eliminar divisores vacíos.

No crear nuevos divisores innecesarios.

No utilizar comentarios para separar métodos o variables cuando
la estructura del código ya es suficientemente clara.

DOCUMENTACIÓN IMPORTANTE

NO eliminar ni simplificar agresivamente documentación que explique
decisiones técnicas importantes.

Prestar especial atención a documentación relacionada con:
- FCM
- cold start
- batería/Doze/OEM
- refresh tokens
- concurrencia
- sincronización
- reconciliación FCM/backend
- contratos Flutter/Python
- reglas de negocio
- decisiones arquitectónicas

BLOQUES LARGOS

Reducir documentación excesivamente larga.

No eliminar información importante simplemente para cumplir un
límite de líneas.

Si la información pertenece a arquitectura o contexto de negocio
y no a la API, señalarla en el resumen en lugar de inventar o crear
un archivo nuevo sin autorización.

TRABAJO

Realiza primero una auditoría de los archivos que vas a modificar.

Después aplica únicamente la limpieza documental.

NO elimines verifyAndRegister() en esta tarea.
NO realices ningún cambio de código muerto.

Después de modificar cada grupo lógico de archivos:

1. Ejecuta dart analyze.
2. Verifica que no aparezcan errores nuevos.
3. Revisa git diff.
4. Confirma que los cambios son exclusivamente documentales.

Al finalizar proporciona:

- cantidad de comentarios eliminados
- cantidad de Dartdoc creado
- cantidad de Dartdoc corregido
- cantidad de documentación conservada por contener contexto técnico
- archivos modificados
- cualquier caso ambiguo que requiera revisión humana

Si existe duda sobre si un comentario aporta información técnica,
CONSERVARLO y reportarlo en el resumen en lugar de eliminarlo.
