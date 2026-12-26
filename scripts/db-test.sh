#!/usr/bin/env bash
# Pembangun dan penguji database TERISOLASI (Postgres biasa + stub Supabase). TIDAK PERNAH untuk produksi.
# Pemakaian:  scripts/db-test.sh build | test | signature | recovery | baseline | upgrade | all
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
    # FINORA_MIGRATE_UPTO=0022 membangun baseline sebelum migrasi tertentu (untuk membandingkan dengan produksi yang belum menerapkannya)
    if [ -n "${FINORA_MIGRATE_UPTO:-}" ] && [ "$(basename "$f" | cut -c1-4)" -gt "$FINORA_MIGRATE_UPTO" ]; then continue; fi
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
    b=$(basename "$f"); case "$b" in stub_supabase.sql|seed_isolated.sql|fixture_activity.sql|post_upgrade_checks.sql) continue;; esac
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

baseline() { # bangun DB kosong sampai migrasi yang sudah diterapkan di produksi, lalu cocokkan ringkasan skema dengan referensi produksi
  ref=supabase/baseline/production_reference.txt
  upto=$(sed -n 's/^# applied_through=\([0-9]*\).*/\1/p' "$ref")
  [ -n "$upto" ] || die "applied_through tidak ditemukan di $ref"
  FINORA_TEST_DB="${DB}_base" FINORA_MIGRATE_UPTO="$upto" "$0" build >/dev/null || die "build baseline gagal"
  got=$(psql -X -At -d "${DB}_base" -f supabase/baseline/schema_signature_summary.sql)
  want=$(grep -v '^#' "$ref")
  if [ "$got" = "$want" ]; then echo "  LULUS  skema hasil migrasi 0001..$upto identik dengan referensi produksi (9 bagian)"; else
    echo "  GAGAL  skema berbeda dari referensi produksi:"; diff <(echo "$want") <(echo "$got") | sed 's/^/        /'; return 1; fi
}

upgrade() { # tes UPGRADE: DB berisi aktivitas nyata pada skema produksi (0022), lalu terapkan migrasi baru dan periksa integritas
  ref=supabase/baseline/production_reference.txt
  upto=$(sed -n 's/^# applied_through=\([0-9]*\).*/\1/p' "$ref")
  UP="${DB}_upgrade"
  echo "== Tes upgrade pada '$UP' (skema sampai $upto + aktivitas, lalu migrasi baru)"
  FINORA_TEST_DB="$UP" FINORA_MIGRATE_UPTO="$upto" "$0" build >/dev/null || die "build awal gagal"
  psql -X -q -v ON_ERROR_STOP=1 -d "$UP" -f supabase/tests/fixture_activity.sql >/dev/null || die "fixture aktivitas gagal"
  before=$(psql -X -At -d "$UP" -c "select count(*) from journal_entries")
  for f in $(ls $M/*.sql | sort); do
    [ "$(basename "$f" | cut -c1-4)" -gt "$upto" ] || continue
    psql -X -q -v ON_ERROR_STOP=1 -d "$UP" -f "$f" >/dev/null 2>"/tmp/finora_up_err.$$" || { echo "  GAGAL  migrasi $f pada DB berisi data"; cat "/tmp/finora_up_err.$$"; return 1; }
    echo "  diterapkan: $(basename "$f")"
  done
  after=$(psql -X -At -d "$UP" -c "select count(*) from journal_entries")
  [ "$before" = "$after" ] || { echo "  GAGAL  jumlah jurnal berubah oleh migrasi ($before -> $after)"; return 1; }
  bad=$(psql -X -At -F' ' -d "$UP" -f supabase/tests/post_upgrade_checks.sql | awk '$2 != "0" && $2 != "false" {print}')
  [ -z "$bad" ] && echo "  LULUS  data tidak berubah, integritas pascamigrasi bersih ($(psql -X -At -d "$UP" -c "select count(*) from inventory_movements") pergerakan, $after jurnal)" || { echo "  GAGAL  pemeriksaan integritas:"; echo "$bad"; return 1; }
  psql -X -q -d "$UP" -f supabase/tests/inventory_movement_guard.sql 2>&1 | grep -q ROLLBACK_OK && echo "  LULUS  tes penjaga pergerakan lulus pada DB hasil upgrade" || { echo "  GAGAL  tes penjaga pada DB hasil upgrade"; return 1; }
}

case "${1:-all}" in
  upgrade) upgrade;;
  baseline) baseline;;
  build) build;;
  test) run_tests;;
  signature) signature "${2:-/dev/stdout}";;
  recovery) recovery;;
  all) build && run_tests && recovery && baseline && upgrade;;
  *) die "perintah tidak dikenal: $1";;
esac
