# 1. AI configuration layout

**Date:** 2026-12-26
**Status:** proposed

## Context

The AI configuration comes from the `agent-ready-template` repository. It should work with more than one AI tool, stay
small enough to understand, and be safe to use near a real cluster. The daily tool is Claude Code in VS Code, so only
that tool gets its own enforcement.

## Decisions

1. **`AGENTS.md` is the only instruction file with content.** Most tools read it. `CLAUDE.md` imports it: current
   Claude Code reads `AGENTS.md` by itself, but stops doing so once someone adds a personal `CLAUDE.local.md`.
2. **Skills live in `.agents/skills/`**, which Codex and GitHub Copilot read. Claude Code reads `.claude/skills/`, so
   that folder holds symlinks. The cost is that Windows clones need symlink support in Git.
3. **Three layers of protection.** Instructions guide, the hook and permissions catch mistakes, and the read-only
   cluster identity is the boundary. Only the last one holds for every tool and every way to write a command. It covers
   the Kubernetes API, not SSH: an agent that can use a key with `sudo` on the Pi is held back only by the first two.
4. **Destructive commands are denied, not confirmed.** People approve prompts out of habit. A person can still run
   the command in their own terminal.
5. **No MCP server, subagent, or files for tools not in use.** Each one adds context, access or upkeep, so add
   one only when a real need repeats.

## Revisit when

- A second AI tool is used daily: give it an equivalent of the guard hook.
- Agents connect to the Pi often: give them their own SSH user without `sudo`.
- Agents need to change a cluster: do it through GitOps pull requests, not by widening the identity.
