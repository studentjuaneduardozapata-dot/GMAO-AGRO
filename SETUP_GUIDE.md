# GMAO AGRO — Guía de configuración

Pasos para dejar el proyecto conectado a Supabase + PowerSync y funcionando de extremo a extremo.

---

## Requisitos previos

| Herramienta | Versión mínima |
|---|---|
| Node.js | 20 |
| Bun | 1.x |
| Cuenta Supabase | — |
| Cuenta PowerSync | — |

---

## 1. Clonar e instalar dependencias

```bash
cd gmao
bun install
```

---

## 2. Crear proyecto en Supabase

1. Ve a [supabase.com](https://supabase.com) → **New project**.
2. Elige región más cercana a la planta.
3. Guarda la contraseña de la base de datos (la necesitarás para PowerSync).

---

## 3. Ejecutar el SQL de configuración

1. En el dashboard de Supabase → **SQL Editor** → **New query**.
2. Pega el contenido completo de `SUPABASE_SETUP.sql` (en la raíz del repo).
3. Haz clic en **Run**.

Esto crea:
- Las 9 tablas con índices, triggers y constraints.
- 8 áreas y 25 categorías de activos (datos semilla).
- Row Level Security con acceso total para el anon key.
- La publicación `powersync` para replicación lógica.
- El bucket `gmao-photos` en Storage.

---

## 4. Obtener credenciales de Supabase

En el dashboard de Supabase → **Project Settings** → **API**:

| Variable | Dónde encontrarla |
|---|---|
| `VITE_SUPABASE_URL` | Project URL (ej: `https://xxxx.supabase.co`) |
| `VITE_SUPABASE_ANON_KEY` | `anon` `public` key |

---

## 5. Configurar PowerSync

### 5a. Crear instancia PowerSync

1. Ve a [powersync.com](https://powersync.com) → **New instance**.
2. En el paso de conexión a base de datos:
   - **Host**: el host de tu Supabase (Project Settings → Database → Host)
   - **Port**: `5432`
   - **Database**: `postgres`
   - **User**: `postgres`
   - **Password**: la contraseña del proyecto Supabase
3. Espera a que se establezca la conexión.

### 5b. Cargar sync rules

1. En el dashboard de PowerSync → **Sync Rules** → **Edit**.
2. Pega el contenido del archivo `sync-rules.yaml` (en la raíz del repo).
3. Haz clic en **Save & Deploy**.

### 5c. Obtener el endpoint de PowerSync

En el dashboard de PowerSync → tu instancia → copia la URL del servicio.

Ejemplo: `https://xxxxx.powersync.journeyapps.com`

---

## 6. Crear el archivo `.env`

Copia `.env.example` a `.env` en la carpeta `gmao/`:

```bash
cp gmao/.env.example gmao/.env
```

Rellena los valores:

```env
VITE_SUPABASE_URL=https://xxxx.supabase.co
VITE_SUPABASE_ANON_KEY=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...
VITE_POWERSYNC_URL=https://xxxxx.powersync.journeyapps.com
```

---

## 7. Arrancar en desarrollo

```bash
cd gmao
bun run dev
```

Abre `http://localhost:5173` en Chrome (o Chromium). Al cargar por primera vez:

1. En DevTools → **Application** → **Storage** → **Origin Private File System** deberías ver `gmao.db`.
2. En la barra inferior de la app debería aparecer el dot de estado **verde** (conectado).

> **Nota:** OPFS + SharedArrayBuffer requieren headers COOP/COEP. El `vite.config.ts` ya los configura para desarrollo.

---

## 8. Compilar para producción

```bash
cd gmao
bun run build
```

El output queda en `gmao/dist/`. Sirve la carpeta con cualquier servidor estático que soporte HTTPS y los headers:

```
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
```

---

## 9. Primer uso de la app

### Agregar usuarios
1. Ve a **Ajustes** (ícono de engranaje en la cabecera) → introduce el PIN `1234`.
2. Sección **Usuarios** → crea los operarios de la planta.

### Cambiar el PIN de administrador
En **Ajustes** → sección **PIN** → introduce el nuevo PIN y guarda.

### Agregar activos
1. Ir a la pestaña **Activos** → botón `+`.
2. Completar: nombre, categoría, área, activo padre (opcional), especificaciones técnicas, foto.

### Crear un plan de mantenimiento
1. Ir a la pestaña **Cronograma** → botón `+`.
2. Tipo **Preventivo**: requiere frecuencia en días por tarea.
3. Tipo **Único**: la tarea se marca como completada al ejecutarse.

### Escanear activos
La pestaña **Escanear** abre la cámara y lee códigos QR. El QR debe contener el UUID del activo (puedes imprimirlos desde el detalle de cada activo → botón **Imprimir QR**).

---

## 10. Resolución de problemas

| Síntoma | Causa probable | Solución |
|---|---|---|
| Pantalla en blanco + `column.text is not a function` | Versión vieja de schema.ts con `column.text()` | Ya corregido: `column.text` sin paréntesis |
| `SharedArrayBuffer is not defined` | Faltan headers COOP/COEP en producción | Añadir headers al servidor |
| Dot de estado siempre gris (sin conexión) | `.env` mal configurado o URL de PowerSync incorrecta | Verificar variables de entorno |
| `uploadData error: 401` | Anon key incorrecto o RLS bloqueando | Verificar `VITE_SUPABASE_ANON_KEY` y políticas RLS |
| Fotos no se sincronizan | Bucket `gmao-photos` no creado | Re-ejecutar la sección 10 del `SUPABASE_SETUP.sql` |
| `publication "powersync" does not exist` | La publicación no se creó | Re-ejecutar la sección 9 del `SUPABASE_SETUP.sql` |

---

## Variables de entorno (referencia)

| Variable | Descripción |
|---|---|
| `VITE_SUPABASE_URL` | URL del proyecto Supabase |
| `VITE_SUPABASE_ANON_KEY` | Clave pública anon de Supabase |
| `VITE_POWERSYNC_URL` | URL del servicio PowerSync |
