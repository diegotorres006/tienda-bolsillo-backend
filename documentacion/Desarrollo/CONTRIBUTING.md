# 🛠️ Guía de Desarrollo Interno - Tienda Bolsillo

Este documento establece el flujo de trabajo obligatorio para el equipo de desarrollo. El cumplimiento de estas normas garantiza la integridad del código y la agilidad en los despliegues.

---

## 🏗️ Configuración del Entorno de Trabajo

### 1. Clonación del proyecto

Para mantener la independencia de las ramas de desarrollo, trabajamos mediante un modelo de **Fork**.

1. Realiza un `Fork` del repositorio central en GitLab hacia tu espacio de usuario.
2. Clona tu fork localmente y vincula el repositorio principal como `upstream`:

```bash
# Sustituye <TU_USUARIO> por tu nombre de usuario en GitLab
git clone https://gitlab.com/<TU_USUARIO>/tiendabolsillo.git
cd tiendabolsillo

# Vincular el repositorio central de la empresa
git remote add main-repo https://gitlab.com/Leo1690/tiendabolsillo.git

# Confirmar configuración de remotos
git remote -v

```

---

## 🔄 Flujo de Trabajo (Git Flow Interno)

### 1. Inicio de tareas

Toda nueva funcionalidad o corrección debe partir de la versión más reciente de `main`.

```bash
# Actualizar referencias locales
git fetch main-repo

# Crear rama de trabajo (Usar prefijos: feat/, fix/, refactor/)
git checkout -b feat/nombre-de-la-tarea main-repo/main

```

### 2. Commits y Estándares

Los mensajes de commit deben ser descriptivos. Se recomienda seguir la convención de _Conventional Commits_:
`tipo(alcance): descripción breve` (Ej: `feat(api): agregar endpoint de cotizaciones`).

### 3. Sincronización y Envío (Rebase)

Antes de subir cualquier cambio, es obligatorio realizar un `rebase` para mantener un historial lineal y evitar _merge commits_ innecesarios.

```bash
# Sincronizar con los últimos cambios de la empresa
git fetch main-repo
git rebase main-repo/main

# Subir cambios a tu fork personal
git push -u origin feat/nombre-de-la-tarea

```

### 4. Merge Request (MR)

Una vez subidos los cambios, abre un **Merge Request** en GitLab hacia la rama `main` del repositorio central. **Todo MR debe ser revisado y aprobado** por un par antes de su integración.

---

## 📂 Arquitectura del Repositorio

Es responsabilidad de cada desarrollador mantener el orden jerárquico del proyecto:

| Directorio                  | Descripción                                                    |
| --------------------------- | -------------------------------------------------------------- |
| `src/backend/tdservice/`    | **Core API:** Lógica de negocio principal y servicios FastAPI. |
| `src/backend/orchestrator/` | **Orquestador:** Gestión servicios. (**Obsoleto**)             |
| `src/tienda_bolsillo/`      | **Frontend:** Aplicación móvil multiplataforma (Flutter).      |
| `database/`                 | Definición de esquemas, migraciones y funciones PosgreSQL.     |
| `gitlab-ci/`                | Configuración de automatización y despliegue (CI/CD).          |
| `test/`                     | Suite de pruebas (**Obsoleto**)                                |
