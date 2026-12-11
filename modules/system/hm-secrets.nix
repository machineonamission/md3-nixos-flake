# hm-secrets.nix — home-manager agenix wiring (melody's user). Imported by the
# hosts via home-manager.users.melody.imports (it is an HM module, NOT a NixOS
# one); a non-NixOS host (tablet) can import it directly too once it gets
# agenix + age.identityPaths set up.
#
# Files land at the paths OpenCode already references as {file:...}
# (modules/llm/opencode/settings.nix) — so the consuming configs stay
# byte-identical between "secret copied by hand" and "secret from agenix".
#
# agenix decrypts into $XDG_RUNTIME_DIR/agenix/ and symlinks these paths; the
# old hand-copied real files at the same paths are replaced (backed up first by
# scripts/init-secrets.sh).
{
  config,
  lib,
  ...
}:
let
  home = config.home.homeDirectory;
  sec = name: {
    file = ../../secrets/${name} + ".age";
    mode = "0400";
  };
in
{
  # the host age key, user copy (same private key as /etc/age/<Host>.key)
  age.identityPaths = [ "${home}/.config/age/keys.txt" ];

  age.secrets = {
    # consumed by opencode via {file:~/.config/opencode/secrets/<name>}
    home-assistant-token = sec "home-assistant-token" // {
      path = "${home}/.config/opencode/secrets/home-assistant-token";
    };
    ha-mcp-url = sec "ha-mcp-url" // {
      path = "${home}/.config/opencode/secrets/ha-mcp-url";
    };
    llama-swap-key = sec "llama-swap-key" // {
      path = "${home}/.config/opencode/secrets/llama-swap-key";
    };
    # read by the opencode serve unit's ExecStartPre (opencode service set)
    opencode-server-password = sec "opencode-server-password" // {
      path = "${home}/.config/opencode/secrets/opencode-server-password";
    };
  };
}
