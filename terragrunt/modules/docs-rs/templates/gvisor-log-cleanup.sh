#!/bin/sh
set -eu

# Longest prod build is ~90 minutes; keep 3 hours so live sandbox logs survive.
# Datadog holds the history.
find /var/log/runsc -maxdepth 1 -type f \
    \( -name '*.jsonl' -o -name '*.panic.log' \) \
    -mmin +180 -delete
