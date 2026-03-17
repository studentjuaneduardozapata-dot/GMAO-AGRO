-- ============================================================
-- GMAO AGRO — Supabase setup completo
-- Ejecutar en el SQL Editor de Supabase en este orden:
--   1. Tablas + índices + triggers
--   2. Datos semilla (áreas y categorías)
--   3. Row Level Security
--   4. Publicación para PowerSync
--   5. Storage bucket para fotos
-- ============================================================


-- ============================================================
-- 1. EXTENSIONES
-- ============================================================
CREATE EXTENSION IF NOT EXISTS "pgcrypto";   -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS "moddatetime"; -- updated_at automático


-- ============================================================
-- 2. FUNCIÓN HELPER updated_at
-- ============================================================
CREATE OR REPLACE FUNCTION trigger_set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- ============================================================
-- 3. TABLAS
-- ============================================================

-- areas
CREATE TABLE IF NOT EXISTS public.areas (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code        TEXT NOT NULL UNIQUE,
  name        TEXT NOT NULL,
  sort_order  INTEGER NOT NULL DEFAULT 0,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- asset_categories
CREATE TABLE IF NOT EXISTS public.asset_categories (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name        TEXT NOT NULL UNIQUE,
  sort_order  INTEGER NOT NULL DEFAULT 0,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- users  (sin auth — solo directorio de nombres para snapshots)
CREATE TABLE IF NOT EXISTS public.users (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name        TEXT NOT NULL,
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- assets
CREATE TABLE IF NOT EXISTS public.assets (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name             TEXT NOT NULL,
  category_id      UUID NOT NULL REFERENCES public.asset_categories(id) ON DELETE RESTRICT,
  area_id          UUID NOT NULL REFERENCES public.areas(id) ON DELETE RESTRICT,
  parent_asset_id  UUID REFERENCES public.assets(id) ON DELETE SET NULL,
  specs            JSONB,
  image_url        TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- maintenance_plans
CREATE TABLE IF NOT EXISTS public.maintenance_plans (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title       TEXT NOT NULL,
  description TEXT,
  type        TEXT NOT NULL CHECK (type IN ('unico', 'preventivo')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- plan_assets  (relación N:M entre plans y assets)
CREATE TABLE IF NOT EXISTS public.plan_assets (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id    UUID NOT NULL REFERENCES public.maintenance_plans(id) ON DELETE CASCADE,
  asset_id   UUID NOT NULL REFERENCES public.assets(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (plan_id, asset_id)
);

-- maintenance_tasks
CREATE TABLE IF NOT EXISTS public.maintenance_tasks (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id        UUID NOT NULL REFERENCES public.maintenance_plans(id) ON DELETE CASCADE,
  description    TEXT NOT NULL,
  frequency_days INTEGER CHECK (frequency_days IS NULL OR frequency_days > 0),
  next_due_date  DATE NOT NULL,
  status         TEXT NOT NULL DEFAULT 'pendiente' CHECK (status IN ('pendiente', 'completada')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- incidents
CREATE TABLE IF NOT EXISTS public.incidents (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  asset_id        UUID NOT NULL REFERENCES public.assets(id) ON DELETE RESTRICT,
  area_id         UUID NOT NULL REFERENCES public.areas(id) ON DELETE RESTRICT,
  type            TEXT NOT NULL CHECK (type IN ('mecanica', 'electrica', 'neumatica', 'hidraulica', 'otro')),
  reported_by     TEXT NOT NULL,
  reported_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  description     TEXT,
  photo_url       TEXT,
  status          TEXT NOT NULL DEFAULT 'abierta' CHECK (status IN ('abierta', 'en_progreso', 'cerrada')),
  resolved_by     TEXT,
  resolution_time TEXT,
  closed_at       TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  -- Si el estado es 'cerrada', resolved_by es obligatorio
  CONSTRAINT cerrada_requires_resolver CHECK (
    status != 'cerrada' OR (resolved_by IS NOT NULL AND resolved_by != '')
  )
);

-- maintenance_logs
CREATE TABLE IF NOT EXISTS public.maintenance_logs (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  task_id      UUID NOT NULL REFERENCES public.maintenance_tasks(id) ON DELETE CASCADE,
  asset_id     UUID NOT NULL REFERENCES public.assets(id) ON DELETE RESTRICT,
  completed_by TEXT NOT NULL,
  notes        TEXT,
  photo_url    TEXT,
  completed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ============================================================
-- 4. ÍNDICES
-- ============================================================
CREATE INDEX IF NOT EXISTS idx_assets_area_id          ON public.assets(area_id);
CREATE INDEX IF NOT EXISTS idx_assets_category_id      ON public.assets(category_id);
CREATE INDEX IF NOT EXISTS idx_assets_parent_id        ON public.assets(parent_asset_id);

CREATE INDEX IF NOT EXISTS idx_plan_assets_plan_id     ON public.plan_assets(plan_id);
CREATE INDEX IF NOT EXISTS idx_plan_assets_asset_id    ON public.plan_assets(asset_id);

CREATE INDEX IF NOT EXISTS idx_tasks_plan_id           ON public.maintenance_tasks(plan_id);
CREATE INDEX IF NOT EXISTS idx_tasks_next_due_date     ON public.maintenance_tasks(next_due_date);
CREATE INDEX IF NOT EXISTS idx_tasks_status            ON public.maintenance_tasks(status);

CREATE INDEX IF NOT EXISTS idx_incidents_asset_id      ON public.incidents(asset_id);
CREATE INDEX IF NOT EXISTS idx_incidents_status        ON public.incidents(status);
CREATE INDEX IF NOT EXISTS idx_incidents_reported_at   ON public.incidents(reported_at DESC);

CREATE INDEX IF NOT EXISTS idx_logs_task_id            ON public.maintenance_logs(task_id);
CREATE INDEX IF NOT EXISTS idx_logs_asset_id           ON public.maintenance_logs(asset_id);
CREATE INDEX IF NOT EXISTS idx_logs_completed_at       ON public.maintenance_logs(completed_at DESC);


-- ============================================================
-- 5. TRIGGERS updated_at
-- ============================================================
CREATE OR REPLACE TRIGGER set_updated_at_areas
  BEFORE UPDATE ON public.areas
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_asset_categories
  BEFORE UPDATE ON public.asset_categories
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_users
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_assets
  BEFORE UPDATE ON public.assets
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_maintenance_plans
  BEFORE UPDATE ON public.maintenance_plans
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_plan_assets
  BEFORE UPDATE ON public.plan_assets
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_maintenance_tasks
  BEFORE UPDATE ON public.maintenance_tasks
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_incidents
  BEFORE UPDATE ON public.incidents
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();

CREATE OR REPLACE TRIGGER set_updated_at_maintenance_logs
  BEFORE UPDATE ON public.maintenance_logs
  FOR EACH ROW EXECUTE FUNCTION trigger_set_updated_at();


-- ============================================================
-- 6. DATOS SEMILLA — Áreas de la planta
-- ============================================================
INSERT INTO public.areas (code, name, sort_order) VALUES
  ('REC',  'Recepción de Materia Prima',       1),
  ('LIM',  'Limpieza y Clasificación',          2),
  ('SEC',  'Secado',                            3),
  ('ALM',  'Almacenamiento en Silos',           4),
  ('MOL',  'Molienda',                          5),
  ('MIX',  'Mezcla y Formulación',              6),
  ('ENF',  'Enfriamiento',                      7),
  ('EMP',  'Embolsado y Empaque',               8)
ON CONFLICT (code) DO NOTHING;


-- ============================================================
-- 7. DATOS SEMILLA — Categorías de activos
-- ============================================================
INSERT INTO public.asset_categories (name, sort_order) VALUES
  -- Equipos principales
  ('Elevador de cangilones',    1),
  ('Transportador de cadena',   2),
  ('Transportador de tornillo', 3),
  ('Banda transportadora',      4),
  -- Proceso
  ('Secador rotativo',          5),
  ('Secador de lecho fluidizado',6),
  ('Molino de martillos',       7),
  ('Molino de rodillos',        8),
  ('Mezcladora horizontal',     9),
  ('Zaranda vibratoria',        10),
  ('Limpiadora de granos',      11),
  -- Almacenamiento
  ('Silo metálico',             12),
  ('Tolva de recepción',        13),
  ('Depósito de líquidos',      14),
  -- Servicios
  ('Compresor de aire',         15),
  ('Caldera / generador vapor', 16),
  ('Enfriador',                 17),
  ('Grupo electrógeno',         18),
  -- Embolsado
  ('Embolsadora automática',    19),
  ('Cosedora de sacos',         20),
  ('Paletizadora',              21),
  -- Eléctrico / control
  ('Tablero eléctrico',         22),
  ('Variador de frecuencia',    23),
  ('PLC / sistema de control',  24),
  -- Otros
  ('Otro',                      25)
ON CONFLICT (name) DO NOTHING;


-- ============================================================
-- 8. ROW LEVEL SECURITY
-- Estrategia: acceso total para el anon key (dispositivos de planta
-- sin login individual). Ajustar si se añade autenticación.
-- ============================================================
ALTER TABLE public.areas               ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.asset_categories    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users               ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assets              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.maintenance_plans   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.plan_assets         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.maintenance_tasks   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.incidents           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.maintenance_logs    ENABLE ROW LEVEL SECURITY;

-- Política: anon puede leer y escribir todo
-- (En producción restringir por rol o device token)
CREATE POLICY "anon_all_areas"             ON public.areas             FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_asset_categories"  ON public.asset_categories  FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_users"             ON public.users             FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_assets"            ON public.assets            FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_maintenance_plans" ON public.maintenance_plans FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_plan_assets"       ON public.plan_assets       FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_maintenance_tasks" ON public.maintenance_tasks FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_incidents"         ON public.incidents         FOR ALL TO anon USING (true) WITH CHECK (true);
CREATE POLICY "anon_all_maintenance_logs"  ON public.maintenance_logs  FOR ALL TO anon USING (true) WITH CHECK (true);


-- ============================================================
-- 9. PUBLICACIÓN PARA POWERSYNC
-- PowerSync requiere una publicación de replicación lógica
-- que incluya todas las tablas a sincronizar.
-- ============================================================
-- Primero asegurarse de que la replicación lógica esté activa.
-- En Supabase esto ya está habilitado por defecto.

DROP PUBLICATION IF EXISTS powersync;

CREATE PUBLICATION powersync FOR TABLE
  public.areas,
  public.asset_categories,
  public.users,
  public.assets,
  public.maintenance_plans,
  public.plan_assets,
  public.maintenance_tasks,
  public.incidents,
  public.maintenance_logs;


-- ============================================================
-- 10. STORAGE BUCKET PARA FOTOS
-- ============================================================
-- Crear el bucket (si no existe via Dashboard de Supabase)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'gmao-photos',
  'gmao-photos',
  false,                           -- privado; las URLs se generan con signed URLs
  5242880,                         -- 5 MB por archivo
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

-- Política de acceso al storage para anon
CREATE POLICY "anon_upload_photos"
  ON storage.objects FOR INSERT TO anon
  WITH CHECK (bucket_id = 'gmao-photos');

CREATE POLICY "anon_read_photos"
  ON storage.objects FOR SELECT TO anon
  USING (bucket_id = 'gmao-photos');

CREATE POLICY "anon_delete_photos"
  ON storage.objects FOR DELETE TO anon
  USING (bucket_id = 'gmao-photos');
