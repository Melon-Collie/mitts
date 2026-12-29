#!/bin/bash
# Fails when a shared library needs a newer glibc than the given floor.
#
#   check-glibc-floor.sh <max glibc version> <library>...
#
# A library that asks for a glibc the player's system lacks is refused by the
# loader, and for the native kernels that is a silent drop to the GDScript
# fallback (native/README.md -> Shipping).
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <max glibc version> <library>..." >&2
  exit 2
fi

FLOOR="$1"
shift
status=0
for lib in "$@"; do
  if [ ! -f "$lib" ]; then
    echo "[glibc-floor] $lib: missing" >&2
    status=1
    continue
  fi
  needed="$(objdump -T "$lib" | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/^GLIBC_//' | sort -uV | tail -1)"
  if [ -z "$needed" ]; then
    echo "[glibc-floor] $lib: needs no versioned glibc symbol"
    continue
  fi
  newest="$(printf '%s\n%s\n' "$FLOOR" "$needed" | sort -V | tail -1)"
  if [ "$newest" != "$FLOOR" ]; then
    echo "[glibc-floor] $lib: needs glibc $needed, newer than the $FLOOR floor:" >&2
    objdump -T "$lib" | grep -F "GLIBC_$needed" | awk '{print "    " $NF}' >&2
    status=1
  else
    echo "[glibc-floor] $lib: needs glibc $needed (floor $FLOOR)"
  fi
done
exit "$status"
