#!/usr/bin/env bash
# Runs the native PostgreSQL driver under a sanitizer (.github/workflows/sanitizers.yml): db_postgres is built with
# the sanitizer (cc.sh) and loaded in an Agentica that was built with the same one.
#
# Usage: tools/sanitizer/run.sh address|thread WHAT
#   control    puts one error at a time in a copy of native/db_postgres.c and fails unless the sanitizer reports it
#   stress     tools/postgres_stress.agc for STRESS_MS (30000), with the seed of STRESS_SEED or a random one
#   scenarios  the scenarios "on postgres" of the native driver, but the ones that measure a time (@timing)
#
# Needs AGENTICA (the binary with the sanitizer), AGENTICA_DB_POSTGRES_URL, clang, and for `thread` AGENTICA_TSAN_SUPP
# (vm/tools/tsan.supp of Agentica). AGENTICA_DB_POSTGRES_TLS_URL gives half of the stress a TLS connection. Every
# report is printed whole.
set -euo pipefail

kind="${1:?address or thread}"
what="${2:?control, stress or scenarios}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
here="$root/tools/sanitizer"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/cache"
ln -s "$(realpath "$AGENTICA")" "$work/bin/agentica"

export PATH="$work/bin:$PATH" XDG_CACHE_HOME="$work/cache" CC="$here/cc.sh" DB_SANITIZE="$kind"
export AGENTICA_DB_POSTGRES_DRIVER=native AGENTICA_SCHEDULERS=4
# A prebuilt file has no sanitizer in it.
export AGENTICA_NATIVE_BUILD=all
preload=
case "$kind" in
  address)
    cc -shared -fPIC -O1 -o "$work/leak_check.so" "$here/leak_check.c" -ldl
    preload="$work/leak_check.so"
    ;;
  thread) cat "$here/tsan.supp" "${AGENTICA_TSAN_SUPP:?}" > "$work/tsan.supp" ;;
esac

# Runs a command with the reports of its processes in the folder LOGS.
sanitized() {
  local logs="$1"
  shift
  mkdir -p "$logs"
  if [ "$kind" = address ]; then
    ASAN_OPTIONS="log_path=$logs/report:detect_leaks=1:allocator_may_return_null=1" \
      UBSAN_OPTIONS="log_path=$logs/report:print_stacktrace=1" \
      LSAN_OPTIONS="suppressions=$here/lsan.supp:print_suppressions=0" LD_PRELOAD="$preload" "$@"
  else
    TSAN_OPTIONS="log_path=$logs/report:halt_on_error=0:suppressions=$work/tsan.supp" "$@"
  fi
}

# Prints the reports of LOGS and fails when there is one. Of the leaks only the ones of db_postgres or libpq count: the
# rest is what Agentica holds until its end.
clean() {
  local logs="$1" found=0
  shopt -s nullglob
  for report in "$logs"/report*; do
    echo "::group::$(basename "$report")"
    cat "$report"
    echo "::endgroup::"
    if grep -qE 'ERROR: AddressSanitizer|runtime error:|WARNING: ThreadSanitizer|FATAL: ThreadSanitizer' "$report" ||
      awk -v RS= '/leak of/ && /db_postgres|libpq/ { found = 1 } END { exit !found }' "$report"; then
      found=1
    fi
  done
  return "$found"
}

# Puts an error in a copy of the package with a sed script, runs the stress on it, and wants TEXT in a report that
# names db_postgres.
control() {
  local name="$1" text="$2" script="$3" copy="$work/$1"
  mkdir "$copy"
  tar -C "$root" --exclude=./.git --exclude=./.tools --exclude=./site -cf - . | tar -C "$copy" -xf -
  sed -i "$script" "$copy/native/db_postgres.c"
  if cmp -s "$root/native/db_postgres.c" "$copy/native/db_postgres.c"; then
    echo "control $name: the sed script changed nothing" >&2
    return 1
  fi

  echo "== control: $name"
  (cd "$copy" && sanitized "$work/logs-$name" timeout 300 agentica tools/postgres_stress.agc \
    "$AGENTICA_DB_POSTGRES_URL" 2000) > "$work/$name.txt" 2>&1 || true
  tail -n 15 "$work/$name.txt"
  if clean "$work/logs-$name"; then
    echo "control $name: the sanitizer saw nothing, so this job would miss an error" >&2
    return 1
  fi

  awk -v RS= -v text="$text" 'index($0, text) { seen = 1 } /db_postgres/ { module = 1 }
    END { exit !(seen && module) }' "$work/logs-$name"/report* || {
    echo "control $name: no report of a $text in db_postgres" >&2
    return 1
  }
  echo "control $name: reported, as it must be"
}

cd "$root"
agentica install
case "$what" in
  control)
    if [ "$kind" = address ]; then
      control use-after-free heap-use-after-free \
        '/^  lock_destroy(&c->lock);$/a\  free(c);\n  ++*(volatile uint64_t *)&c->tick;'
      control leak 'leak of' '/^  free(text_info);$/d'
      control overflow 'signed integer overflow' \
        '/^static an_term step_state(/a\  static volatile int steps = INT_MAX;\n  steps = steps + 1;'
    else
      control race 'data race' '/^static an_term step_state(/a\  static volatile int steps;\n  steps = steps + 1;'
    fi
    ;;
  stress)
    status=0
    sanitized "$work/logs" timeout 600 agentica --seed "${STRESS_SEED:-$RANDOM}" tools/postgres_stress.agc \
      "$AGENTICA_DB_POSTGRES_URL" "${STRESS_MS:-30000}" \
      ${AGENTICA_DB_POSTGRES_TLS_URL:+"$AGENTICA_DB_POSTGRES_TLS_URL"} \
      || status=$?
    clean "$work/logs" || status=1
    exit "$status"
    ;;
  scenarios)
    status=0
    sanitized "$work/logs" agentica test --jobs 2 --only "on postgres" --tags "not @timing" \
      --test-timeout-ms 300000 --max-steps unlimited || status=$?
    clean "$work/logs" || status=1
    exit "$status"
    ;;
  *) echo "run.sh: $what is not control, stress or scenarios" >&2; exit 2 ;;
esac
