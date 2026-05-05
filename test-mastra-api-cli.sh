#!/usr/bin/env bash
set -u

# Run from this project while `pnpm dev` is already serving http://localhost:4111.
# Override with:
#   CLI="node /path/to/mastra/packages/cli/dist/index.js" ./test-mastra-api-cli.sh
#   API_URL="http://localhost:4111" ./test-mastra-api-cli.sh
#   CLI_AUTH_TOKEN="cli-test-token" ./test-mastra-api-cli.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

CLI=${CLI:-"node ../../work/mastra/packages/cli/dist/index.js"}
API_URL=${API_URL:-"http://localhost:4111"}
RUN_ID=""
TRACE_ID=""
DATASET_ID=""
EXPERIMENT_ID=""
SCORE_ID="cli-score-$(date +%s)"
THREAD_ID="cli-thread-$(date +%s)"
CREATED_DATASET_ID=""
PASS_COUNT=0
FAIL_COUNT=0
EXPECTED_FAIL_COUNT=0
SKIP_COUNT=0
FAILED_LABELS=()
UNEXPECTED_PASS_LABELS=()
SKIPPED_LABELS=()

json_get() {
  node -e '
const path = process.argv[1].split(".").filter(Boolean);
try {
  const input = require("fs").readFileSync(0, "utf8");
  let current = JSON.parse(input);
  for (const segment of path) {
    if (Array.isArray(current)) current = current[Number(segment)];
    else current = current?.[segment];
  }
  if (current !== undefined && current !== null) {
    if (typeof current === "object") process.stdout.write(JSON.stringify(current));
    else process.stdout.write(String(current));
  }
} catch {}
' "$1"
}

json_find_dataset_id() {
  node -e '
try {
  const input = require("fs").readFileSync(0, "utf8");
  const parsed = JSON.parse(input);
  const datasets = Array.isArray(parsed.data) ? parsed.data : [];
  const preferred = datasets.find(dataset => dataset.name === "test") ?? datasets.find(dataset => Array.isArray(dataset.items) && dataset.items.length > 0) ?? datasets[0];
  if (preferred?.id) process.stdout.write(String(preferred.id));
} catch {}
'
}

json_find_trace_id() {
  node -e '
try {
  const input = require("fs").readFileSync(0, "utf8");
  const parsed = JSON.parse(input);
  const traces = Array.isArray(parsed.data) ? parsed.data : [];
  const trace = traces.find(item => item?.id || item?.traceId) ?? traces[0];
  const traceId = trace?.id ?? trace?.traceId;
  if (traceId) process.stdout.write(String(traceId));
} catch {}
'
}

json_array_length() {
  node -e '
try {
  const input = require("fs").readFileSync(0, "utf8");
  const parsed = JSON.parse(input);
  const value = process.argv[1].split(".").filter(Boolean).reduce((current, segment) => {
    if (Array.isArray(current)) return current[Number(segment)];
    return current?.[segment];
  }, parsed);
  process.stdout.write(String(Array.isArray(value) ? value.length : 0));
} catch {
  process.stdout.write("0");
}
' "$1"
}

run_cmd() {
  local label="$1"
  shift
  local tmp
  tmp="$(mktemp)"

  echo
  echo "==> $label"
  echo "+ $*"

  if "$@" >"$tmp" 2>&1; then
    cat "$tmp"
    PASS_COUNT=$((PASS_COUNT + 1))
    LAST_OUTPUT="$(cat "$tmp")"
    rm -f "$tmp"
    return 0
  fi

  cat "$tmp"
  echo "FAILED: $label"
  FAIL_COUNT=$((FAIL_COUNT + 1))
  FAILED_LABELS+=("$label")
  LAST_OUTPUT="$(cat "$tmp")"
  rm -f "$tmp"
  return 1
}

run_expected_fail() {
  local label="$1"
  shift
  local tmp
  tmp="$(mktemp)"

  echo
  echo "==> $label (expected failure)"
  echo "+ $*"

  if "$@" >"$tmp" 2>&1; then
    cat "$tmp"
    echo "UNEXPECTED PASS: $label"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    UNEXPECTED_PASS_LABELS+=("$label")
    LAST_OUTPUT="$(cat "$tmp")"
    rm -f "$tmp"
    return 1
  fi

  cat "$tmp"
  EXPECTED_FAIL_COUNT=$((EXPECTED_FAIL_COUNT + 1))
  LAST_OUTPUT="$(cat "$tmp")"
  rm -f "$tmp"
  return 0
}

skip_cmd() {
  local label="$1"
  local reason="$2"

  echo "Skipping $label because $reason."
  SKIP_COUNT=$((SKIP_COUNT + 1))
  SKIPPED_LABELS+=("$label: $reason")
}

api() {
  if [ -n "${CLI_AUTH_TOKEN:-}" ]; then
    # shellcheck disable=SC2086
    $CLI api --url "$API_URL" --header "Authorization: Bearer $CLI_AUTH_TOKEN" "$@"
    return
  fi

  # shellcheck disable=SC2086
  $CLI api --url "$API_URL" "$@"
}

api_no_auth() {
  # shellcheck disable=SC2086
  $CLI api --url "$API_URL" "$@"
}

require_server() {
  local curl_args=(-fsS)
  if [ -n "${CLI_AUTH_TOKEN:-}" ]; then
    curl_args+=(--header "Authorization: Bearer $CLI_AUTH_TOKEN")
  fi

  if ! curl "${curl_args[@]}" "$API_URL/api/system/api-schema" >/dev/null 2>&1; then
    echo "Mastra server is not reachable at $API_URL."
    if [ -n "${CLI_AUTH_TOKEN:-}" ]; then
      echo "Start it in another terminal with: CLI_AUTH_TOKEN=... pnpm dev"
    else
      echo "Start it in another terminal with: pnpm dev"
    fi
    exit 1
  fi
}

require_server

echo "Using CLI: $CLI"
echo "Using API: $API_URL"
if [ -n "${CLI_AUTH_TOKEN:-}" ]; then
  echo "Using auth header: Authorization: Bearer <redacted>"
  run_expected_fail "agent list without auth header" api_no_auth agent list --pretty
fi

run_cmd "agent list" api agent list --pretty
run_cmd "agent get" api agent get weather-agent --pretty
run_cmd "agent run" api agent run weather-agent '{"messages":"What is the weather in London?"}' --pretty

run_cmd "workflow list" api workflow list --pretty
run_cmd "workflow get" api workflow get weather-workflow --pretty
if run_cmd "workflow run start" api workflow run start weather-workflow '{"inputData":{"city":"Paris"}}' --pretty; then
  RUN_ID="$(printf '%s' "$LAST_OUTPUT" | json_get 'data.runId')"
fi
run_cmd "workflow run list" api workflow run list weather-workflow --pretty
if [ -n "$RUN_ID" ]; then
  run_cmd "workflow run get" api workflow run get weather-workflow "$RUN_ID" --pretty
  run_cmd "workflow run cancel" api workflow run cancel weather-workflow "$RUN_ID" --pretty
  run_expected_fail "workflow run resume non-suspended run" api workflow run resume weather-workflow "$RUN_ID" '{"resumeData":{"approved":true}}' --pretty
else
  skip_cmd "workflow run get/cancel/resume" "no runId was captured"
fi

run_cmd "tool list" api tool list --pretty
run_cmd "tool get" api tool get get-weather --pretty
run_cmd "tool execute raw input auto-wrap" api tool execute get-weather '{"location":"Berlin"}' --pretty
run_cmd "tool execute explicit data wrapper" api tool execute get-weather '{"data":{"location":"Berlin"}}' --pretty

run_cmd "mcp list" api mcp list --pretty
run_cmd "mcp get" api mcp get my-calculation-and-data-mcp-server --pretty
run_cmd "mcp tool list" api mcp tool list my-calculation-and-data-mcp-server --pretty
run_cmd "mcp tool get" api mcp tool get my-calculation-and-data-mcp-server calculator --pretty
run_cmd "mcp tool execute raw input auto-wrap" api mcp tool execute my-calculation-and-data-mcp-server calculator '{"num1":2,"num2":3,"operation":"add"}' --pretty

run_cmd "thread create" api thread create "{\"agentId\":\"weather-agent\",\"resourceId\":\"user_123\",\"threadId\":\"$THREAD_ID\",\"title\":\"CLI test thread\"}" --pretty
run_cmd "thread list" api thread list '{"agentId":"weather-agent","resourceId":"user_123"}' --pretty
run_cmd "thread get" api thread get "$THREAD_ID" --pretty
run_cmd "thread update" api thread update "$THREAD_ID" '{"agentId":"weather-agent","resourceId":"user_123","title":"Updated CLI test thread"}' --pretty
run_cmd "thread messages" api thread messages "$THREAD_ID" '{"agentId":"weather-agent","resourceId":"user_123"}' --pretty

run_cmd "memory search" api memory search '{"agentId":"weather-agent","resourceId":"user_123","searchQuery":"weather","limit":10}' --pretty
run_cmd "memory current get" api memory current get "{\"threadId\":\"$THREAD_ID\",\"agentId\":\"weather-agent\",\"resourceId\":\"user_123\"}" --pretty
run_cmd "memory current update" api memory current update "{\"threadId\":\"$THREAD_ID\",\"agentId\":\"weather-agent\",\"resourceId\":\"user_123\",\"workingMemory\":\"Remember this CLI test.\"}" --pretty
run_cmd "memory status" api memory status '{"agentId":"weather-agent"}' --pretty

run_cmd "agent run for trace capture" api agent run weather-agent '{"messages":"Create a trace for CLI smoke testing."}' --timeout 120000 --pretty
sleep 1
if run_cmd "trace list" api trace list '{"page":0,"perPage":10}' --pretty; then
  TRACE_ID="$(printf '%s' "$LAST_OUTPUT" | json_find_trace_id)"
fi
if [ -n "$TRACE_ID" ]; then
  run_cmd "trace get" api trace get "$TRACE_ID" --pretty
else
  skip_cmd "trace get" "no trace id was captured"
fi
run_cmd "log list" api log list '{"page":0,"perPage":5}' --pretty

run_cmd "score create" api score create "{\"score\":{\"scoreId\":\"$SCORE_ID\",\"scorerId\":\"manual-scorer\",\"score\":0.9,\"runId\":\"manual-run\",\"entityType\":\"agent\",\"entityId\":\"weather-agent\"}}" --pretty
run_cmd "score list" api score list '{"page":0,"perPage":20}' --pretty
run_cmd "score get" api score get "$SCORE_ID" --pretty

if run_cmd "dataset list" api dataset list --pretty; then
  DATASET_ID="$(printf '%s' "$LAST_OUTPUT" | json_find_dataset_id)"
fi
if [ -n "$DATASET_ID" ]; then
  run_cmd "dataset get" api dataset get "$DATASET_ID" --pretty
  DATASET_ITEM_COUNT=0
  if run_cmd "dataset items" api dataset items "$DATASET_ID" --pretty; then
    DATASET_ITEM_COUNT="$(printf '%s' "$LAST_OUTPUT" | json_array_length 'data')"
  fi
  run_cmd "experiment list" api experiment list "$DATASET_ID" --pretty
  if [ "$DATASET_ITEM_COUNT" -gt 0 ]; then
    if run_cmd "experiment run" api experiment run "$DATASET_ID" '{"targetType":"agent","targetId":"weather-agent"}' --pretty; then
      EXPERIMENT_ID="$(printf '%s' "$LAST_OUTPUT" | json_get 'data.experimentId')"
    fi
    if [ -n "$EXPERIMENT_ID" ]; then
      run_cmd "experiment get" api experiment get "$DATASET_ID" "$EXPERIMENT_ID" --pretty
      run_cmd "experiment results" api experiment results "$DATASET_ID" "$EXPERIMENT_ID" --pretty
    else
      skip_cmd "experiment get/results" "no experiment id was captured"
    fi
  else
    skip_cmd "experiment run/get/results" "dataset has no items"
  fi
else
  skip_cmd "dataset get/items and experiment commands" "no dataset id was captured"
fi

if run_cmd "dataset create" api dataset create "{\"name\":\"cli-script-dataset-$(date +%s)\",\"description\":\"Created by CLI smoke script\"}" --pretty; then
  CREATED_DATASET_ID="$(printf '%s' "$LAST_OUTPUT" | json_get 'data.id')"
  if [ -n "$CREATED_DATASET_ID" ]; then
    run_cmd "dataset get created dataset" api dataset get "$CREATED_DATASET_ID" --pretty
  fi
fi

run_cmd "thread delete" api thread delete "$THREAD_ID" '{"agentId":"weather-agent","resourceId":"user_123"}' --pretty

echo
echo "Summary"
echo "  Passed:            $PASS_COUNT"
echo "  Expected failures: $EXPECTED_FAIL_COUNT"
echo "  Skipped:           $SKIP_COUNT"
echo "  Unexpected fails:  $FAIL_COUNT"
if [ "${#SKIPPED_LABELS[@]}" -gt 0 ]; then
  echo "  Skipped commands:"
  printf '    - %s\n' "${SKIPPED_LABELS[@]}"
fi
if [ "${#FAILED_LABELS[@]}" -gt 0 ]; then
  echo "  Failed commands:"
  printf '    - %s\n' "${FAILED_LABELS[@]}"
fi
if [ "${#UNEXPECTED_PASS_LABELS[@]}" -gt 0 ]; then
  echo "  Unexpected passes:"
  printf '    - %s\n' "${UNEXPECTED_PASS_LABELS[@]}"
fi

if [ "$FAIL_COUNT" -gt 0 ]; then
  exit 1
fi
