#!/usr/bin/env bash
# Sends one ping to a Downbeat check. Called by action.yml; every input
# arrives in a DOWNBEAT_* variable, never spliced into the script.
set -euo pipefail

warn() {
	if [[ "${DOWNBEAT_FAIL_ON_ERROR:-false}" == "true" ]]; then
		echo "::error title=Downbeat ping::$1"
		exit 1
	fi
	echo "::warning title=Downbeat ping::$1"
	exit 0
}

# urlencode writes $1 percent-encoded for a query string.
urlencode() {
	local LC_ALL=C s="$1" out="" c i
	for ((i = 0; i < ${#s}; i++)); do
		c="${s:i:1}"
		case "$c" in
		[a-zA-Z0-9.~_-]) out+="$c" ;;
		*) out+=$(printf '%%%02X' "'$c") ;;
		esac
	done
	printf '%s' "$out"
}

url="${DOWNBEAT_PING_URL:-}"
url="${url%/}"
if [[ -z "$url" ]]; then
	warn "ping-url is empty: set it to the check's ping address, e.g. \${{ secrets.DOWNBEAT_PING_URL }}"
fi
echo "::add-mask::$url"
if [[ ! "$url" =~ ^https?://[^/]+/ping/[A-Za-z0-9_-]{16,64}$ ]]; then
	warn "ping-url does not look like a Downbeat ping address (https://…/ping/KEY)"
fi

status="$(printf '%s' "${DOWNBEAT_STATUS:-success}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
case "$status" in
start) path=/start ;;
success | "") path=/0 ;;
failure | fail | cancelled) path=/fail ;;
log) path=/log ;;
skipped)
	echo "Job was skipped: no ping sent."
	exit 0
	;;
*)
	if [[ "$status" =~ ^[0-9]{1,3}$ ]] && ((10#$status <= 255)); then
		path="/$((10#$status))"
	else
		warn "status must be start, success, failure, cancelled, skipped, log or an exit code 0-255; got '$status'"
	fi
	;;
esac

rid="${DOWNBEAT_RUN_ID:-}"
if [[ -z "$rid" && -n "${GITHUB_RUN_ID:-}" ]]; then
	rid="${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT:-1}"
fi
run_url="${DOWNBEAT_RUN_URL:-}"
if [[ -z "$run_url" && -n "${GITHUB_RUN_ID:-}" ]]; then
	run_url="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
fi

query=()
[[ -n "$rid" ]] && query+=("rid=$(urlencode "$rid")")
[[ -n "$run_url" ]] && query+=("run_url=$(urlencode "$run_url")")
while IFS= read -r m; do
	m="$(printf '%s' "$m" | tr -d '[:space:]')"
	[[ -z "$m" ]] && continue
	query+=("metric=$(urlencode "$m")")
done <<<"${DOWNBEAT_METRICS:-}"
# curl's retries send the same id again, so Downbeat stores the ping once also
# when only its answer was lost.
query+=("pid=$(date +%s)-$$-$RANDOM$RANDOM")

target="$url$path?$(
	IFS='&'
	echo "${query[*]}"
)"

answer=$(mktemp)
trap 'rm -f "$answer"' EXIT
code=$(printf '%s' "${DOWNBEAT_MESSAGE:-}" |
	curl -sS -m 10 --retry 5 --retry-all-errors --retry-max-time 60 \
		-A "downbeat-ping-action/1" -o "$answer" -w '%{http_code}' \
		-X POST --data-binary @- "$target") || code=000

case "$code" in
200) echo "Downbeat: sent ${path#/} ping." ;;
000) warn "could not reach Downbeat" ;;
*) warn "Downbeat answered $code: $(head -c 300 "$answer")" ;;
esac
