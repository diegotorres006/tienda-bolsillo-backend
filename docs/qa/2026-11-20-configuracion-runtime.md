# Configuración de tdservice en tiempo de ejecución

**Fecha:** 20 de noviembre de 2026.

La imagen, el wheel y la distribución de fuentes no deben contener credenciales. `config.json` y `firebase.json` quedan fuera del contexto Docker de tdservice y de sus paquetes Python. Las plantillas `.example.json` se conservan como referencia.

| Configuración | Fuente y prioridad |
|---|---|
| Aplicación y correo | Las variables de entorno existentes prevalecen campo por campo. Si se define `TDSERVICE_CONFIG_FILE`, debe ser la ruta de un objeto JSON legible. Si no se define, un arranque desde código fuente local todavía puede leer su `config.json`. |
| Firebase | Se usan las variables `FIREBASE_*` si forman un juego completo. Si no, el archivo indicado por `FIREBASE_CREDENTIALS_FILE` debe contener el juego completo; no se mezcla con un entorno parcial. El archivo `firebase.json` sigue disponible como alternativa en código fuente local, no en los paquetes. |

Si se selecciona un archivo y resulta inválido, el arranque se detiene en vez de usar otra fuente sin avisar. `FIREBASE_ENABLED=false` sigue limitado a desarrollo y pruebas locales.

Antes de entregar una imagen que antes incluía esos archivos, configura las variables o prepara los archivos como montajes de solo lectura **en el contenedor**, fuera del contexto de compilación. El usuario de la aplicación debe poder leerlos. No pases secretos por argumentos de compilación ni copies archivos reales al repositorio. Verifica el arranque con esa configuración en un entorno autorizado, sin enviar correos, notificaciones ni cobros reales.

Este cambio no modifica la configuración de Orchestrator. Tampoco revoca credenciales incluidas en artefactos anteriores.

## Archivos que recibe Docker

El [contexto de tdservice](../../src/backend/tdservice/.dockerignore) permite únicamente el manifiesto Python, el lockfile, los módulos y los tres recursos actuales del paquete: el icono de correo y las dos plantillas de configuración. La CI construye desde `src/backend/tdservice`.

Para Orchestrator, el [filtro específico de su Dockerfile](../../docker/orchestrator/Dockerfile.dockerignore) se aplica al build desde la raíz. Permite el manifiesto, los módulos y el `config.json` que usa el cargador actual. Ese archivo no debe contener credenciales; no se alteró el contrato de carga. Si se añade un recurso que la aplicación necesita en tiempo de ejecución, inclúyelo de forma explícita en el filtro correspondiente y comprueba que el paquete lo conserva.

En BuildKit local se probaron los dos contextos con `FROM scratch`, sin red y con archivos trampa sintéticos. Antes entraban 10 archivos ajenos en tdservice y 18 en Orchestrator; después no entró ninguno. Se conservaron los 376 insumos de tdservice y los 10 de Orchestrator. A partir de los contextos filtrados también se generaron ambos wheels sin red, con una configuración ficticia de Orchestrator. No se ejecutaron los Dockerfiles completos ni se certificaron imágenes publicadas.

## Portal web, API y enlaces de correo

- `BUSINESS_PORTAL_URL` apunta al portal web que abre el usuario, no a la API. En producción debe usar HTTPS. Los enlaces de aviso añaden `#aviso/…` a esa dirección.
- Si la web y la API tienen orígenes distintos, configura `CORS_ALLOWED_ORIGINS` con los orígenes públicos exactos de la web, separados por comas. Incluye el esquema y el puerto cuando no sea el predeterminado; no añadas rutas ni barra final. Este valor reemplaza la lista por defecto, no la amplía.
- En staging, comprueba los preflight de inicio de sesión y resolución del aviso. La respuesta `OPTIONS` y la respuesta efectiva deben permitir el origen previsto; una petición desde otro origen no debe recibir `Access-Control-Allow-Origin`. No uses `*` para dar por aprobada esta comprobación.
