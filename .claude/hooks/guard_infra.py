#!/usr/bin/env python3
"""Claude Code PreToolUse hook: stop risky infrastructure commands.

Reads the hook event as JSON on stdin. Prints a "deny" or "ask" decision, or
nothing, which leaves the command to the normal permission flow.

Commands that destroy things or reveal secrets are denied. Known read-only
commands pass. Every other kubectl, helm or terraform command asks a person,
so a subcommand this file has never heard of is not silently allowed.

This catches mistakes. It is not a security boundary: a shell offers endless
ways to hide a command (see KNOWN_GAPS in tests/test_guard_infra.py). The
boundary is the read-only identity in examples/k8s-readonly-access.
"""

import json
import re
import shlex
import sys

DENY, ASK = "deny", "ask"

TOOLS = {"kubectl", "helm", "terraform", "tofu"}
MENTIONS_TOOL = re.compile(r"\b(kubectl|helm|terraform|tofu|k3s)\b")
SHELLS = {"sh", "bash", "zsh", "dash", "eval", "ssh"}
# These print or search text, so a tool name in their arguments is not a command.
TEXT_ONLY = {"echo", "printf", "grep", "rg", "git", "gh", "man", "which", "type"}
SEPARATORS = set(";&|()<>\n")
ASSIGNMENT = re.compile(r"^[A-Za-z_]\w*=")

KUBECTL_READS = {
    "api-resources", "api-versions", "cluster-info", "describe", "diff", "events",
    "explain", "get", "logs", "top", "version", "wait", "help",
}
HELM_READS = {
    "env", "history", "lint", "list", "ls", "search", "show", "status", "template",
    "version", "help",
}
TERRAFORM_READS = {"fmt", "graph", "init", "plan", "providers", "validate", "version"}

# Global flags that take a separate value, so the value is not read as the verb.
VALUE_FLAGS = {
    "-n", "--namespace", "--context", "--cluster", "--user", "--kubeconfig", "-s",
    "--server", "--token", "--as", "--as-group", "--request-timeout", "--kube-context",
    "-o", "--output", "-l", "--selector", "-c", "--container", "-f", "--filename",
}
IDENTITY_FLAGS = {
    "--kubeconfig", "--context", "--kube-context", "--cluster", "--user", "--token",
    "--as", "--as-group", "--server", "-s",
}


def split_commands(command):
    """Split a shell line into simple commands, each a list of words."""
    command = command.replace("\\\n", " ")
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|()<>\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    commands, words = [], []
    for token in lexer:
        if token and set(token) <= SEPARATORS:
            commands.append(words)
            words = []
        else:
            words.append(token)
    commands.append(words)
    return [words for words in commands if words]


def positionals(args):
    """Return the arguments that are neither flags nor the values of known flags."""
    result, skip = [], False
    for arg in args:
        if skip:
            skip = False
        elif arg.startswith("-"):
            skip = arg in VALUE_FLAGS
        else:
            result.append(arg)
    return result


def has_flag(args, *names):
    return any(arg.split("=", 1)[0] in names for arg in args)


def is_secret(word):
    """True for secret, secrets, secret/name, secrets.v1 and pods,secrets."""
    kinds = (re.split(r"[/.]", part, maxsplit=1)[0] for part in word.lower().split(","))
    return any(kind in {"secret", "secrets"} for kind in kinds)


def check_kubectl(args):
    words = positionals(args)
    verb = words[0] if words else "help"
    if verb in {"delete", "drain"}:
        return DENY, f"kubectl {verb} removes running resources"
    if verb == "replace" and has_flag(args, "--force"):
        return DENY, "kubectl replace --force deletes the object first"
    if verb in {"get", "describe"} and any(is_secret(word) for word in words[1:]):
        return DENY, "this reads Kubernetes Secrets"
    if verb == "config" and has_flag(args, "--raw"):
        return DENY, "this prints cluster credentials"
    if has_flag(args, *IDENTITY_FLAGS):
        return ASK, "this selects a different cluster or identity"
    if verb == "get" and has_flag(args, "--raw"):
        return ASK, "kubectl get --raw can read any API path"
    if verb == "apply" and any(
        arg in {"--dry-run=client", "--dry-run=server"} for arg in args
    ):
        return None
    if verb in KUBECTL_READS or words[:2] in (["auth", "can-i"], ["rollout", "status"]):
        return None
    return ASK, f"kubectl {verb} is not on the read-only list"


def check_helm(args):
    words = positionals(args)
    verb = words[0] if words else "help"
    if verb in {"uninstall", "delete", "un", "del"}:
        return DENY, f"helm {verb} removes a release"
    if has_flag(args, *IDENTITY_FLAGS):
        return ASK, "this selects a different cluster or identity"
    if verb in HELM_READS:
        return None
    return ASK, f"helm {verb} is not on the read-only list"


def check_terraform(args):
    words = positionals(args)
    verb = words[0] if words else "help"
    if verb == "destroy" or has_flag(args, "-destroy", "--destroy") and verb == "apply":
        return DENY, "this destroys infrastructure"
    if verb == "apply" and has_flag(args, "-auto-approve", "--auto-approve"):
        return DENY, "this applies without a reviewed plan"
    if words[:2] == ["state", "rm"]:
        return DENY, "this removes resources from Terraform state"
    if verb in TERRAFORM_READS or verb == "help" or words[:2] == ["state", "list"]:
        return None
    return ASK, f"terraform {verb} is not on the read-only list"


def check_words(words):
    """Yield a finding, or None, for each tool call inside one simple command."""
    # $(...) and `...` run even inside double quotes.
    for word in words:
        for inner in re.findall(r"\$\((.*)\)|`([^`]*)`", word, flags=re.DOTALL):
            yield check_command("".join(inner))

    names = [word.rsplit("/", 1)[-1] for word in words]
    first = next((n for w, n in zip(words, names) if not ASSIGNMENT.match(w)), "")
    if first in TEXT_ONLY:
        return
    if any(word.startswith("KUBECONFIG=") for word in words):
        yield ASK, "this selects a different kubeconfig"

    for index, name in enumerate(names):
        rest = words[index + 1 :]
        if name in {"k3s-uninstall.sh", "k3s-agent-uninstall.sh", "k3s-killall.sh"}:
            yield DENY, f"{name} takes down the k3s node"
        elif name in SHELLS:
            for word in rest:
                if any(c.isspace() for c in word):
                    yield check_command(word)
        elif name in TOOLS:
            if name == "kubectl":
                yield check_kubectl(rest)
            elif name == "helm":
                yield check_helm(rest)
            else:
                yield check_terraform(rest)
            return


def check_command(command):
    """Return (decision, reason) for a shell command, or None to stay out of it."""
    try:
        commands = split_commands(command)
    except ValueError:
        if MENTIONS_TOOL.search(command):
            return ASK, "the guard could not parse this command"
        return None
    findings = [f for words in commands for f in check_words(words) if f]
    return next((f for f in findings if f[0] == DENY), findings[0] if findings else None)


def main():
    event = json.load(sys.stdin)
    finding = check_command(event["tool_input"]["command"])
    if finding is None:
        return
    decision, reason = finding
    if decision == DENY:
        reason += ". Give the person the exact command to run instead."
    output = {
        "hookEventName": "PreToolUse",
        "permissionDecision": decision,
        "permissionDecisionReason": f"guard_infra: {reason}",
    }
    print(json.dumps({"hookSpecificOutput": output}))


if __name__ == "__main__":
    main()
