# 1. AI configuration layout

**Date:** 2026-12-26
**Status:** proposed

## Context

The template should work with more than one AI tool, stay small enough to understand, and be safe to use near
real infrastructure. The daily tool is Claude Code in VS Code, so only that tool gets its own enforcement.

## Decisions

1. **`AGENTS.md` is the only instruction file with content.** Most tools read it. `CLAUDE.md` imports it: current
   Claude Code reads `AGENTS.md` by itself, but stops doing so once someone adds a personal `CLAUDE.local.md`.
2. **Skills live in `.agents/skills/`**, which Codex and GitHub Copilot read. Claude Code reads `.claude/skills/`, so
   that folder holds symlinks. The cost is that Windows clones need symlink support in Git.
3. **Three layers of protection.** Instructions guide, the hook and permissions catch mistakes, and the read-only
   cluster identity is the boundary. Only the last one holds for every tool and every way to write a command.
4. **Destructive commands are denied, not confirmed.** People approve prompts out of habit. A person can still run
   the command in their own terminal.
5. **No MCP server, subagent, or files for tools not in use.** Each one adds context, access or upkeep. The
   [guide](../ai-config-guide.md) says when to add them.

## Revisit when

- A second AI tool is used daily: give it an equivalent of the guard hook.
- Agents need to change a cluster: do it through GitOps pull requests, not by widening the identity.
