#!/usr/bin/env bash
# Local check of migration 130 (family deputy) on a throwaway Postgres 16, never on live.
# Usage: PGHOST=... PGPORT=... PGUSER=postgres scripts/family/test130/run.sh
# stub.sql copies the live 095 bodies that 130 builds on, with family_occupancy as a view.
set -euo pipefail
cd "$(dirname "$0")"
psql -q -c "drop database if exists dfoi_test130" -c "create database dfoi_test130"
psql -q -v ON_ERROR_STOP=1 -d dfoi_test130 -f stub.sql
psql -q -v ON_ERROR_STOP=1 -d dfoi_test130 -f ../../../migrations/130_family_deputy.sql
psql -q -v ON_ERROR_STOP=1 -d dfoi_test130 -f ../../../migrations/130_family_deputy.sql   # re-runnable
psql -d dfoi_test130 -f test130.sql   # expected results are in the comments of test130.sql
