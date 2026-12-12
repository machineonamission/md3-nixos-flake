# permissions.nix — permission rules for every OpenCode agent (v2).
#
# Design (2026-12-01): trust by default, minimal hard blocks. The coders are strong
# and run unattended with dozens of commands per turn, so in Builder everything runs.
# What makes that safe is NixOS, not patterns: the system is immutable without root
# (/nix/store, /etc and the boot entries need sudo, every switch is a rollbackable
# generation), so an unprivileged agent can only touch $HOME (git + OpenCode snapshots).
# The blocks are therefore:
#   1. privilege escalation (Builder and below). Howdy face unlock
#      (hardware/face-unlock.nix) answers sudo AND polkit, so with Melody at the desk
#      `sudo`, `pkexec`, `run0` and system-level `systemctl` changes would pass
#      silently. Denied in Builder, ask in System Admin, allowed in NO RESTRICTIONS.
#   2. `rm -r` of $HOME or / itself (every agent; never in the way of real work).
#   3. reading/writing the tokens in ~/.config/opencode/secrets (every agent).
#   4. FILE reads/searches/edits through the shell (every agent, 2026-12-12): cat/bat/
#      less/more, rg/ag, grep -r (and grep on an explicit path), sed -n / sed -i.
#      The opencode read/glob/grep/edit tools are permission gated, auto-load AGENTS.md
#      context and don't do CLI "surgery"; the shell is for RUNNING things. This is
#      steering, not a boundary: python -c, awk, jq etc. can still read files. The
#      global AGENTS.md + memory carry the instruction, the deny reminds the model.
#      Bare pipe filters stay allowed (`cmd | grep x`, `| head`, `| tail`, `| sed s/a/b/`):
#      each part of a pipeline is judged on its own, so `cat f | grep x` is blocked at
#      the `cat` part, while `nix build 2>&1 | grep error` is untouched.
# No other tool-preference rules, no edit locks, git push allowed (M2's own git identity).
# Modes: Isolated (no fs) < Planner (read-only shell, the rest asks) < Builder <
# System Admin (+ sudo on ask) < NO RESTRICTIONS.
#
# How v2 evaluates (core/src/permission.ts, permission/policy.ts, config/plugin/agent.ts):
#   * an agent's list = its built-in rules ++ `global` (from every loaded config,
#     including a project's opencode.json) ++ its own `agents.<id>.permissions`;
#     the LAST matching rule wins, no match = ask. The built-in base is `* * allow`
#     (+ ask on *.env reads).
#   * `*` matches anything INCLUDING `/` and spaces; a trailing ` *` also matches
#     nothing (`sudo *` matches `sudo`). No literal `*`, no "and not": a later
#     `allow *foo*` re-allows EVERY command containing foo. read/edit resources inside
#     the project are RELATIVE, outside it canonical ABSOLUTE (`edit /*` = outside the
#     project). `~`/`$HOME` are expanded for read/edit/external_directory, NOT shell.
#   * shell resources are the raw text of EACH part of a compound command, redirects
#     included (`a | b; c` = three resources, all must pass), so `x && sudo y` is
#     caught by `sudo *` and no `* sudo *` forms are needed.
#   * with any shell deny configured, a command the scanner can't parse (eval, dynamic
#     execution) is refused with "rewrite it without eval".
#   * an ASK is settled by saved "Allow always" approvals (DB table `permission`, per
#     project, every agent); a DENY is final.
#   * subagents run with THEIR agent's rules -> `general` is pinned to Builder's.
#   * the tool list a model sees is filtered by its policy, and `global` is also
#     appended to the hidden tool-less title/summary agents (built-in `* * deny`), so
#     `global` holds denies only.
#   * a turn's agent is fixed when it starts; a switch applies from the next message.
#   * the `grep` action's resource is the REGEX, not the path, so the grep TOOL can't be
#     path-gated (it can search the secrets dir; read/edit/shell guards don't cover it).
#
# Built-in `build` (the UI falls back to it when it loses the selection: the
# 2026-12-01 "vape carts" session silently went M2.2 -> build, and global then asked
# for every command) and `plan` are hidden and carry Builder / Planner rules.
{ home }:
let
  inherit (builtins) map concatMap;
  rule = effect: action: resource: { inherit action resource effect; };
  allow = rule "allow";
  ask = rule "ask";
  deny = rule "deny";

  # File access through the shell (block 4 in the header). Patterns are matched against
  # each pipeline part separately, and the last match wins, so these (in `guards`) beat
  # every allow above them, Planner's allowlist and Builder's `allow shell *` included.
  #
  # Pure file readers/searchers: denied outright. `cat *` also catches `cat > f <<EOF`.
  readers = [ "cat" "bat" "less" "more" "rg" "ag" ];
  # Common prefixes that run another command.
  prefixes = [ "env" "command" "exec" "time" "nice" "xargs" ];
  # `xargs grep ...`, `find . -exec cat {} +`, etc.
  viaXargsFind = c: [
    "xargs * ${c} *"
    "find * -exec ${c} *"
    "find * -execdir ${c} *"
  ];
  reader = c:
    [ "${c} *" "/*/${c} *" ] # plain and absolute-path (/run/current-system/sw/bin/cat)
    ++ map (p: "${p} ${c} *") prefixes
    ++ viaXargsFind c;
  # grep: recursive flags (-r, -R, -rn, -ir, ...) or an explicit path operand. A bare
  # `grep pattern file` can't be told apart from a pipe filter, so that stays allowed.
  recursiveFlags = concatMap (p: [ "-${p}r*" "-${p}R*" ]) [ "" "i" "n" "I" "E" "l" "H" ];
  grepForms = g:
    map (f: "${g} ${f}") recursiveFlags
    ++ map (f: "${g} * ${f}") recursiveFlags
    ++ [
      "${g} --recursive*"
      "${g} * --recursive*"
      "${g} * /*"
      "${g} * ./*"
      "${g} * ../*"
      "${g} * ~*"
      "${g} * $HOME*"
    ];
  # sed: `-n` (the "print lines N-M of a file" idiom) and in-place edits. Plain
  # `| sed s/a/b/` filters stay allowed.
  sedForms = [
    "sed -n *"
    "sed -i*"
    "sed -ni*"
    "sed -Ei*"
    "sed -ri*"
    "sed -si*"
    "sed --in-place*"
    "sed * -i*"
    "sed * --in-place*"
  ];
  fileViaShell =
    concatMap reader readers
    ++ concatMap viaXargsFind [ "grep" "sed" ]
    ++ concatMap grepForms [ "grep" "egrep" "fgrep" ]
    ++ sedForms;

  # Every agent, last. `rm <flags> ~` etc. as a whole word, so `rm -rf ~/x/build`
  # is untouched.
  guards = [
    (deny "read" "~/.config/opencode/secrets/*")
    (deny "edit" "~/.config/opencode/secrets/*")
    (deny "shell" "*opencode/secrets*")
  ]
  ++ map (t: deny "shell" "rm * ${t} *") [
    "/"
    "~"
    "~/"
    "$HOME"
    "$HOME/"
    "\${HOME}"
    "/home"
    home
    "${home}/"
  ]
  ++ map (deny "shell") fileViaShell;

  # Privilege escalation, incl. polkit (Howdy-unlockable, see header).
  escalation = [
    "sudo *"
    "doas *"
    "pkexec *"
    "run0 *"
    "su *"
    "nixos-rebuild *--sudo*"
    "nixos-rebuild *--use-remote-sudo*"
  ]
  # system-level systemctl changes go through polkit; --user ones don't
  ++ map (v: "systemctl ${v} *") [
    "start" "stop" "restart" "reload" "try-restart" "reload-or-restart" "kill"
    "enable" "disable" "reenable" "mask" "unmask" "edit" "revert" "link" "preset"
    "set-property" "set-default" "isolate" "daemon-reload" "daemon-reexec"
    "set-environment" "unset-environment"
  ];
  userSystemctl = [
    (allow "shell" "systemctl --user *")
    (allow "shell" "systemctl * --user *")
  ];

  agent =
    { description, rules }:
    {
      mode = "all";
      inherit description;
      permissions = rules ++ guards;
    };

  builderRules = [
    (allow "edit" "*")
    (allow "shell" "*")
  ]
  ++ map (deny "shell") escalation
  ++ userSystemctl;

  # Planner: read-only commands run, anything else asks (Melody is watching in this
  # mode). Edits in the project, /tmp and plan files; elsewhere ask. File readers
  # (cat, rg, ...) are not listed: the opencode tools do that, and `guards` denies them.
  plannerShell = [
    (ask "shell" "*")
  ]
  ++ map (c: allow "shell" "${c} *") [
    "ls" "tree" "head" "tail" "wc" "file" "stat" "du" "df"
    "grep" "fd" "find" "locate" "which" "type" "realpath" "readlink" "basename" "dirname"
    "sort" "uniq" "cut" "tr" "awk" "sed" "jq" "yq" "diff" "cmp" "comm" "column" "nl" "xxd" "od" "strings"
    "echo" "printf" "true" "false" "test" "[" "pwd" "date" "printenv" "id" "whoami" "hostname" "uname"
    "ps" "pgrep" "free" "uptime" "lsblk" "lscpu" "lspci" "lsusb" "ip" "ss" "nvidia-smi" "sensors"
    "journalctl" "systemctl status" "systemctl --user status" "systemctl show" "systemctl --user show"
    "systemctl list-units" "systemctl --user list-units" "systemctl cat" "systemctl --user cat"
    "systemctl is-active" "systemctl --user is-active" "systemctl is-enabled" "systemctl --user is-enabled"
    "git status" "git log" "git diff" "git show" "git blame" "git branch" "git remote" "git rev-parse"
    "git ls-files" "git grep" "git config --get" "git describe" "git tag" "git stash list" "git fetch"
    "gh pr view" "gh pr list" "gh pr diff" "gh pr checks" "gh issue view" "gh issue list" "gh repo view"
    "gh run list" "gh run view" "gh api"
    "nix eval" "nix build" "nix flake show" "nix flake metadata" "nix path-info" "nix why-depends"
    "nix search" "nix log" "nix derivation show" "nix-store -q" "nixos-option" "nixos-rebuild build"
    "nixos-rebuild dry-build"
    "curl" "wget" "dig" "host" "ping"
  ]
  ++ map (deny "shell") escalation;

  plannerRules = [
    (allow "edit" "*")
    (ask "edit" "/*")
    (allow "edit" "/tmp/*")
    (allow "edit" "${home}/.opencode/plan/*")
  ]
  ++ plannerShell;
in
{
  # Every agent, built-ins included. Denies only (see header).
  global = guards;

  agents = {
    "M2.0 🛡️ Isolated" = agent {
      description = "No filesystem or shell: web research, thinking, skills, opencode tools. Anything touching files is denied.";
      rules = map (a: deny a "*") [
        "read"
        "edit"
        "glob"
        "grep"
        "shell"
        "external_directory"
        "subagent" # a subagent runs with ITS rules (`general` edits + shells)
      ];
    };

    "M2.1 📝 Planner" = agent {
      description = "Read-only research/planning while Melody watches. Read/glob/grep anything via the opencode tools; read-only shell commands (ls, git log/diff, gh view, nix eval/build, curl, journalctl, pipe filters like head/tail/grep, ...) run, every other command asks. File reads via shell (cat, rg, grep -r, sed -n/-i) are denied: use the tools. Edits in the project and /tmp run, elsewhere ask. No sudo.";
      rules = plannerRules;
    };

    "M2.2 🛠️ Builder" = agent {
      description = "Default, for unattended work. Every edit and command runs without asking: nix (nix-env/profile/shell, nixos-rebuild build), package managers, git push, anything as the user. Denied: privilege escalation (sudo/pkexec/run0, system-level systemctl changes; --user is fine), rm -r of ~ or /, the opencode secrets, and file reads/searches/edits through the shell (cat/bat/less/more, rg/ag, grep -r, sed -n/-i): use the opencode read/grep/glob/edit tools. Bare pipe filters (| grep, | head, | sed s/a/b/) are fine.";
      rules = builderRules;
    };

    "M2.3 🖥️ System Admin" = agent {
      description = "System management. Builder plus privilege escalation on ask (sudo, pkexec, nixos-rebuild switch --sudo, system systemctl). Behavioral: copy anything before overwriting or deleting it.";
      rules = [
        (allow "edit" "*")
        (allow "shell" "*")
      ]
      ++ map (ask "shell") escalation
      ++ userSystemctl;
    };

    "M2.5 ⚠️‼️ NO RESTRICTIONS" = agent {
      description = "DANGEROUS: everything allowed, sudo included. Only rm -r of ~ or /, the opencode secrets and file reads/edits through the shell (use the opencode tools) stay denied. Behavioral: confirm with Melody before anything destructive.";
      rules = [
        (allow "edit" "*")
        (allow "shell" "*")
      ];
    };

    # Built-ins, pinned so an accidental switch (or the UI's fallback) is harmless.
    build = {
      hidden = true;
      permissions = builderRules ++ guards;
    };
    plan = {
      hidden = true;
      # plan keeps its own edit lock (only ~/.opencode/plan); this adds the shell rules
      permissions = plannerShell ++ guards;
    };
    # The subagent Builder spawns for parallel work: Builder's rules, not the base.
    general.permissions = builderRules ++ guards;
  };
}