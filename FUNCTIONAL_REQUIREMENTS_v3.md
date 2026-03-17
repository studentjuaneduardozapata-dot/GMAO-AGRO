# GMAO Planta de Maíz — Requerimientos Funcionales
# Versión 3.0 — Análisis crítico aplicado (2026-03-16)

> **Stack:** React + Vite + TypeScript · PowerSync · SQLite (wa-sqlite + OPFS) · Supabase (Postgres)
>
> **Regla offline:** Solo INSERT y READ. UPDATE/DELETE bloqueados en UI cuando
> `powersync.connected === false`.
>
> **Convención de tablas:** Todas las tablas sincronizadas tienen `id uuid PK`,
> `created_at timestamptz`, `updated_at timestamptz`. Las tablas **[LOCAL]** solo
> viven en SQLite y nunca se sincronizan.
>
> **Principio de diseño:** El activo es el hub de la aplicación. El técnico
> siempre piensa en el equipo físico, no en el tipo de acción. Toda operación
> parte del detalle del activo.

---

## 1. VISIÓN GENERAL

GMAO para una planta de procesamiento y almacenamiento de maíz.
Uso diario por 1–4 técnicos y supervisores.

**Prioridades absolutas:**
1. Velocidad de registro: una acción completa en menos de 30 segundos.
2. Operación 100 % funcional sin conexión a internet.
3. Sincronización automática en segundo plano al recuperar la conexión.
4. Interfaz minimalista para uso en campo desde PC y Android.

---

## 2. USUARIOS (sin autenticación)

No existe login. Un "usuario" es solo un nombre que identifica quién actúa.

**Tabla:** `users`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | Generado en cliente |
| `name` | text NOT NULL UNIQUE | |
| `is_active` | boolean DEFAULT true | `false` = oculto en selectores, nunca eliminado |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Gestión:** solo desde el Panel de Administración.

**Uso en formularios:** selector que muestra únicamente usuarios con `is_active = true`.
Los campos `reported_by`, `resolved_by`, `completed_by` almacenan el **nombre
como texto en el momento del registro**, no una FK. Esto garantiza que los
registros históricos sean inmutables aunque se desactive un usuario.

---

## 3. PANEL DE ADMINISTRACIÓN

### 3.1 Acceso

Ícono de ajustes discreto (esquina superior derecha). Solicita un PIN de 4
dígitos. El PIN se almacena en `sync_meta` (clave `admin_pin`, default `"1234"`).

La pantalla del PIN no da pistas sobre si el dígito ingresado es correcto hasta
que se completan los 4 dígitos.

### 3.2 Secciones

| Sección | Acciones |
|---------|----------|
| **Usuarios** | Crear · Editar nombre · Desactivar (`is_active = false`) |
| **Áreas** | Crear · Editar · Eliminar (solo si `assets` no tiene filas con ese `area_id`) |
| **Categorías** | Crear · Editar · Eliminar (solo si `assets` no tiene filas con ese `category_id`) |
| **PIN** | Cambiar PIN (requiere ingresar el PIN actual primero) |
| **Base de datos** | "Limpiar datos locales" → confirmación de 2 pasos → borra SQLite y recarga |

---

## 4. ÁREAS

**Tabla:** `areas`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `code` | text NOT NULL UNIQUE | Máx. 10 caracteres, mayúsculas |
| `name` | text NOT NULL | |
| `sort_order` | integer NOT NULL DEFAULT 0 | Controla el orden en listados |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Seed:** Recepción, Pre-limpieza, Secado, Limpieza, Almacenamiento,
Ensacado, Báscula, Taller.

---

## 5. CATEGORÍAS DE ACTIVOS

**Tabla:** `asset_categories`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `name` | text NOT NULL | |
| `sort_order` | integer NOT NULL DEFAULT 0 | |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Seed (25 categorías):** Silos, Secadoras, Limpiadoras, Pre-limpiadoras,
Elevadores, Básculas, Báscula camionera, Báscula portátil, Clasificadoras,
Desgeminadoras, Hidropolichadores, Ensacadoras, Máquinas de coser, Tableros
de control, Tolvas de recibo, Despredadora, Transportadores de banda,
Montacargas, Elevadores de bulto (malacate), Elevadores de bultos (grillo),
Parrillas, Infraestructura, Motores, Componentes, Otros.

---

## 6. ACTIVOS

### 6.1 Tabla: `assets`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `name` | text NOT NULL | |
| `category_id` | uuid FK → asset_categories | ON DELETE RESTRICT |
| `area_id` | uuid FK → areas | ON DELETE RESTRICT |
| `parent_asset_id` | uuid FK → assets nullable | Máx. 1 nivel de anidamiento |
| `specs` | jsonb DEFAULT '[]' | Array de `{key: string, value: string}` |
| `image_url` | text nullable | URL de Supabase Storage o null |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Restricción de anidamiento:** un activo con `parent_asset_id != null` no puede
ser referenciado como `parent_asset_id` por otro activo. Máximo un nivel de
sub-activos. Esto se valida en la UI antes del INSERT.

### 6.2 Estado visual (semáforo) — SIEMPRE computado en runtime

**No se almacena en la base de datos.** Se calcula al renderizar cada activo
evaluando en SQLite local:

| Color | Query |
|-------|-------|
| 🔴 Rojo | `EXISTS (SELECT 1 FROM incidents WHERE asset_id=? AND status != 'cerrada')` **OR** `EXISTS (SELECT 1 FROM maintenance_tasks mt JOIN plan_assets pa ON pa.plan_id=mt.plan_id WHERE pa.asset_id=? AND mt.next_due_date < date('now') AND mt.status = 'pendiente')` |
| 🟡 Amarillo | (sin rojo) AND `EXISTS (... mt.next_due_date BETWEEN date('now') AND date('now','+7 days') AND mt.status='pendiente')` |
| 🟢 Verde | Ninguna de las condiciones anteriores |

### 6.3 Pantalla de detalle del activo (hub central del sistema)

Esta es la pantalla más importante. Contiene, en este orden:

1. **Header:** nombre del activo · badge de área · semáforo (color) · botón QR
2. **Foto** (si existe): proporción 16:9, tap → lightbox pantalla completa
3. **Specs:** acordeón colapsable con pares clave-valor
4. **Sub-activos:** lista compacta si `parent_asset_id IS NULL` (es padre)
5. **Incidencias activas:** máx. 5 filas con `status != 'cerrada'`, ordenadas por `reported_at DESC` + enlace "Ver todas"
6. **Tareas pendientes:** máx. 5 tareas de planes que incluyen este activo, ordenadas por `next_due_date ASC` + enlace "Ver todas"
7. **Acciones primarias (siempre visibles):**
   - Botón "Reportar falla" → `/incidents/new?asset_id=X` (activo pre-cargado)
   - Botón "Ejecutar mantenimiento" → lista de tareas pendientes para ese activo → seleccionar tarea → formulario de ejecución

### 6.4 Foto del activo

- Captura desde cámara o galería.
- Compresión inmediata: máx. 800×600 px, calidad 75 %, WebP (fallback JPEG), entrada máx. 20 MB.
- Almacenamiento: se guarda en OPFS con una ruta permanente (`opfs://photos/{uuid}.webp`).
  `image_url` en la tabla apunta a esta ruta OPFS hasta que se sincronice.
  Tras sync exitoso a Supabase Storage, `image_url` se actualiza a la URL remota.
- Lightbox: tap en la imagen → pantalla completa con fondo negro, swipe/tap para cerrar.

### 6.5 Código QR

- Generado en cliente (librería `qrcode.js`), sin conexión.
- Codifica únicamente el `id` (UUID) del activo.
- Visible e imprimible desde el botón QR del header del detalle.
- Escanear navega a `/assets/:id`.

---

## 7. INCIDENCIAS (Fallas)

### 7.1 Flujo de creación (objetivo: < 30 segundos)

Accesible desde:
- Botón "Reportar falla" en el detalle del activo (activo pre-cargado).
- Botón "+" en `/incidents` (requiere seleccionar activo).

**Pasos del formulario:**
1. Activo: pre-cargado si se viene del detalle; búsqueda por nombre o QR si no.
2. Tipo de falla (selector).
3. Quién reporta (selector de usuarios activos).
4. Descripción (textarea opcional).
5. Foto (opcional).
6. Guardar → INSERT inmediato en SQLite → sync en background.

Al guardar, `area_id` se copia del `area_id` actual del activo
(**snapshot** — no es una FK dinámica; si el activo se mueve de área después,
el incidente conserva el área original del momento del reporte).

### 7.2 Tabla: `incidents`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `asset_id` | uuid FK → assets ON DELETE RESTRICT | |
| `area_id` | uuid | Snapshot del área al momento del reporte |
| `type` | text CHECK IN ('mecanica','electrica','neumatica','hidraulica','otro') | |
| `reported_by` | text NOT NULL | Nombre copiado en el momento |
| `reported_at` | timestamptz NOT NULL DEFAULT now() | Editable por el usuario |
| `description` | text nullable | |
| `photo_url` | text nullable | OPFS path o URL remota |
| `status` | text CHECK IN ('abierta','en_progreso','cerrada') DEFAULT 'abierta' | |
| `resolved_by` | text nullable | Requerido al cerrar |
| `resolution_time` | text nullable | Texto libre. Requerido al cerrar |
| `closed_at` | timestamptz nullable | Auto-registrado al cerrar |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Nota sobre tipos:** se añade `hidraulica` y `otro` respecto a v2 para cubrir
casos reales no contemplados. Cuando `type = 'otro'`, `description` es obligatoria.

### 7.3 Regla de cierre

Al cambiar `status` a `cerrada`, la UI muestra un modal de cierre que solicita:
- `resolved_by` (selector, obligatorio)
- `resolution_time` (texto libre, obligatorio, e.g. "2h 30min")
- `closed_at` se registra automáticamente.

**Desde la pantalla de detalle de incidencia** se puede cambiar el estado:
`abierta → en_progreso → cerrada` (flujo lineal, sin retroceso).

---

## 8. PLANES DE MANTENIMIENTO

### 8.1 Tipos

| Tipo | Descripción |
|------|-------------|
| `unico` | Se ejecuta una sola vez. Las tareas quedan como `completada` permanentemente. |
| `preventivo` | Cada tarea recalcula `next_due_date` al completarse. |

### 8.2 Tabla: `maintenance_plans`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `title` | text NOT NULL | |
| `description` | text nullable | |
| `type` | text CHECK IN ('unico','preventivo') NOT NULL | |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

### 8.3 Tabla: `plan_assets` (tabla de unión)

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `plan_id` | uuid FK → maintenance_plans ON DELETE CASCADE | |
| `asset_id` | uuid FK → assets ON DELETE RESTRICT | |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Restricción única:** `UNIQUE(plan_id, asset_id)`.

### 8.4 Tabla: `maintenance_tasks`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `plan_id` | uuid FK → maintenance_plans ON DELETE CASCADE | |
| `description` | text NOT NULL | Descripción detallada. Puede incluir lista de pasos en texto. |
| `frequency_days` | integer nullable | Solo para planes `preventivo`. Requerido si type=preventivo. |
| `next_due_date` | date NOT NULL | |
| `status` | text CHECK IN ('pendiente','completada') DEFAULT 'pendiente' | Ver nota crítica |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

> **NOTA CRÍTICA — NO agregar `vencida` al enum de status:**
> Una tarea está vencida cuando `next_due_date < date('now') AND status = 'pendiente'`.
> Esta condición se evalúa **siempre en runtime** (en la query SQL o en el componente React).
> Almacenar `vencida` como valor requeriría un proceso de actualización periódica
> que generaría conflictos de sync con PowerSync. La condición computada es más
> robusta, siempre fresca, y sin costo de mantenimiento.

### 8.5 Tabla: `maintenance_logs`

| Campo | Tipo | Notas |
|-------|------|-------|
| `id` | uuid PK | |
| `task_id` | uuid FK → maintenance_tasks | |
| `asset_id` | uuid FK → assets | Activo específico intervenido en esta ejecución |
| `completed_by` | text NOT NULL | Nombre copiado en el momento |
| `notes` | text nullable | |
| `photo_url` | text nullable | OPFS path o URL remota |
| `completed_at` | timestamptz NOT NULL | Permite fecha retroactiva (el técnico eligió la fecha) |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

> `plan_id` fue eliminado: es derivable via `task_id → maintenance_tasks.plan_id`.
> Almacenarlo duplica información que puede desincronizarse.

**¿Qué `asset_id` va en el log cuando el plan tiene múltiples activos?**
El flujo de ejecución (sección 8.7) especifica que el técnico selecciona
el activo específico que intervino. Si intervino todos, crea un log por activo.

### 8.6 Lógica de fechas — estrategia schedule-anchored

> **Decisión de diseño:** se usa recálculo "schedule-anchored" (anclado al calendario
> original) en lugar de "execution-anchored" (anclado a hoy).
> Razón: si una tarea mensual se completa 5 días tarde cada mes, el calendario
> no debe derivar. El técnico puede ver que llegó tarde; el próximo ciclo
> mantiene la cadencia original.

**Al crear un plan:**
- El usuario elige una `start_date`. Default: fecha actual.
- Todas las tareas del plan reciben `next_due_date = start_date`.

**Al completar una tarea preventiva** (ver flujo en 8.7):
```
next_due_date = previous_next_due_date + frequency_days
status = 'pendiente'
```
Si `next_due_date` calculado ya es menor que hoy (porque hay varios períodos
de atraso acumulados), sumar `frequency_days` repetidamente hasta que
`next_due_date >= date('now')`.

**Al completar una tarea de plan único:**
```
status = 'completada'
-- next_due_date no se modifica
```

**Al agregar tareas nuevas a un plan existente:**
```
next_due_date = date('now') + frequency_days
-- Las tareas existentes no se tocan
```

### 8.7 Flujo de ejecución de tarea (especificación completa)

Este es el flujo más frecuente del sistema. Debe ser rápido y no tener ambigüedades.

**Entrada al flujo:**
- Desde pantalla "Hoy": tap en una tarea de la lista.
- Desde detalle del activo: tap en "Ejecutar mantenimiento" → seleccionar tarea.
- Desde detalle del plan: tap en "Ejecutar" en una tarea.

**Pasos del formulario de ejecución:**
1. **Header (solo lectura):** nombre del plan + descripción de la tarea.
2. **Activo intervenido:** si el plan tiene 1 activo → pre-cargado. Si tiene
   varios → selector obligatorio (mostrar lista de activos del plan).
3. **Quién ejecutó:** selector de usuarios activos (obligatorio).
4. **Fecha y hora de ejecución:** default ahora, editable (permite retroactiva).
5. **Notas:** textarea opcional.
6. **Foto:** opcional.
7. **Botón "Marcar como completada".**

**Al guardar:**
1. INSERT en `maintenance_logs`.
2. Si el plan es `preventivo`: UPDATE `maintenance_tasks` con nuevo `next_due_date`
   (schedule-anchored) y `status = 'pendiente'`.
3. Si el plan es `unico`: UPDATE `maintenance_tasks` con `status = 'completada'`.
4. Navegar de vuelta a la pantalla anterior.

---

## 9. PANTALLA "HOY" — Inicio (`/`)

Lista de trabajo del día, ordenada por prioridad:

| Prioridad | Contenido | Condición SQL | Visual |
|-----------|-----------|---------------|--------|
| 1 | Tareas vencidas | `next_due_date < date('now') AND status = 'pendiente'` | Fila roja |
| 2 | Tareas de hoy | `next_due_date = date('now') AND status = 'pendiente'` | Fila amarilla |
| 3 | Incidencias activas | `status IN ('abierta', 'en_progreso')` — máx. 5, + "Ver todas" | Fila roja |
| 4 | Tareas de esta semana | `next_due_date BETWEEN date('now','+1 day') AND date('now','+7 days') AND status='pendiente'` | Fila verde |

**Límite de incidencias en Hoy:** se muestran máximo 5, ordenadas por `reported_at DESC`.
Si hay más, aparece un enlace "Ver todas las incidencias abiertas (N)".
Esto evita que la pantalla se sature con incidencias antiguas no resueltas.

**Tap en una tarea** → entra directamente al flujo de ejecución (sección 8.7).
**Tap en una incidencia** → navega al detalle de la incidencia.

---

## 10. CRONOGRAMA (`/schedule`)

### 10.1 Vista semanal (tab por defecto)

7 días consecutivos. Cada día muestra una pastilla por cada tarea con
`next_due_date` igual a ese día. Color según estado (vencida/hoy/futura).
Tap en un día → modal con la lista completa de tareas de ese día.
Si el día es hoy, el modal también incluye las tareas vencidas.

### 10.2 Vista de planes preventivos (`/schedule/preventive`)

Lista de todos los planes de tipo `preventivo`, agrupados por categoría
de activo (acordeón colapsable). Cada plan muestra:

- Título (enlace al detalle del plan).
- Activos vinculados: hasta 2 nombres; si hay más → "+N más".
- Fechas `next_due_date` únicas de sus tareas con color:
  - 🔴 Vencida: `next_due_date < today`
  - 🟡 Hoy o mañana
  - 🟢 Futura
  - ⚫ Tarea `completada` (plan único ya ejecutado)
- Botones: Editar · Eliminar (con confirmación de 1 paso).

---

## 11. HISTORIAL (`/history`)

Vista unificada de `maintenance_logs` + `incidents` cerradas, ordenados
cronológicamente.

**Filtros (combinables):**
- Por activo (búsqueda por nombre)
- Por área
- Por tipo: `mantenimiento` / `falla`
- Por rango de fechas

El historial nunca se elimina ni expira automáticamente.

---

## 12. ESCANEO QR

Botón flotante (FAB) disponible en la pantalla "Hoy" y en "Activos".
**No ocupa un slot en la navegación principal.**

Flujo: abrir cámara → leer UUID → navegar a `/assets/:id`.
Opera sin conexión.

---

## 13. MODELO DE DATOS COMPLETO

### 13.1 Tablas sincronizadas

```sql
-- Áreas
CREATE TABLE areas (
  id uuid PRIMARY KEY,
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Categorías
CREATE TABLE asset_categories (
  id uuid PRIMARY KEY,
  name text NOT NULL,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Activos
CREATE TABLE assets (
  id uuid PRIMARY KEY,
  name text NOT NULL,
  category_id uuid NOT NULL REFERENCES asset_categories ON DELETE RESTRICT,
  area_id uuid NOT NULL REFERENCES areas ON DELETE RESTRICT,
  parent_asset_id uuid REFERENCES assets ON DELETE RESTRICT,
  specs jsonb NOT NULL DEFAULT '[]',
  image_url text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Planes
CREATE TABLE maintenance_plans (
  id uuid PRIMARY KEY,
  title text NOT NULL,
  description text,
  type text NOT NULL CHECK (type IN ('unico', 'preventivo')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Plan ↔ Activos (tabla de unión)
CREATE TABLE plan_assets (
  id uuid PRIMARY KEY,
  plan_id uuid NOT NULL REFERENCES maintenance_plans ON DELETE CASCADE,
  asset_id uuid NOT NULL REFERENCES assets ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (plan_id, asset_id)
);

-- Tareas
CREATE TABLE maintenance_tasks (
  id uuid PRIMARY KEY,
  plan_id uuid NOT NULL REFERENCES maintenance_plans ON DELETE CASCADE,
  description text NOT NULL,
  frequency_days integer,  -- NULL para planes 'unico'
  next_due_date date NOT NULL,
  status text NOT NULL CHECK (status IN ('pendiente', 'completada')) DEFAULT 'pendiente',
  -- NUNCA agregar 'vencida': se computa como next_due_date < CURRENT_DATE AND status='pendiente'
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Incidencias
CREATE TABLE incidents (
  id uuid PRIMARY KEY,
  asset_id uuid NOT NULL REFERENCES assets ON DELETE RESTRICT,
  area_id uuid NOT NULL,  -- snapshot, no FK dinámica
  type text NOT NULL CHECK (type IN ('mecanica', 'electrica', 'neumatica', 'hidraulica', 'otro')),
  reported_by text NOT NULL,
  reported_at timestamptz NOT NULL DEFAULT now(),
  description text,
  photo_url text,
  status text NOT NULL CHECK (status IN ('abierta', 'en_progreso', 'cerrada')) DEFAULT 'abierta',
  resolved_by text,
  resolution_time text,
  closed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT cerrada_requires_resolver CHECK (
    status != 'cerrada' OR (resolved_by IS NOT NULL AND resolution_time IS NOT NULL)
  )
);

-- Logs de ejecución
CREATE TABLE maintenance_logs (
  id uuid PRIMARY KEY,
  task_id uuid NOT NULL REFERENCES maintenance_tasks,
  asset_id uuid NOT NULL REFERENCES assets ON DELETE RESTRICT,
  -- plan_id eliminado: derivable via task_id → maintenance_tasks.plan_id
  completed_by text NOT NULL,
  notes text,
  photo_url text,
  completed_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Usuarios
CREATE TABLE users (
  id uuid PRIMARY KEY,
  name text NOT NULL UNIQUE,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
```

### 13.2 Tablas locales [LOCAL] — solo SQLite

```sql
-- Configuración local (incluye PIN de admin)
CREATE TABLE sync_meta (
  key text PRIMARY KEY,
  value text NOT NULL
);
-- Seed: INSERT INTO sync_meta VALUES ('admin_pin', '1234');

-- Cola de archivos pendientes de sincronización
CREATE TABLE offline_files (
  id text PRIMARY KEY,             -- uuid como texto
  opfs_path text NOT NULL,         -- Ruta en Origin Private File System: 'photos/{uuid}.webp'
                                   -- NUNCA un blob:// URL (session-specific, no persiste)
  remote_url text,                 -- URL Supabase Storage tras sync exitoso
  entity_type text NOT NULL,       -- 'asset' | 'incident' | 'maintenance_log'
  entity_id text NOT NULL,         -- UUID del registro al que pertenece
  synced integer NOT NULL DEFAULT 0,  -- 0 = pendiente, 1 = sincronizado (SQLite no tiene boolean nativo)
  created_at text NOT NULL         -- ISO 8601
);
```

---

## 14. NAVEGACIÓN

### 14.1 Navegación principal (4 ítems)

| Tab | Ruta | Contenido |
|-----|------|-----------|
| Hoy | `/` | Tareas del día y fallas activas |
| Activos | `/assets` | Búsqueda y listado por área/categoría |
| Cronograma | `/schedule` | Vista semanal + planes preventivos |
| Historial | `/history` | Logs y fallas cerradas |

**Botón flotante (FAB):** escanear QR. Disponible en todas las pantallas.
No ocupa slot de navegación.

**Acceso al admin:** ícono de ajustes en el header superior derecho. No en el nav.

### 14.2 Rutas

```
/                          → Hoy (pantalla de inicio)
/assets                    → Listado y búsqueda de activos
/assets/new                → Crear activo
/assets/:id                → Detalle del activo (hub central)
/assets/:id/edit           → Editar activo
/incidents                 → Listado de todas las incidencias
/incidents/new             → Nueva incidencia (?asset_id= precarga el activo)
/incidents/:id             → Detalle de incidencia
/schedule                  → Vista semanal (default) + tab planes preventivos
/schedule/new-plan         → Crear plan
/schedule/plan/:id         → Detalle del plan
/schedule/plan/:id/edit    → Editar plan
/history                   → Historial unificado
/admin                     → Panel de administración (requiere PIN)
/scan                      → Lector QR (también disponible como FAB)
```

---

## 15. COMPORTAMIENTO OFFLINE

| Operación | Online | Offline |
|-----------|--------|---------|
| INSERT cualquier entidad | ✅ | ✅ UUID generado en cliente |
| READ / búsqueda / listados | ✅ | ✅ SQLite local |
| UPDATE cualquier registro | ✅ | ❌ Botones ocultos/disabled con tooltip |
| DELETE cualquier registro | ❌ (no existe como acción de campo) | ❌ |
| Escanear QR | ✅ | ✅ |
| Generar / ver QR | ✅ | ✅ |
| Fotos: captura y almacenamiento | ✅ OPFS | ✅ OPFS |
| Fotos: subida a Supabase Storage | ✅ inmediato | ⏳ Cola → sync al reconectar |

**Indicador de estado de conexión:** badge visible pero discreto en el header
(`● Sincronizado` / `● Sin conexión`). No debe ser alarmista.

---

## 16. REGLAS DE INTEGRIDAD

### Restricciones de eliminación
- **Área:** solo si no tiene activos con ese `area_id`.
- **Categoría:** solo si no tiene activos con ese `category_id`.
- **Plan:** se elimina en cascade junto con sus `plan_assets` y `maintenance_tasks`. Los `maintenance_logs` existentes conservan el `task_id` como referencia histórica (orphan permitido en logs).
- **Activo:** no se puede eliminar si tiene incidencias con `status != 'cerrada'`.
- **Usuario:** nunca se elimina. Se desactiva con `is_active = false`.

### Restricción de `cerrada` en incidencias
Un UPDATE a `status = 'cerrada'` requiere que `resolved_by IS NOT NULL AND resolution_time IS NOT NULL`. Esto se valida tanto en la UI como con el CHECK constraint en Postgres.

### Integridad referencial
Todas las FK usan `ON DELETE RESTRICT` salvo donde se especifica CASCADE.

---

## APÉNDICE — Funcionalidades diferidas a v2

| Funcionalidad | Motivo |
|---------------|--------|
| Dashboard analítico / resumen periódico | Queries agregadas complejas; no es flujo operativo diario |
| Notificaciones push del sistema operativo | Poco confiables en PWA Android; el semáforo y la pantalla Hoy cubren el caso |
| Vista mensual calendario | Vista semanal + Hoy cubre el 95 % del uso |
| Sub-pasos de tarea (`task_steps`) | El campo `description` con texto largo es funcionalmente equivalente para v1 |
| Exportación PDF de informes | Requiere librería adicional y diseño de plantilla |
