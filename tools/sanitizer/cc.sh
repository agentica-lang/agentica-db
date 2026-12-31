#!/bin/sh
# The C compiler (CC) of a native module that runs in an Agentica built with a sanitizer: clang with the flags of
# DB_SANITIZE (address or thread). Agentica links a module with `-z defs`; here the functions of the sanitizer are the
# ones in the agentica binary, so they stay undefined in the module.
set -eu
case "$DB_SANITIZE" in
  address) checks=address,undefined ;;
  thread) checks=thread ;;
  *) echo "cc.sh: DB_SANITIZE is $DB_SANITIZE, expected address or thread" >&2; exit 2 ;;
esac
case " $* " in
  *" -shared "*) set -- "$@" -Wl,-z,undefs ;;
esac
exec clang -g -fno-omit-frame-pointer "-fsanitize=$checks" -fno-sanitize-recover=all "$@"
