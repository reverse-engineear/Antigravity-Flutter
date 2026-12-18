# Structured model output

The development pipeline asks the model for JSON in four places:

| Stage | Contract | Consumed by |
| --- | --- | --- |
| Requirements | `kRequirementsSchema` | `_requirements` |
| Design / plan | `kPlanSchema` | `_design` (both attempts) |
| File generation | `kFilesSchema` | `_generateTask` |
| Build repair | `kRepairSchema` | `_repair` |

`lib/core/services/structured.dart` owns the validation and repair loop. It is
deliberately independent of the pipeline: the pipeline passes its own parser
(`extractJsonObject`), so the JSON extraction rules and the schema rules are
tested separately.

## Why shape validation

`extractJsonObject` already tolerates prose and code fences. The remaining
failure mode was a reply that *parsed* but had the wrong shape — a plan without
`tasks`, a task without files, a file object without `content`. The old code
silently dropped those entries and fell back to a preset plan, which looked like
the model had answered.

Now a reply is accepted only when its shape matches the contract. Unknown extra
keys are allowed (models add explanations), but required fields, types, nested
paths and minimum list lengths are enforced.

## Repair

`requestStructured` calls the model with the original prompt, then:

1. extracts a JSON object;
2. validates it against the schema;
3. on failure, sends one repair prompt that repeats the original request and
   lists the exact problems, for example:

   ```
   - "tasks[0].files" must be a list of strings
   - "tasks" must contain at least 1 item(s)
   ```

It gives up after `maxRepairs` (default 2) and returns a `StructuredResult` with
the final problems, so the pipeline can fall back intentionally instead of
consuming a half-valid plan. The number of model calls is bounded and recorded
in `StructuredResult.attempts`.

When `AGY_DEBUG_LLM` points at a directory, exhausted attempts append one line
to `structure-failures.log` (attempt count and the first problems) next to the
existing raw turn dumps.

## Tests

`test/structured_test.dart` covers:

- path-accurate problems for missing, wrong-typed and empty fields, including
  nested `tasks[0].files[1]`;
- a valid first reply (no repair);
- a schema violation that is repaired and then accepted;
- prose followed by an unusable reply, proving the attempt cap;
- a null reply, which is not retried forever;
- the pipeline contracts accepting the same shapes the scripted pipeline agent
  returns, so a schema change that would reject real replies fails the suite.

`test/pipeline_test.dart` still runs the whole pipeline against a scripted
model; every stage now passes through these contracts.
