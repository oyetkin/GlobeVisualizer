#!/usr/bin/env bash
# The job GitHub runs for this branch (see .github/workflows/build-on-github.yml). Results go in ci_out/.
# Job 1: look up the orbital elements for the sample picture's time, to prove the lookups work on a real network.
set -uo pipefail
mkdir -p ci_out
python3 satellites.py --time 2024-07-24T09:00Z -o ci_out/tle_20240724T0900Z.json 2>&1 | tee ci_out/satellites_20240724.log
python3 satellites.py --time now -o ci_out/tle_now.json 2>&1 | tee ci_out/satellites_now.log
ls -la ci_out
