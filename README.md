# Mastra Studio to CLI - Testing

Current mastra api command tree:

```bash
mastra api agent list [input]
mastra api agent get [agentId]
mastra api agent run [agentId] [input]

mastra api workflow list [input]
mastra api workflow get [workflowId]
mastra api workflow run start [workflowId] [input]
mastra api workflow run list [workflowId] [input]
mastra api workflow run get [workflowId] [runId]
mastra api workflow run resume [workflowId] [runId] [input]
mastra api workflow run cancel [workflowId] [runId]

mastra api tool list [input]
mastra api tool get [toolId]
mastra api tool execute [toolId] [input]

mastra api mcp list [input]
mastra api mcp get [id]
mastra api mcp tool list [serverId] [input]
mastra api mcp tool get [serverId] [toolId]
mastra api mcp tool execute [serverId] [toolId] [input]

mastra api thread list [input]
mastra api thread get [threadId]
mastra api thread create [input]
mastra api thread update [threadId] [input]
mastra api thread delete [threadId] [input]
mastra api thread messages [threadId] [input]

mastra api memory search [input]
mastra api memory current get [input]
mastra api memory current update [input]
mastra api memory status [input]

mastra api trace list [input]
mastra api trace get [traceId]

mastra api log list [input]

mastra api score create [input]
mastra api score list [input]
mastra api score get [scoreId]

mastra api dataset list [input]
mastra api dataset get [datasetId]
mastra api dataset create [input]
mastra api dataset items [datasetId] [input]

mastra api experiment list [datasetId] [input]
mastra api experiment get [datasetId] [experimentId]
mastra api experiment run [datasetId] [input]
mastra api experiment results [datasetId] [experimentId] [input]
```

Global flags:

```bash
--url <url>
--header <header...>
--timeout <ms>
--pretty
```

Commands that accept JSON input also get:

```bash
--schema
```