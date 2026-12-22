#!/usr/bin/env bash
# Uji kompatibilitas pada KLON produksi yang dipulihkan dari backup nyata (Phase 0 Final Review, Task 3).
# Tidak pernah menyentuh produksi: menolak DATABASE_URL, host Supabase/pooler/AWS, dan nama DB yang tidak berawalan finora_restore.
# Pemakaian (di server Postgres LOKAL/terisolasi tempat backup sudah dipulihkan ke DB 'finora_restore_YYYYMMDD'):
#   FINORA_RESTORE_DB=finora_restore_20261223 bash scripts/clone-compat.sh run
# Menghasilkan docs/reports/clone-compat-<db>.md berisi: pemeriksaan integritas sebelum/sesudah, snapshot sebelum/sesudah, dan diff.
# Jika tidak ada backup nyata, JANGAN menjalankan skrip ini dengan data sintetis dan mengklaim kompatibilitas produksi: status = BLOCKED.
set -euo pipefail
cd "$(dirname "$0")/.."
die() { echo "GAGAL: $*" >&2; exit 1; }
DB="${FINORA_RESTORE_DB:-}"
[ -n "$DB" ] || die "set FINORA_RESTORE_DB=finora_restore_<tanggal>"
case "$DB" in finora_restore*) ;; *) die "nama DB harus berawalan finora_restore (bukan $DB)";; esac
[ -z "${DATABASE_URL:-}" ] || die "DATABASE_URL terdeteksi; skrip ini sengaja tidak memakainya"
case "${PGHOST:-}" in *supabase*|*pooler*|*amazonaws*) die "PGHOST menunjuk layanan terkelola ($PGHOST); hanya server lokal/terisolasi";; esac
psql -X -q -d "$DB" -Atc "select 1 from pg_class where relname='journal_entries'" | grep -q 1 || die "DB $DB tidak berisi skema FINORA (backup belum dipulihkan?)"
OUT="docs/reports/clone-compat-$DB.md"; mkdir -p docs/reports; TMP=$(mktemp -d)
snap() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/clone_snapshot.sql > "$1" || die "snapshot gagal"; [ "$(wc -l < "$1")" -ge 20 ] || die "snapshot tidak lengkap"; }
checks() { psql -X -q -At -F '|' -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/post_upgrade_checks.sql || die "pemeriksaan integritas gagal"; }
applied() { psql -X -q -At -d "$DB" -c "select 1 from pg_proc where proname='guard_movement_write'" | grep -q 1; }
[ "${1:-}" = run ] || die "pemakaian: clone-compat.sh run"
applied && die "klon sudah memuat 0023+ ; pulihkan ulang backup bersih"
snap "$TMP/before.txt"; checks > "$TMP/checks_before.txt"
psql -X -q -d "$DB" -c "select current_setting('server_version') v" >/dev/null
for m in supabase/migrations/002[345]_*.sql; do
  echo "terapkan $m"; psql -X -q -v ON_ERROR_STOP=1 -d "$DB" -1 -f "$m"
done
snap "$TMP/after.txt"; checks > "$TMP/checks_after.txt"
{
  echo "# Laporan kompatibilitas klon: $DB"; echo; echo "Dibuat: $(date -u +%FT%TZ) (UTC). Migrasi diterapkan: 0023, 0024, 0025 (masing-masing satu transaksi)."; echo
  echo "## Pemeriksaan integritas sebelum"; echo '```'; cat "$TMP/checks_before.txt"; echo '```'
  echo "## Pemeriksaan integritas sesudah"; echo '```'; cat "$TMP/checks_after.txt"; echo '```'
  echo "## Perubahan snapshot data finansial (harus kosong)"; echo '```'; diff "$TMP/before.txt" "$TMP/after.txt" && echo "(identik)"; echo '```'
  echo "## Snapshot sesudah"; echo '```'; cat "$TMP/after.txt"; echo '```'
} > "$OUT"
if diff -q "$TMP/before.txt" "$TMP/after.txt" >/dev/null && ! grep -qE '\|(1|[2-9]|true|t)$' "$TMP/checks_after.txt"; then echo "LULUS: data identik dan integritas bersih. Laporan: $OUT"; else echo "GAGAL: lihat $OUT"; exit 1; fi
