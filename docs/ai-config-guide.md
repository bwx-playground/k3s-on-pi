# AI configuration files, explained

Checked against the vendors' documentation on 2026-12-26. These tools change monthly, so follow the links before
relying on a detail. The Kubernetes files named here are optional, so your project may not have them.

## The idea behind all of them

A model starts each session knowing nothing about your project. Every file here answers one of four questions:

| Question | Mechanism | Infrastructure comparison |
| - | - | - |
| What should it always know? | Instructions: `AGENTS.md` | The onboarding page for a new engineer |
| How do we do this task? | Skills: `SKILL.md` | A runbook, opened when needed |
| What can it reach? | Tools: shell commands, MCP servers | Network access and integrations |
| What is it not allowed to do? | Permissions, hooks, credentials | Admission control and RBAC |

Two rules explain most design choices:

1. **Context is a budget.** Text loaded in every session costs tokens and competes for attention. Put only what is
   always needed in `AGENTS.md`, and the rest in files that load on demand.
2. **Instructions are requests, not controls.** A model usually follows `AGENTS.md`, but nothing forces it to. If
   breaking a rule would hurt, enforce it outside the model.

## The names you asked about

| You wrote | Real name | Is it a standard? |
| - | - | - |
| AGENT.MD | `AGENTS.md`, plural | Yes, an [open format](https://agents.md/) under the Linux Foundation |
| SKILLS.MD | `SKILL.md`, singular, one per skill folder | Yes, the [Agent Skills specification](https://agentskills.io/specification) |
| USAGE.MD | None | No tool documentation we checked loads it. Put usage in `README.md` |

Names matter: a tool ignores a file whose name it does not expect, and usually says nothing.

## AGENTS.md: what the agent always knows

Plain Markdown with no required fields. In a large repository, a subfolder can have its own, and the closest one
to the edited file takes precedence.

Write what the agent cannot work out from the code: exact commands, safety rules, conventions that differ from the
default. Leave out descriptions of the folder structure and anything a linter already enforces.

**Keep it short, and write it yourself.** [One study](https://arxiv.org/html/2602.11988v1) found that files written
by a model slightly lowered the success rate and raised cost by over 20%. Files written by developers helped by
about 4%, also at a higher cost. Start small, and add a line when an agent makes the same mistake twice.

### Which tool reads what

| Tool | Reads | Notes |
| - | - | - |
| [Claude Code](https://code.claude.com/docs/en/memory) | `CLAUDE.md`, or `AGENTS.md` when there is no `CLAUDE.md` or `CLAUDE.local.md` | Here `CLAUDE.md` imports `AGENTS.md`, so both cases work |
| [OpenAI Codex](https://learn.chatgpt.com/docs/agent-configuration/agents-md) | `AGENTS.md` | Stops at 32 KiB in total by default |
| [GitHub Copilot](https://docs.github.com/en/copilot/reference/custom-instructions-support) | `.github/copilot-instructions.md`, and `AGENTS.md` in some products | Chat on github.com does not read `AGENTS.md` |
| [Gemini CLI](https://geminicli.com/docs/cli/gemini-md/) | `GEMINI.md` | Set `context.fileName` to `["AGENTS.md"]` in `.gemini/settings.json` |
| [Cursor](https://docs.grok.com/build/agents-window/rules.md) | `AGENTS.md` and `.cursor/rules/*.mdc` | Cursor's documentation now redirects to Grok Build |

### Path-scoped rules

Instructions that load only when the agent works with matching files. In Claude Code they are
`.claude/rules/*.md` with a `paths` list. See `.claude/rules/kubernetes.md`. Copilot's version is
`.github/instructions/*.instructions.md`.

## SKILL.md: how to do one task

A skill is a folder with a `SKILL.md`, and optionally scripts and reference files. It loads in stages:

1. At startup the agent sees only each skill's `name` and `description`, roughly 100 tokens.
2. When a task matches, it reads the whole `SKILL.md`.
3. It opens the other files only if the instructions send it there.

So **the description decides whether the skill is ever used**. Say what it does and when to use it, with the words
you would type. Compare the two in [.agents/skills](../.agents/skills).

Good candidates are procedures you repeat and explain the same way each time: incident triage, manifest review,
postmortems, upgrades. In Claude Code, add `disable-model-invocation: true` to a skill that only you should start.

## Permissions and hooks: what is enforced

These are specific to each tool. This repository sets them up for Claude Code in
[settings.json](../.claude/settings.json).

- **Permissions** match commands against patterns: deny first, then ask, then allow. They are simple, but a rule for
  `kubectl delete *` does not match `kubectl -n prod delete deploy web`.
- **Hooks** run your own program at set moments. `.claude/hooks/guard_infra.py` runs before each
  shell command and finds the real verb. It denies destructive commands and Secret reads, and asks about anything
  it does not know to be read-only.

A hook that crashes lets the command through unless `onFailure` is `"block"`, as it is here. The hook also has gaps,
such as `k=kubectl; $k delete pod web-0`. They are listed as `KNOWN_GAPS` in
`tests/test_guard_infra.py`.

**The real boundary is the credential.** With the read-only identity in `examples/k8s-readonly-access/`,
the API server refuses the delete however the command is written, and whichever AI tool sent it.

### In VS Code

The Claude Code extension [uses the same settings files](https://code.claude.com/docs/en/vs-code-settings) as the
terminal version, so the permissions, hook and skills here apply. Three things differ from what you may expect:

- **Conversations start in auto mode** by default: a second model reviews most actions instead of asking you. The
  hook's refusals and questions still apply. A project cannot change the starting mode. To approve more yourself,
  click the mode name in the prompt box and pick **Manual**.
- **Claude can read your integrated terminal.** File rules and hooks do not filter that text, so a Secret you
  printed there could reach the model. This template makes Claude ask first, through the
  `mcp__claude-vscode__getTerminalCommands` rule. Read the text in the prompt before you allow it.
- **Your open file and selection are sent too.** The path of the open file and any text you select go with your
  message, except text from files that Git ignores. Do not select credentials.

### Credit in commits

By default, Claude Code adds a co-author line to commits and a footer to pull requests. The
[`attribution`](https://code.claude.com/docs/en/settings-reference#attribution) block in
[settings.json](../.claude/settings.json) turns both off, along with the session link that cloud sessions add.
`AGENTS.md` repeats the rule for other tools, which do not read that file. If your team wants the credit, remove both.

## MCP: connecting other systems

[Model Context Protocol](https://code.claude.com/docs/en/mcp) servers give an agent tools for systems such as Grafana
or a ticket tracker. Claude Code reads project servers from `.mcp.json`. Codex reads `.codex/config.toml`.

This template has none, because `kubectl`, `gh` and `terraform` already work from the shell. Add one when there is no
good command line tool, or when you want to offer a few narrow operations instead of a shell. Treat a server like any
dependency: it runs with your credentials, and what it returns can contain hostile instructions.

## The rest, and when to care

| File | What it does | Add it when |
| - | - | - |
| `.claude/settings.local.json`, `CLAUDE.local.md` | Your personal settings, not committed | You want something your team does not |
| `~/.claude/`, `~/.codex/` | Your defaults for every project | You repeat the same preference in each project |
| `.claude/agents/*.md`, `.github/agents/*.md` | Subagents: separate context, own tool limits | Noisy work, such as reading logs, fills up the main session |
| `.claude/commands/*.md` | Older single-file prompts | Use a skill instead |
| `.github/prompts/*.prompt.md` | Copilot's reusable prompts | You use Copilot |
| Plugins | Bundles of skills, hooks and servers | You share the same setup across repositories |

## Learn by doing

Each exercise takes a session, and builds on the one before.

1. **See the effect of context.** Ask an agent to review `rbac.yaml`. Rename `AGENTS.md` and `CLAUDE.md`, start a new
   session, ask again, and compare. Restore the files.
2. **Tell guidance from enforcement.** Ask Claude Code to run `kubectl delete pod does-not-exist`. It will probably
   decline by itself, because `AGENTS.md` says so: that is guidance. Then ask it to run `kubectl delete --help`, which
   is harmless. Now the hook blocks it: that is enforcement. Find the line in the hook that did it, then add a rule
   of your own with its test.
3. **Find the boundary on your k3s Pi.** Set up read-only access from `examples/k8s-readonly-access/`. In your own terminal, run
   one of the `KNOWN_GAPS` with `KUBECONFIG=.kube/ai-reader.yaml` exported. The hook would miss it, and the API server
   refuses it.
4. **Write a skill.** Take a task you did twice this month and write its `SKILL.md`. Test it on three real cases,
   including one where it should not start.
5. **Break something on purpose.** Deploy an image tag that does not exist to the Pi and ask the agent to investigate.
   Compare its evidence with yours, then improve the skill.
