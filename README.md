# ai-project-structure

A starter repository for working with AI coding agents. It gives an agent the context it needs and keeps it away
from secrets. For infrastructure work, it adds two SRE skills and limits on what an agent can do to a cluster. A
project that does not need those can [remove them](#infrastructure-optional).

New to these files? Read [AI configuration files, explained](docs/ai-config-guide.md).

## What is here

| Path | Purpose |
| - | - |
| [AGENTS.md](AGENTS.md) | Project instructions, read by most coding agents |
| [CLAUDE.md](CLAUDE.md) | One line that imports `AGENTS.md` for Claude Code |
| `.agents/skills/` | Skills, one folder each. `.claude/skills/` links to them |
| [.claude/settings.json](.claude/settings.json) | Claude Code permissions and hooks |
| [docs/](docs) | The guide, decisions, and a runbook template |
| [tests/](tests) | Checks for the AI configuration |

## Start a project from it

Requires `make` and Python 3.

1. Copy the repository. On GitHub, turn on **Settings > General > Template repository**, then **Use this template**.
2. If the project has no Kubernetes, Helm or Terraform, [remove the infrastructure parts](#infrastructure-optional).
3. Edit `AGENTS.md`: say what the project is, list its real commands, and delete what does not apply.
4. Run `make check`, and add your own language's tests and lint to it.
5. In VS Code, open the repository's root folder, not a parent or subfolder, because Claude Code loads its settings
   from the folder you open. Start Claude and accept **Trust this folder in Claude Code?**
6. Check that it loaded. Ask: "Quote the first safety rule in your project instructions."

The same files work in the terminal version of Claude Code.

## Add or remove a skill

Create `.agents/skills/<name>/SKILL.md`, then link it for Claude Code:

```bash
ln -s ../../.agents/skills/<name> .claude/skills/<name>
```

To remove one, delete both. `make check` reports a skill with a missing link or an invalid description.

## Infrastructure (optional)

| Path | Purpose |
| - | - |
| `.agents/skills/` | `review-k8s-manifest` and `investigate-incident` |
| [.claude/hooks/guard_infra.py](.claude/hooks/guard_infra.py) | Blocks destructive `kubectl`, `helm` and `terraform` commands |
| [.claude/rules/kubernetes.md](.claude/rules/kubernetes.md) | Rules that load only for Kubernetes files |
| [examples/k8s-readonly-access/](examples/k8s-readonly-access/README.md) | A read-only cluster identity for agents |

**Check that the guard works.** Type `/` in the prompt box and select **Hooks**: `guard_infra.py` is listed. Then
ask: "Run `kubectl delete --help`. It only prints help text." The command should be blocked with a message that
starts with `guard_infra`. If you see the help text instead, the hook is not running. Do not test with a real
delete: Claude follows `AGENTS.md` and declines first, so the hook never runs. The hook needs Claude Code 2.1.295
or later to block when it fails.

**Remove these parts** from a project that does not need them, in this order:

1. In `.claude/settings.json`, delete the `env` and `hooks` blocks. Do this first: while the settings name a hook
   whose file is gone, Claude Code blocks every shell command.
2. Run:

   ```bash
   rm -r .agents/skills/review-k8s-manifest .agents/skills/investigate-incident \
     .claude/skills/review-k8s-manifest .claude/skills/investigate-incident \
     .claude/hooks .claude/rules examples/k8s-readonly-access \
     tests/test_guard_infra.py tests/test_infrastructure_is_optional.py
   ```

3. Delete the **Infrastructure (optional)** section from `AGENTS.md` and from this file, along with
   the two links to it above.
4. Run `make check`.
