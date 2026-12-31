#!/usr/bin/env bash
# Tests ping.sh against a fake Downbeat on localhost. Run from the repo root.
set -euo pipefail
port=${PORT:-18765}
log=$(mktemp)
python3 test/fake_downbeat.py "$port" "$log" &
server=$!
trap 'kill $server' EXIT
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" -X POST && break; sleep 0.1; done
: >"$log"

base="http://127.0.0.1:$port/ping/AbCdEfGhIjKlMnOpQrStUv"
fails=0
ping() { # env assignments... ; prints the action's output
	env -i PATH="$PATH" GITHUB_RUN_ID=42 GITHUB_RUN_ATTEMPT=2 GITHUB_REPOSITORY=acme/app \
		GITHUB_SERVER_URL=https://github.com DOWNBEAT_PING_URL="$base" "$@" ./ping.sh
}
last() { tail -n1 "$log" | jq -r "$1"; }
contains() { # name needle haystack
	if grep -qF -- "$2" <<<"$3"; then echo "ok   $1"; else echo "FAIL $1: '$2' not in '$3'"; fails=$((fails + 1)); fi
}
check() { # name want got
	if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: want '$2', got '$3'"; fails=$((fails + 1)); fi
}

ping DOWNBEAT_STATUS=start >/dev/null
check "start path" "/ping/AbCdEfGhIjKlMnOpQrStUv/start" "$(last .path)"
check "default rid" "42-2" "$(last '.query.rid[0]')"
check "default run_url" "https://github.com/acme/app/actions/runs/42" "$(last '.query.run_url[0]')"
check "user agent" "downbeat-ping-action/1" "$(last .ua)"

for s in success SUCCESS " success "; do ping DOWNBEAT_STATUS="$s" >/dev/null; check "status '$s'" "/ping/AbCdEfGhIjKlMnOpQrStUv/0" "$(last .path)"; done
for s in failure cancelled fail; do ping DOWNBEAT_STATUS="$s" >/dev/null; check "status $s" "/ping/AbCdEfGhIjKlMnOpQrStUv/fail" "$(last .path)"; done
ping DOWNBEAT_STATUS=3 >/dev/null
check "exit code" "/ping/AbCdEfGhIjKlMnOpQrStUv/3" "$(last .path)"
ping DOWNBEAT_STATUS=007 >/dev/null
check "exit code with zeros" "/ping/AbCdEfGhIjKlMnOpQrStUv/7" "$(last .path)"

n=$(wc -l <"$log")
out=$(ping DOWNBEAT_STATUS=skipped)
check "skipped sends nothing" "$n" "$(wc -l <"$log")"
contains "skipped says so" "Job was skipped: no ping sent." "$out"

ping DOWNBEAT_STATUS=log DOWNBEAT_MESSAGE=$'step 3 of 8\nall good & fast' >/dev/null
check "log path" "/ping/AbCdEfGhIjKlMnOpQrStUv/log" "$(last .path)"
check "log body" $'step 3 of 8\nall good & fast' "$(last .body)"

ping DOWNBEAT_METRICS=$'rows:1200\n\n  size_mb:1.5  ' DOWNBEAT_RUN_ID='nightly 1&2' DOWNBEAT_RUN_URL='https://ci.example.com/x?a=1&b=2' >/dev/null
check "metrics" '["rows:1200","size_mb:1.5"]' "$(tail -n1 "$log" | jq -c .query.metric)"
check "custom rid encoded" "nightly 1&2" "$(last '.query.rid[0]')"
check "custom run_url encoded" "https://ci.example.com/x?a=1&b=2" "$(last '.query.run_url[0]')"

ping DOWNBEAT_PING_URL="$base/" >/dev/null
check "trailing slash" "/ping/AbCdEfGhIjKlMnOpQrStUv/0" "$(last .path)"

a=$(last '.query.pid[0]')
ping >/dev/null
b=$(last '.query.pid[0]')
check "each ping has an id of its own" "yes" "$([[ "$a" != null && "$b" != null && "$a" != "$b" ]] && echo yes || echo "$a $b")"
n=$(wc -l <"$log")
ping DOWNBEAT_PING_URL="http://127.0.0.1:$port/ping/LOSTANSWERxxxxxxxxxxxx" >/dev/null
check "a lost answer is tried again" "$((n + 2))" "$(($(wc -l <"$log")))"
check "with the same id" "1" "$(tail -n2 "$log" | jq -r '.query.pid[0]' | sort -u | grep -vc null)"

# Problems warn and exit 0 unless fail-on-error is true.
for case in "DOWNBEAT_STATUS=bogus" "DOWNBEAT_STATUS=256" "DOWNBEAT_PING_URL=" "DOWNBEAT_PING_URL=https://example.com/nope"; do
	n=$(wc -l <"$log")
	out=$(ping "$case") && rc=0 || rc=$?
	check "$case warns" "0 ::warning" "$rc $(cut -c1-9 <<<"$out" | grep '^::warning' | head -1)"
	check "$case sends nothing" "$n" "$(wc -l <"$log")"
	ping "$case" DOWNBEAT_FAIL_ON_ERROR=true >/dev/null && rc=0 || rc=$?
	check "$case fails with fail-on-error" "1" "$rc"
done
out=$(ping DOWNBEAT_PING_URL="http://127.0.0.1:$port/ping/UNKNOWNKEYxxxxxxxxxx" 2>&1) && rc=0 || rc=$?
check "404 warns" "0" "$rc"
contains "404 message" "answered 404: unknown ping key" "$out"
out=$(ping DOWNBEAT_PING_URL="http://127.0.0.1:1/ping/AbCdEfGhIjKlMnOpQrStUv" 2>&1) && rc=0 || rc=$?
check "unreachable warns" "0" "$rc"
contains "unreachable message" "could not reach Downbeat" "$out"
contains "address masked" "::add-mask::$base" "$(ping)"

echo "$fails failure(s)"
exit $((fails > 0))
