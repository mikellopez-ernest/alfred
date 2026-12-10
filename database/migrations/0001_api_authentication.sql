-- Apply once after the canonical bootstrap, as alfred_owner (see api CLI).
CREATE TABLE auth.session_refresh_tokens (
    token_hash char(64) PRIMARY KEY,
    session_id uuid NOT NULL REFERENCES auth.sessions(id) ON DELETE CASCADE,
    csrf_token_hash char(64) NOT NULL,
    issued_at timestamptz NOT NULL DEFAULT now(),
    used_at timestamptz
);
CREATE INDEX ix_refresh_tokens_session ON auth.session_refresh_tokens(session_id);

CREATE TABLE auth.login_throttles (
    bucket_key char(64) PRIMARY KEY,
    window_started timestamptz NOT NULL,
    attempts integer NOT NULL CHECK (attempts > 0)
);

CREATE TABLE auth.google_login_challenges (
    nonce_hash char(64) PRIMARY KEY,
    expires_at timestamptz NOT NULL,
    used_at timestamptz
);
