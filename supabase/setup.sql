-- OdoLog database for your own Supabase project.
-- Paste the whole file into Supabase ▸ SQL Editor ▸ New query, then Run. Safe to run twice.
-- Every table is locked to its owner by row-level security (auth.uid() = user_id).

-- Fuel types the app knows.
DO $$ BEGIN
  CREATE TYPE public.fuel_type AS ENUM ('petrol', 'diesel', 'cng', 'electric');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Keeps updated_at current.
CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$;

-- Profiles -------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name text,
  default_city text DEFAULT 'delhi',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Vehicles -------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL,
  fuel_type public.fuel_type NOT NULL DEFAULT 'petrol',
  icon text NOT NULL DEFAULT 'car',
  make text,
  model_year integer,
  reg_number text,
  image_url text,
  insurance_expiry date,
  puc_expiry date,
  purchase_date date,
  purchase_price_inr numeric,
  is_guest boolean NOT NULL DEFAULT false,
  owner_name text,
  has_reserve boolean NOT NULL DEFAULT false,
  reserve_litres numeric,
  claimed_mileage_kmpl numeric,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS vehicles_user_idx ON public.vehicles(user_id);

-- Refuels --------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.refuels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id) ON DELETE CASCADE,
  refuel_date date NOT NULL DEFAULT CURRENT_DATE,
  amount_inr numeric(10,2) NOT NULL CHECK (amount_inr > 0),
  rate_per_litre numeric(10,2) NOT NULL CHECK (rate_per_litre > 0),
  litres numeric(10,3) NOT NULL CHECK (litres > 0),
  odo_km numeric(10,1),
  full_tank boolean NOT NULL DEFAULT true,
  notes text,
  fuel_subtype text,
  fuel_brand text,
  tank_state text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS refuels_vehicle_idx ON public.refuels(vehicle_id, refuel_date DESC);

-- Service logs ---------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.maintenance_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id) ON DELETE CASCADE,
  service_date date NOT NULL DEFAULT CURRENT_DATE,
  service_type text NOT NULL,
  odo_km numeric,
  cost_inr numeric,
  notes text,
  condition text,
  next_service_odo_km numeric,
  next_service_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS maintenance_vehicle_idx ON public.maintenance_logs(vehicle_id, service_date DESC);

-- Trips ----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.trips (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id) ON DELETE CASCADE,
  start_odo_km numeric,
  end_odo_km numeric,
  purpose text,
  tolls_inr numeric DEFAULT 0,
  notes text,
  trip_date date NOT NULL DEFAULT CURRENT_DATE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Access: signed-in users, own rows only ------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['vehicles', 'refuels', 'maintenance_logs', 'trips'] LOOP
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS "Own rows" ON public.%I', t);
    EXECUTE format('CREATE POLICY "Own rows" ON public.%I FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id)', t);
  END LOOP;
END $$;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.profiles TO authenticated;
GRANT ALL ON public.profiles TO service_role;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Own profile" ON public.profiles;
CREATE POLICY "Own profile" ON public.profiles FOR ALL USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

DROP TRIGGER IF EXISTS maintenance_updated_at ON public.maintenance_logs;
CREATE TRIGGER maintenance_updated_at BEFORE UPDATE ON public.maintenance_logs
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
DROP TRIGGER IF EXISTS trips_updated_at ON public.trips;
CREATE TRIGGER trips_updated_at BEFORE UPDATE ON public.trips
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- A profile row for every new user ------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO public.profiles (id, display_name)
  VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'display_name', split_part(NEW.email, '@', 1)))
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.update_updated_at_column() FROM PUBLIC, anon, authenticated;
