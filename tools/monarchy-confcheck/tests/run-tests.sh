#!/usr/bin/env bash
# shellcheck disable=SC2016 # single quotes are intentional: test inputs contain literal $(...) and backticks
# tests/run-tests.sh -- test monarchy-confcheck.
#
# Usage: tests/run-tests.sh BIN [REF]
#
# BIN is the C11 build. If REF (the freestanding fasmg build) is given, every
# case is also run through REF and its stdout, stderr and exit status must be
# identical to BIN's.
#
# Exit status: 0 all passed, 1 a test failed, 2 usage error.

set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: $0 BIN [REF]" >&2
    exit 2
fi

BIN="$1"
REF="${2:-}"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$HERE/../../.." && pwd)

[ -x "$BIN" ] || { echo "not executable: $BIN" >&2; exit 2; }
if [ -n "$REF" ] && [ ! -x "$REF" ]; then
    echo "not executable: $REF" >&2
    exit 2
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

# check NAME EXPECT_EXIT INPUT_FILE [EXPECTED_SUBSTRING]
check() {
    local name="$1" want="$2" input="$3" expect="${4:-}"
    local got ref_got
    set +e
    "$BIN" < "$input" > "$WORK/out" 2> "$WORK/err"
    got=$?
    set -e

    local ok=1
    if [ "$got" -ne "$want" ]; then
        ok=0
        echo "FAIL $name: exit $got, expected $want"
    fi
    if [ -n "$expect" ] && ! grep -q -F -- "$expect" "$WORK/out"; then
        ok=0
        echo "FAIL $name: output does not contain: $expect"
        sed 's/^/     | /' "$WORK/out"
    fi

    if [ -n "$REF" ]; then
        set +e
        "$REF" < "$input" > "$WORK/rout" 2> "$WORK/rerr"
        ref_got=$?
        set -e
        if [ "$ref_got" -ne "$got" ]; then
            ok=0
            echo "FAIL $name: ref exit $ref_got, C exit $got"
        fi
        if ! cmp -s "$WORK/out" "$WORK/rout"; then
            ok=0
            echo "FAIL $name: ref stdout differs from C stdout"
        fi
        if ! cmp -s "$WORK/err" "$WORK/rerr"; then
            ok=0
            echo "FAIL $name: ref stderr differs from C stderr"
        fi
    fi

    if [ "$ok" -eq 1 ]; then
        pass=$((pass + 1))
        if [ -n "$REF" ]; then
            echo "ok   $name (exit $got, C and ref identical)"
        else
            echo "ok   $name (exit $got)"
        fi
    else
        fail=$((fail + 1))
    fi
}

# case_text NAME PRINTF_B_STRING -> prints the path of the created file
case_text() {
    printf '%b' "$2" > "$WORK/$1"
    echo "$WORK/$1"
}

echo "monarchy-confcheck tests: $BIN${REF:+ + $REF}"

# --- valid input -----------------------------------------------------------
check "repo etc/monarchy/firewall.conf" 0 "$REPO/etc/monarchy/firewall.conf" "OK (7 assignments)"
check "repo etc/monarchy/monarchy.conf" 0 "$REPO/etc/monarchy/monarchy.conf" "OK (6 assignments)"
check "empty input" 0 "$(case_text empty '')" "OK (0 assignments)"
check "comments and blanks only" 0 "$(case_text comments '# one\n\n   \n\t# two\n')" "OK (0 assignments)"
check "spaces, tabs, trailing comment" 0 "$(case_text spacing '  KEY = "v"   # comment\n\tT\t=\t""\n')" "OK (2 assignments)"
check "last line without newline" 0 "$(case_text nonl 'A="1"')" "OK (1 assignments)"
check "hash inside value" 0 "$(case_text hash 'A="x#y"\n')" "OK (1 assignments)"

# --- invalid input ---------------------------------------------------------
check "command substitution" 1 "$(case_text cmdsub 'A="1"\nB="$(id)"\n')" 'line 2, column 4: shell metacharacter'
check "backticks" 1 "$(case_text backtick 'A="\`id\`"\n')" 'line 1, column 4: shell metacharacter'
check "semicolon" 1 "$(case_text semi 'A="x;y"\n')" 'line 1, column 5: shell metacharacter'
check "pipe" 1 "$(case_text pipe 'A="x|y"\n')" 'line 1, column 5: shell metacharacter'
check "ampersand" 1 "$(case_text amp 'A="x&y"\n')" 'line 1, column 5: shell metacharacter'
check "redirect" 1 "$(case_text redir 'A="x>y"\n')" 'line 1, column 5: shell metacharacter'
check "backslash" 1 "$(case_text bslash 'A="x\\\\y"\n')" 'line 1, column 5: shell metacharacter'
check "single quote" 1 "$(case_text squote "A=\"x'y\"\n")" 'line 1, column 5: shell metacharacter'
check "bad key: leading digit" 1 "$(case_text digit '1A="x"\n')" 'line 1, column 1: invalid key name'
check "bad key: dash" 1 "$(case_text dash 'A-B="x"\n')" "line 1, column 2: expected '=' after key"
check "bad key: dot" 1 "$(case_text dot 'A.B="x"\n')" "line 1, column 2: expected '=' after key"
check "unclosed quote" 1 "$(case_text unclosed 'A="1"\nB="2"\nC="open\n')" 'line 3, column 8: unclosed quote'
check "unquoted value" 1 "$(case_text unquoted 'A=plain\n')" 'line 1, column 3: unquoted value'
check "missing equals" 1 "$(case_text noeq 'A "x"\n')" "line 1, column 3: expected '=' after key"
check "missing value" 1 "$(case_text noval 'A=\n')" 'line 1, column 3: missing value'
check "text after closing quote" 1 "$(case_text after 'A="x" junk\n')" 'line 1, column 7: unexpected text after closing quote'
check "duplicate key" 1 "$(case_text dup 'A="1"\nB="2"\nA="3"\n')" 'line 3: duplicate key (first set on line 1)'
check "carriage return" 1 "$(case_text cr 'A="1"\r\n')" 'line 1, column 6: carriage return'
check "NUL byte" 1 "$(case_text nul 'A="1\000"\n')" 'line 1, column 5: NUL byte'
check "tab in value" 1 "$(case_text tab 'A="1\t2"\n')" 'line 1, column 5: control character'
check "several errors counted" 1 "$(case_text multi 'A=x\nB="$(y)"\nC="z\n')" '3 errors'
check "line numbers past 9" 1 "$(case_text lines '# 1\n# 2\n# 3\n# 4\n# 5\n# 6\n# 7\n# 8\n# 9\n# 10\nX=1\n')" 'line 11, column 3: unquoted value'

# --- size limit ------------------------------------------------------------
head -c 1048576 /dev/zero | tr '\0' '\n' > "$WORK/max"
check "exactly 1 MiB of blank lines" 0 "$WORK/max" "OK (0 assignments)"
head -c 1048577 /dev/zero | tr '\0' '\n' > "$WORK/over"
check "1 MiB + 1 byte" 2 "$WORK/over" "input larger than 1048576 bytes"

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
