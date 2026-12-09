-- ==============================================================================
-- SETUP DEMO: MEGA INTELLIGENCE NEXUS SDN BHD (3 CHECKPOINTS @ 10m RADIUS)
-- Sila jalankan skrip ini di Supabase Dashboard > SQL Editor > New Query > Run
-- ==============================================================================

-- 1. Pastikan jadual Patrol V2 wujud dalam Supabase
CREATE TABLE IF NOT EXISTS patrol_checkpoints (
  id TEXT PRIMARY KEY,
  post_id TEXT NOT NULL REFERENCES guard_posts(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  radius DOUBLE PRECISION NOT NULL DEFAULT 25.0,
  sequence INTEGER NOT NULL DEFAULT 1,
  required_tasks JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS patrol_runs (
  id TEXT PRIMARY KEY,
  guard_id TEXT NOT NULL REFERENCES guards(id) ON DELETE CASCADE,
  post_id TEXT NOT NULL REFERENCES guard_posts(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'IN_PROGRESS',
  start_time TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  end_time TIMESTAMPTZ,
  total_checkpoints INTEGER NOT NULL DEFAULT 0,
  completed_checkpoints INTEGER NOT NULL DEFAULT 0,
  notes TEXT
);

CREATE TABLE IF NOT EXISTS patrol_logs (
  id TEXT PRIMARY KEY,
  run_id TEXT NOT NULL REFERENCES patrol_runs(id) ON DELETE CASCADE,
  checkpoint_id TEXT NOT NULL REFERENCES patrol_checkpoints(id) ON DELETE CASCADE,
  guard_id TEXT NOT NULL REFERENCES guards(id) ON DELETE CASCADE,
  timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  distance_from_checkpoint DOUBLE PRECISION NOT NULL,
  is_within_geofence BOOLEAN NOT NULL DEFAULT TRUE,
  photo_base64 TEXT,
  tasks_completed JSONB NOT NULL DEFAULT '[]'::jsonb,
  notes TEXT
);

CREATE INDEX IF NOT EXISTS idx_patrol_checkpoints_post ON patrol_checkpoints(post_id, sequence ASC);
CREATE INDEX IF NOT EXISTS idx_patrol_runs_guard ON patrol_runs(guard_id);
CREATE INDEX IF NOT EXISTS idx_patrol_runs_post ON patrol_runs(post_id);
CREATE INDEX IF NOT EXISTS idx_patrol_logs_run ON patrol_logs(run_id);

-- Benarkan akses API (RLS Policies)
ALTER TABLE patrol_checkpoints ENABLE ROW LEVEL SECURITY;
ALTER TABLE patrol_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE patrol_logs ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'patrol_checkpoints' AND policyname = 'Allow public all checkpoints') THEN
    CREATE POLICY "Allow public all checkpoints" ON patrol_checkpoints FOR ALL USING (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'patrol_runs' AND policyname = 'Allow public all patrol_runs') THEN
    CREATE POLICY "Allow public all patrol_runs" ON patrol_runs FOR ALL USING (true);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'patrol_logs' AND policyname = 'Allow public all patrol_logs') THEN
    CREATE POLICY "Allow public all patrol_logs" ON patrol_logs FOR ALL USING (true);
  END IF;
END $$;

-- 2. Pos Mega Intelligence Nexus Sdn Bhd (Taman Equine, Seri Kembangan)
INSERT INTO guard_posts (id, name, latitude, longitude, radius, description)
VALUES (
  'POST-MIN',
  'Mega Intelligence Nexus Sdn Bhd',
  2.999350,
  101.674900,
  50.0,
  'No. 12A-1, Jalan Equine 10D, Taman Equine, 43300 Seri Kembangan, Selangor'
)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  latitude = EXCLUDED.latitude,
  longitude = EXCLUDED.longitude,
  radius = EXCLUDED.radius,
  description = EXCLUDED.description;

-- 3. 3 Checkpoint di Mega Intelligence Nexus Sdn Bhd (Radius 10 meter setiap satu)
INSERT INTO patrol_checkpoints (id, post_id, name, latitude, longitude, radius, sequence, required_tasks)
VALUES
  (
    'CP-MIN-01',
    'POST-MIN',
    'Office Depan',
    2.999350,
    101.674900,
    10.0,
    1,
    '["Verify front entrance lock & access door", "Check reception & visitor logbook", "Inspect front CCTV & alarm panel"]'::jsonb
  ),
  (
    'CP-MIN-02',
    'POST-MIN',
    'Office Belakang',
    2.999440,
    101.674900,
    10.0,
    2,
    '["Inspect rear exit door & padlock", "Check rear corridor lighting", "Verify emergency exit clear of obstruction"]'::jsonb
  ),
  (
    'CP-MIN-03',
    'POST-MIN',
    'Store',
    2.999395,
    101.674990,
    10.0,
    3,
    '["Verify store room padlock secured", "Check fire extinguisher & safety equipment", "Inspect electrical switchboard"]'::jsonb
  )
ON CONFLICT (id) DO UPDATE SET
  post_id = EXCLUDED.post_id,
  name = EXCLUDED.name,
  latitude = EXCLUDED.latitude,
  longitude = EXCLUDED.longitude,
  radius = EXCLUDED.radius,
  sequence = EXCLUDED.sequence,
  required_tasks = EXCLUDED.required_tasks;

-- 4. Assign kesemua 5 Officer (SG-101 hingga SG-105) ke Mega Intelligence Nexus Sdn Bhd
UPDATE guards
SET active_post_id = 'POST-MIN'
WHERE id IN ('SG-101', 'SG-102', 'SG-103', 'SG-104', 'SG-105');
