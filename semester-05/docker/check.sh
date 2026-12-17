#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
psql_db() {
    docker compose exec -T postgres sh -c 'exec psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$1" -At' sh "$1"
}
for db in bank personal; do
    count=$(echo "SELECT count(*) FROM pg_tables WHERE schemaname='public'" | psql_db "$db")
    echo "$db — $count таблиц"
    case "$db:$count" in
        bank:10|personal:15) ;;
        *) exit 1 ;;
    esac
done
psql_db bank < tests/multicurrency.sql
echo 'Проверки прошли'
