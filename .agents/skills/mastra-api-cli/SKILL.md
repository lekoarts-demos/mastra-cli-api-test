---
name: mastra-api-cli
description: Use the Mastra API CLI as a machine-readable HTTP client for a running Mastra server. Activate when the user asks to inspect or call agents, workflows, tools, MCP servers, memory threads, traces, logs, scores, datasets, experiments, or to debug/test `mastra api` commands.
compatibility: Requires a Mastra project with the local server running or a reachable Mastra server URL. Requires shell access to run the Mastra CLI and usually jq for inspection.
allowed-tools: Bash(*) Read
---

# Mastra API CLI Skill

Use this skill to operate the `mastra api` CLI effectively without hardcoding or maintaining the command tree here. Treat the CLI itself as the source of truth.

## Core rule

Do **not** rely on memorized command shapes, README command lists, or old examples. Discover the current CLI contract from the installed CLI before using it:

1. Start with command help.
2. Use command-specific `--help` for examples.
3. Use command-specific `--schema` for accepted JSON input. Schema mode does not require the normal positionals.
4. Prefer local server discovery (`/api/system/api-schema`) when debugging route-level behavior.

## Use only the local workspace CLI

This is a test project. Always use the workspace CLI build and do **not** try globally installed binaries or package-manager shims.

```bash
node ../../work/mastra/packages/cli/dist/index.js api --help
```

For concise examples below, set a shell variable:

```bash
CLI="node ../../work/mastra/packages/cli/dist/index.js"
```

## Verify the server first

The default target is `http://localhost:4111`. Before trying resource commands, verify the server is reachable:

```bash
curl -fsS http://localhost:4111/api/system/api-schema >/dev/null
$CLI api agent list
```

If the server is elsewhere, pass `--url` explicitly:

```bash
$CLI api --url http://localhost:4111 agent list
```

For authenticated/self-hosted servers, use repeatable headers:

```bash
$CLI api --url https://example.com --header "Authorization: Bearer $TOKEN" agent list
```

## Discover commands instead of maintaining them here

Use these patterns:

```bash
$CLI api --help
$CLI api agent --help
$CLI api agent run --help
$CLI api workflow run start --help
$CLI api tool execute --help
```

Commands that accept JSON input expose a CLI-oriented schema:

```bash
$CLI api agent run --schema
$CLI api tool execute --schema
$CLI api thread create --schema
$CLI api memory search --schema
```

Read `--schema` output as the contract:

- `command`: the usage string to run.
- `examples`: known-good command examples.
- `positionals`: required path/identity arguments.
- `input.required`: whether a JSON input argument is required.
- `input.schema`: combined CLI input schema. It may include both query fields and request-body fields.
- `schemas`: raw server route schemas for deeper debugging.

## JSON input model

`mastra api` accepts at most one inline JSON object as input. Do not use stdin or files unless the user explicitly wraps the command themselves.

For non-GET routes, the CLI splits the one JSON object into query parameters and request body according to the server route schema. This means a command can take both kinds of fields in one JSON argument.

Example pattern:

```bash
$CLI api thread create '{"agentId":"weather-agent","resourceId":"user_123","title":"CLI thread"}'
```

The CLI output is JSON only:

- Single resource: `{ "data": ... }`
- List: `{ "data": [...], "page": { "total": 0, "page": 0, "perPage": 0, "hasMore": false } }`
- Error: `{ "error": { "code": "...", "message": "...", "details": {...} } }`

Use `jq` when exploring:

```bash
$CLI api agent list | jq '.data'
$CLI api tool execute get-weather '{"location":"Berlin"}' | jq '.data'
```

## Self-help workflow for any task

When asked to call a resource:

1. Identify the likely resource/action words from the user request.
2. Run `api --help` and then the relevant nested `--help` to find the command.
3. If JSON input is needed or uncertain, run that command with `--schema`.
4. Copy one of the schema examples and adapt only the values.
5. If a command fails, inspect the JSON error envelope and then re-check `--schema`.

Useful error handling:

- `INVALID_JSON`: fix quoting; input must be one JSON object.
- `MISSING_INPUT`: run the same command with `--schema` and supply required JSON.
- `MISSING_ARGUMENT`: provide the positional shown by `--help` / `--schema`.
- `HTTP_ERROR`: the server rejected the request; inspect `error.details`, then compare against `schemas` from `--schema`.
- `REQUEST_TIMEOUT`: retry with a larger timeout, especially workflow execution: `--timeout 120000`.
- `SERVER_UNREACHABLE`: verify the server and `--url`.

## Route-level discovery for debugging

If the CLI behavior seems wrong, inspect the route-derived schema manifest directly:

```bash
curl -fsS http://localhost:4111/api/system/api-schema | jq '.routes[] | select(.path | contains("/memory"))'
```

This helps determine whether a field belongs in path params, query params, or body schema. Prefer this over guessing.

To find one route quickly, filter by method and path:

```bash
curl -fsS http://localhost:4111/api/system/api-schema \
  | jq '.routes[] | select(.method == "POST" and .path == "/tools/:toolId/execute") | {pathParamSchema, queryParamSchema, bodySchema, responseShape}'
```

## Known usability notes

- Tool and MCP tool execution accept raw tool input; the CLI wraps it as the route `data` field when needed. Explicit `{ "data": ... }` also works.
- Workflow resume only works for suspended workflow runs. A completed or running workflow may return a server error.
- Working memory update requires the agent's memory to have working memory enabled.
- Some commands may return empty lists because the test project has no matching stored data yet; create or run related resources first.

## Local test project tips

For this repository layout, a useful smoke sequence is:

```bash
CLI="node ../../work/mastra/packages/cli/dist/index.js"
$CLI api agent list
$CLI api tool list
$CLI api tool execute get-weather '{"location":"Berlin"}'
$CLI api workflow list
$CLI api log list
```

If a maintained project test script exists, use it for broad coverage:

```bash
./test-mastra-api-cli.sh
```
