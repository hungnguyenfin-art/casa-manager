#!/usr/bin/env bash
# Chạy schema + migrations + bộ test RLS trên một Postgres trống (không phải Supabase thật).
# Dùng: PGHOST=... PGPORT=... PGUSER=postgres ./supabase/tests/run_tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB=casa_rls_test
psql -v ON_ERROR_STOP=1 -q -c "drop database if exists $DB" -c "create database $DB"
for f in tests/00_supabase_stub.sql schema.sql migrations/*.sql tests/10_rls_test.sql; do
  echo "== $f"
  psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$f"
done
