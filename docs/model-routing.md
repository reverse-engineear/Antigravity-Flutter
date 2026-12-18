# Task models and the fallback chain

One model is selected in the picker; routing lets three jobs use a different
one and gives a failing provider more than one place to go.

## Roles

`AppSettings.taskModels` maps a role to a model **label** (the same label the
picker shows). An empty or unknown entry falls back to the selected model, so a
deleted custom model does not break a run.

| Role | Used by | Default |
| --- | --- | --- |
| `editor` | The agent loop: every streamed turn, tool call and repair. | Selected model |
| `planner` | The dev pipeline's requirement, plan, file and repair prompts (`_pipelineComplete`). | Selected model |
| `summarizer` | Context compaction (`summarizeHistory`). | Selected model |

Values are adjusted in Settings → Models ("Editor model", "Planner model",
"Summarizer model"). `AppState.modelForRole` resolves the label through
`_findModel`, which searches built-ins, custom models and the last fetched
model list.

`editor` is applied when a run starts: the loop's `selectedModel` is set to it
for the duration. That is not saved as the picker default — the explicit picker
choice is still what a new conversation shows until a run starts. The pipeline
and compaction build their own provider client for their role's model, so a
Gemini planner can run while the editor is an OpenAI-compatible model.

Compaction still triggers on the **editor's** context budget; only the summary
request uses the summarizer. If summarization fails, the oldest messages are
dropped as before.

## Fallback chain

`allowModelFallback` enables failover. The chain is:

1. `modelFallbackLabel` (the legacy single choice, still the head), then
2. `modelFallbackChain` (extra labels, in order).

`AppState.modelFallbackChain` merges them, drops blanks and duplicates. The
Settings row edits it as a comma-separated list; unknown labels are ignored and
reported, and saving keeps the first entry in `modelFallbackLabel` for older
call sites and settings files.

In the agent loop a turn that ends with a **retryable** gateway failure
(rate limit, unavailable, 5xx, network, timeout) removes the failed assistant
turn and continues with the next chain model, adding one
`[Fallback] … Continue this turn with <model>` user message per switch. A model
already tried in that turn is never retried, and when the chain is exhausted the
failure is reported instead of looping. Non-retryable failures (auth, bad
request, context length) do not switch models; the chain cannot fix them.

Each attempt builds a fresh client from its model (`ResilientLlmClient`'s
factory), so a cross-provider fallback uses the right API shape and key. The
gateway retry count applies per model before moving down the chain.

## Tests

`test/agent_routing_test.dart`:

- routing and chain JSON round-trip, older settings load empty, malformed
  entries are dropped;
- an unset/unknown role resolves to the selected model, unknown roles are not
  stored;
- the chain dedupes, drops unknown labels and keeps the legacy label first;
- the editor role selects the model before the first request;
- a scripted retryable failure walks `Gemini 3 Pro → GPT-4o mini →
  Gemini 3 Flash` in order and records both fallback notices;
- when the chain is exhausted the last error is reported and the run stops.

The loop tests use a scripted `LlmClient`, not a live provider (no provider is
reachable in this environment).

## Limits

- Routing is per label, not per provider/endpoint: two models with the same
  label are the same choice.
- Only the agent loop fails over. Pipeline and summarizer calls report their
  failure; they do not walk the chain.
- Fallback changes the loop's in-memory model for the rest of the run; the
  picker's saved default is unchanged until the user picks again.
