#!/bin/bash
# DB를 처음부터 다시 만들고, 모든 쿼리를 실행해 결과를 results/ 에 저장한다.
# 사용법: ./run.sh
set -euo pipefail
export LC_ALL=en_US.UTF-8
cd "$(dirname "$0")"

DB=library.db
OUT=results
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

rm -f "$DB"
mkdir -p "$OUT"
rm -f "$OUT"/[QB][0-9]*.txt "$OUT"/00_row_counts.txt

# 한글은 화면에서 2칸을 차지하므로 sqlite3의 표(box) 폭을 다시 맞춘다.
align() {
  perl -CSD -Mutf8 -ne '
    sub w { my $n = 0; $n += /[\x{1100}-\x{11FF}\x{2E80}-\x{9FFF}\x{AC00}-\x{D7A3}\x{FF00}-\x{FF60}]/ ? 2 : 1 for split //, $_[0]; $n }
    chomp;
    if (/^┌/) { @rows = (); $in = 1; next }
    if ($in && /^│/) { s/^│|│$//g; push @rows, [map { s/^\s+|\s+$//gr } split /│/, $_, -1]; next }
    if ($in && /^└/) {
      my @m; for my $r (@rows) { for (0..$#$r) { my $l = w($r->[$_]); $m[$_] = $l if $l > ($m[$_] // 0) } }
      my $line = sub { $_[0] . join($_[1], map { "─" x ($_ + 2) } @m) . $_[2] . "\n" };
      print $line->("┌", "┬", "┐");
      for my $i (0..$#rows) {
        my $r = $rows[$i];
        print "│", join("│", map { " $r->[$_]" . " " x ($m[$_] - w($r->[$_])) . " " } 0..$#$r), "│\n";
        print $line->("├", "┼", "┤") if $i == 0;
      }
      print $line->("└", "┴", "┘"); $in = 0; next;
    }
    print "$_\n" unless $in;'
}

# FK 검사는 접속마다 켜야 하므로 -cmd로 항상 켠다.
run_sql() { sqlite3 -batch -init /dev/null -box -nullvalue NULL -cmd 'PRAGMA foreign_keys = ON;' "$DB"; }

sqlite3 -batch -bail -init /dev/null "$DB" < 01_schema.sql
sqlite3 -batch -bail -init /dev/null "$DB" < 02_seed.sql

run_sql <<'SQL' | align > "$OUT/00_row_counts.txt"
SELECT 'category' AS table_name, COUNT(*) AS row_count FROM category
UNION ALL SELECT 'member', COUNT(*) FROM member
UNION ALL SELECT 'book',   COUNT(*) FROM book
UNION ALL SELECT 'rental', COUNT(*) FROM rental;
SQL

# "-- [ID] 설명" 주석을 기준으로 쿼리를 나눠 파일 순서대로 실행한다.
for file in 03_queries.sql 04_bonus.sql; do
  awk -v dir="$TMP" '
    /^-- \[[QB][0-9-]+\]/ { id = $2; gsub(/[\[\]]/, "", id); out = dir "/" id ".sql" }
    /^-- ----------/      { out = "" }
    out != ""             { print > out }' "$file"
done

for sql in "$TMP"/Q*.sql "$TMP"/B*.sql; do
  id=$(basename "$sql" .sql)
  result="$OUT/$id.txt"
  status=0
  run_sql < "$sql" > "$TMP/raw" 2>&1 || status=$?
  { cat "$sql"; echo "-- 실행 결과"; align < "$TMP/raw"; } > "$result"

  # B2-1 ~ B2-4만 에러가 나야 정상이다.
  case "$id" in
    B2-[1-4]) grep -q 'constraint failed' "$TMP/raw" || { echo "예상한 에러가 나지 않음: $id" >&2; exit 1; } ;;
    *) [ "$status" -eq 0 ] || { echo "실행 실패: $id" >&2; cat "$TMP/raw" >&2; exit 1; } ;;
  esac
  echo "완료 $result"
done
