---
name: mastra-api-cli
description: Use the Mastra API CLI as a machine-readable HTTP client for a running Mastra server. Activate when the user asks to inspect or call agents, workflows, tools, MCP servers, memory threads, traces, logs, scores, datasets, experiments, or to debug/test `mastra api` commands.
compatibility: Requires a Mastra project with the local server running or a reachable Mastra server URL. Requires shell access to run the Mastra CLI and usually jq for inspection.
allowed-tools: Bash(*) Read
---

# Mastra API CLI Skill

Use the local workspace `mastra api` CLI as a machine-readable HTTP client for Mastra resources. Prefer fast, focused commands and compact JSON projections. Treat the installed CLI and server schema as the source of truth when discovery is needed.

## Setup

Use only the workspace CLI build. Do not use global binaries or package-manager shims.

```bash
CLI="node ../../work/mastra/packages/cli/dist/index.js"
MASTRA_URL="${MASTRA_URL:-http://localhost:4111}"
```

Verify the server once with a cheap check before resource calls:

```bash
curl -fsS "$MASTRA_URL/api/system/api-schema" >/dev/null
```

If you can't find a server at `http://localhost:4111`, ask the user for the correct URL and then set `MASTRA_URL` accordingly. If authentication is required, ask the user for the necessary token or credentials and set them in the environment for subsequent commands.

For authenticated/self-hosted servers, pass repeatable headers:

```bash
$CLI api --url "$MASTRA_URL" --header "Authorization: Bearer $TOKEN" agent list
```

## Decision flow

1. **Clear read-only request** (`list X`, `latest X`, `get X`, `summarize recent X`): infer the resource and use the fast path first.
2. **Mutating request** (`create`, `update`, `delete`, `run`, `resume`, `execute`), unclear resource/action, failed fast path, or exact syntax requested: use narrow CLI discovery.
3. **JSON input uncertain**: use command-specific `--schema`.
4. **Route behavior confusing**: inspect `/api/system/api-schema`.

Common resource words usually map directly to command groups:

```text
agent workflow tool mcp thread memory trace log score dataset experiment
```

## Fast path for read-only requests

Use conventional `list`/`get` commands first. Keep pages small and pipe through `jq` immediately.

Latest item:

```bash
$CLI api --url "$MASTRA_URL" <resource> list '{"page":0,"perPage":1}' \
  | jq '.data[0]'
```

Recent items:

```bash
$CLI api --url "$MASTRA_URL" <resource> list '{"page":0,"perPage":10}' \
  | jq '.data[]'
```

When the shape is known, project only the fields needed for the task:

```bash
$CLI api --url "$MASTRA_URL" <resource> list '{"page":0,"perPage":10}' \
  | jq '.data[] | {id, name, createdAt, status}'
```

Get details:

```bash
$CLI api --url "$MASTRA_URL" <resource> get <id> \
  | jq '.data'
```

When the shape is known, project only the fields needed for the task:

```bash
$CLI api --url "$MASTRA_URL" <resource> get <id> \
  | jq '.data | {id, name, createdAt, status}'
```

If a resource does not support the conventional shape, fall back to narrow `--help` for that resource/action.

## Output control

- Do not use unfiltered `--pretty` during exploration.
- Always project list/get output with `jq` before reading details.
- Use `perPage:1` for latest and `perPage:10` or less for recent lists.
- If output is truncated or noisy, rerun with a narrower `jq` projection. Do not increase terminal output just to see more raw JSON.
- Fetch full JSON only when the user asks for raw output or compact projections are insufficient.

## Fallback discovery

Use the narrowest discovery command that can answer the question. Example for traces:

```bash
$CLI api --url "$MASTRA_URL" trace --help
$CLI api --url "$MASTRA_URL" trace list --help
$CLI api --url "$MASTRA_URL" trace list --schema
```

Use top-level help only when the resource is unknown:

```bash
$CLI api --url "$MASTRA_URL" --help
```

Read `--schema` output as the contract:

- `command`: usage string
- `examples`: known-good examples
- `positionals`: required path/identity arguments
- `input.required`: whether JSON input is required
- `input.schema`: accepted CLI JSON input, including query/body fields
- `schemas`: raw server route schemas for deeper debugging

## JSON and output contract

`mastra api` accepts at most one inline JSON object as input. Do not use stdin or files unless the user explicitly asks.

For non-GET routes, the CLI splits the one JSON object into query parameters and request body according to the server route schema.

Output envelopes:

```json
{ "data": {} }
{ "data": [], "page": { "total": 0, "page": 0, "perPage": 0, "hasMore": false } }
{ "error": { "code": "...", "message": "...", "details": {} } }
```

## Error handling

- `INVALID_JSON`: fix shell quoting; input must be one JSON object.
- `MISSING_INPUT`: run the same command with `--schema` and supply required JSON.
- `MISSING_ARGUMENT`: provide the positional shown by `--help` / `--schema`.
- `HTTP_ERROR`: inspect `error.details`, then compare against `--schema` or route schema.
- `REQUEST_TIMEOUT`: retry with larger `--timeout`, especially for workflow execution.
- `SERVER_UNREACHABLE`: verify `$MASTRA_URL` and the server check.

## Route-level debugging

If CLI behavior seems wrong, inspect the route-derived schema manifest instead of guessing.

Find routes by path:

```bash
curl -fsS "$MASTRA_URL/api/system/api-schema" \
  | jq '.routes[] | select(.path | contains("/memory"))'
```

Inspect one route:

```bash
curl -fsS "$MASTRA_URL/api/system/api-schema" \
  | jq '.routes[] | select(.method == "POST" and .path == "/tools/:toolId/execute") | {pathParamSchema, queryParamSchema, bodySchema, responseShape}'
```

## Known notes

- Tool and MCP tool execution accept raw tool input; explicit `{ "data": ... }` also works.
- Workflow resume only works for suspended workflow runs.
- Working memory update requires the agent's memory to have working memory enabled.
- Empty lists may simply mean the test project has no matching stored data yet.
