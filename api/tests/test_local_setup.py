"""Private local configuration generation preserves existing secrets on rerun."""

import stat

from dotenv import dotenv_values
from psycopg.conninfo import conninfo_to_dict

from app import cli


def test_local_setup_is_private_and_idempotent(tmp_path, monkeypatch):
    monkeypatch.setattr(cli, "API_ROOT", tmp_path)
    (tmp_path / ".env.example").write_text("ALFRED_DATABASE_URL=\nALFRED_DEV_TEACHER_EMAIL=\n")
    cli.initialize_dev("example_developer@iernestlluch.cat")
    before = (tmp_path / ".env").read_bytes()
    key = (tmp_path / ".secrets/jwt_signing_key").read_bytes()
    values = dotenv_values(tmp_path / ".env")
    assert values["ALFRED_DEV_TEACHER_EMAIL"] == "example_developer@iernestlluch.cat"
    connection = conninfo_to_dict(values["ALFRED_DATABASE_URL"])
    assert connection["user"] == "alfred_app"
    assert connection["port"] == "55432"
    assert len(key.strip()) >= 64
    assert stat.S_IMODE((tmp_path / ".env").stat().st_mode) == 0o600
    assert stat.S_IMODE((tmp_path / ".secrets").stat().st_mode) == 0o700
    cli.initialize_dev("example_developer@iernestlluch.cat")
    assert (tmp_path / ".env").read_bytes() == before
    assert (tmp_path / ".secrets/jwt_signing_key").read_bytes() == key
