CREATE TABLE IF NOT EXISTS config.school_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), singleton boolean NOT NULL DEFAULT true UNIQUE CHECK (singleton),
  locale varchar(20) NOT NULL DEFAULT 'ca-ES', time_zone varchar(80) NOT NULL DEFAULT 'Europe/Madrid',
  default_country_code char(2) NOT NULL DEFAULT 'ES', institutional_email_domain varchar(255) NOT NULL,
  teacher_code_strategy varchar(40) NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid NOT NULL, version integer NOT NULL DEFAULT 1 CHECK (version > 0)
);
