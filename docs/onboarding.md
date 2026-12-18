# First-run onboarding

A fresh install opens `OnboardingWizard` instead of the shell. It is three
steps and never starts an agent run on its own.

| Step | What it does |
| --- | --- |
| Workspace | Asks for a folder, proves it exists and is writable, then adopts it through `AppState.updateWorkspace`. |
| Provider | Picks Gemini, an OpenAI-compatible endpoint, or a local OpenAI-compatible server; saves the key through `updateApiKeys` (secret vault + settings) and the base URL; optional **Test connection**. |
| Sample task | Offers four starter prompts, keeps the chosen one in an editable box, and finishes setup. |

## The gate

`AppSettings.onboardingComplete` decides the home widget in `lib/main.dart`:

```dart
settings.onboardingComplete ? HubShell(state: state) : OnboardingWizard(state: state)
```

- New installs: the default is `false`, so setup runs.
- Existing settings files: `fromJson` treats a missing key as `true`, so an
  upgrade does not replay setup.
- Finishing (or **Set up later**) sets the flag, persists it through the normal
  debounced settings write, and rebuilds into the shell.

The wizard has no back door from Settings. Re-running it would rebuild the home
widget underneath an open settings dialog; the editable fields in Settings >
Models/Ui cover the same ground.

## Workspace step

- The path field is prefilled with `$HOME` (or the process directory).
- `Continue` on a missing path shows **Create folder** instead of silently
  creating directories; choosing it creates the path and adopts it.
- A file path is rejected with "That path is a file, not a folder."
- A writability probe (`.antigravity-write-test`, created and deleted) catches a
  read-only folder before the first tool call.
- There is no native folder chooser: the app does not depend on a file-picker
  plugin, so the path is typed or pasted. This is a known inconvenience.

## Provider step

- **Gemini** saves `geminiApiKey`; **OpenAI-compatible** saves `openaiApiKey`
  and `openaiBaseUrl`; **Local model** defaults the base URL to
  `http://localhost:11434/v1` and allows an empty key.
- Non-loopback base URLs must be `https`; loopback `http` is allowed for local
  servers.
- **Test connection** makes one real `listModels` request with the selected
  model (`Gemini 3 Pro`, `GPT-4o mini`, or `Local model`) and reports either the
  model count or the classified failure (using the same `ActionableError`
  guidance as the rest of the app). It is optional, and **Skip for now** moves
  on without saving a provider.
- Keys never enter a log or transcript; they go through `updateApiKeys`, which
  stores them in the secret vault and the settings file (directory 0700 on
  POSIX).

## Sample task step

- Four prompts: explain the workspace, run the tests, write a README, find one
  small bug.
- The chosen prompt is placed in the composer as a **draft** via
  `AppState.seedPrompt` / `takeSeededPrompt`. Nothing is sent; the user still
  presses Enter. If the composer is never built, the seed is simply unused.
- The summary card shows the workspace, provider/model, test result, and the
  fact that tool approvals remain on.

## Tests

`test/onboarding_test.dart`:

- fresh settings are incomplete; a settings file without the flag is complete;
- the flag round-trips through JSON;
- completing setup persists through the 400 ms debounce (loads a second store);
- the wizard flows workspace → provider → sample task, saving the OpenAI key,
  base URL and model, then sets the flag and leaves the prompt as a one-shot
  seed;
- a missing folder is explained and created on request;
- a file path is rejected;
- **Set up later** finishes without a workspace.

The workspace step in widget tests uses the `onWorkspace` seam instead of the
real `updateWorkspace`, so no git process or timeout timer outlives the test.
