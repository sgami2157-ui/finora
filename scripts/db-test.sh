#!/usr/bin/env bash
# Pembangun dan penguji database TERISOLASI (Postgres biasa + stub Supabase). TIDAK PERNAH untuk produksi.
# Pemakaian:  scripts/db-test.sh build | test | signature | recovery | all
# Koneksi memakai variabel libpq standar (PGHOST, PGPORT, PGUSER, PGPASSWORD). Nama database harus diawali "finora_test".
set -uo pipefail
cd "$(dirname "$0")/.."
DB="${FINORA_TEST_DB:-finora_test}"
die() { echo "GAGAL: $*" >&2; exit 2; }
case "$DB" in finora_test*) ;; *) die "FINORA_TEST_DB harus diawali 'finora_test' (diberikan: $DB)";; esac
[ -z "${DATABASE_URL:-}" ] || die "DATABASE_URL terdeteksi; skrip ini sengaja tidak memakainya agar tidak menyentuh database nyata. Gunakan PGHOST/PGUSER untuk server uji lokal."
case "${PGHOST:-}" in *supabase*|*pooler*|*amazonaws*) die "PGHOST mengarah ke layanan terkelola (${PGHOST}); skrip ini hanya untuk Postgres uji terisolasi";; esac
P="psql -X -q -v ON_ERROR_STOP=1 -d $DB"
M=supabase/migrations

build() {
  echo "== Bangun database kosong '$DB' dari migrasi"
  dropdb --if-exists "$DB" >/dev/null 2>&1; createdb "$DB" || die "tidak bisa membuat database"
  $P -f supabase/tests/stub_supabase.sql || die "stub gagal"
  n=0
  for f in $(ls $M/*.sql | sort); do
    $P -f "$f" >/dev/null 2>"/tmp/finora_mig_err.$$" || { echo "MIGRASI GAGAL: $f"; cat "/tmp/finora_mig_err.$$"; exit 1; }
    n=$((n+1))
  done
  $P -f supabase/tests/seed_isolated.sql || die "seed gagal"
  echo "OK: $n migrasi diterapkan + seed uji"
}

run_tests() {
  echo "== Jalankan tes SQL (rollback-only) pada '$DB'"
  pass=0; fail=0; failed=""
  for f in $(ls supabase/tests/*.sql | sort); do
    b=$(basename "$f"); case "$b" in stub_supabase.sql|seed_isolated.sql) continue;; esac
    out=$(psql -X -q -d "$DB" -f "$f" 2>&1)
    if echo "$out" | grep -Eq 'ROLLBACK_OK|SEMUA TES RLS' && ! echo "$out" | grep -Eq 'LOLOS\(BUG\)|DITOLAK\(BUG\)|GAGAL:'; then
      pass=$((pass+1)); printf "  LULUS  %s\n" "$b"
    else
      fail=$((fail+1)); failed="$failed $b"; printf "  GAGAL  %s\n" "$b"; echo "$out" | head -6 | sed 's/^/        /'
    fi
  done
  echo "== Ringkasan tes SQL: $pass lulus, $fail gagal${failed:+ ($failed )}"
  [ "$fail" -eq 0 ]
}

signature() {
  out="${1:-/dev/stdout}"
  psql -X -At -d "$DB" -f supabase/baseline/schema_signature.sql > "$out" || die "signature gagal"
}

recovery() { # tes pemulihan: migrasi gagal di tengah tidak meninggalkan perubahan parsial
  echo "== Tes pemulihan (migrasi gagal harus rollback bersih) pada '$DB'"
  before=$(psql -X -At -d "$DB" -f supabase/baseline/schema_signature.sql | md5sum | cut -d' ' -f1)
  psql -X -q -d "$DB" >/dev/null 2>&1 <<'SQL'
begin;
create table zz_recovery_probe(id int);
alter table invoices add column zz_probe_col int;
create or replace function void_invoice(uuid, text, date) returns jsonb language sql as $$ select 'rusak'::jsonb $$;
select 1/0; -- gagal di tengah migrasi
commit;
SQL
  after=$(psql -X -At -d "$DB" -f supabase/baseline/schema_signature.sql | md5sum | cut -d' ' -f1)
  [ "$before" = "$after" ] && echo "  LULUS  skema identik setelah migrasi gagal (transaksi di-rollback)" || { echo "  GAGAL  skema berubah setelah migrasi gagal"; return 1; }
}

case "${1:-all}" in
  build) build;;
  test) run_tests;;
  signature) signature "${2:-/dev/stdout}";;
  recovery) recovery;;
  all) build && run_tests && recovery;;
  *) die "perintah tidak dikenal: $1";;
esac
