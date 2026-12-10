# System-level agenix secrets (root services). The private age key lives at
# /etc/age/<Host>.key (never in git — see secrets.nix for how to add a host).
#
# User-facing secrets (the opencode secrets/ dir, the M2 App .pem) are wired in
# ./hm-secrets.nix (home-manager agenix); the same age key decrypts both.
{
  config,
  lib,
  ...
}:
{
  # NOTE: the user-facing secrets (HM agenix) are wired in ./hm-secrets.nix,
  # which the host configs add to home-manager.users.melody.imports — it is an
  # HM module, NOT part of this NixOS module's imports.

  # The llama-swap unit reads LLAMA_SWAP_KEY from an EnvironmentFile. The secret
  # is an env-file (`LLAMA_SWAP_KEY=<token>`), mode 0400 root:root — systemd
  # (PID1, root) reads EnvironmentFile for a DynamicUser service, so the service
  # sees the var even though it cannot read the file itself.
  #
  # Its config uses `${env.LLAMA_SWAP_KEY}`: if the file/key is missing the
  # service fails to load its config (loud), never silently opens an unauthed
  # endpoint. See modules/llm/llama-swap/default.nix + docs/multi-host-refactor.md.
  age.secrets.llama-swap-service-env = {
    file = ../../secrets/llama-swap-service-env.age;
    mode = "0400";
  };

  systemd.services.llama-swap.serviceConfig = lib.mkIf config.services.llama-swap.enable {
    EnvironmentFile = config.age.secrets.llama-swap-service-env.path;
  };
}
