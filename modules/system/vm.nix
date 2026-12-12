{ pkgs, ... } :
{
  virtualisation.podman.enable = true;

  # KVM + libvirt (virt-manager is in home/melody.nix). swtpm = vTPM for
  # Win11 guests (2026-12: Windows VM for the HDD BitLocker->btrfs migration);
  # OVMF/UEFI firmware ships with the qemu package and the libvirtd module
  # exposes it under /run/*/nix-ovmf automatically.
  virtualisation.libvirtd.enable = true;
  virtualisation.libvirtd.qemu.swtpm.enable = true;
  users.groups.libvirt.members = [ "melody" ];
  environment.systemPackages = with pkgs; [ virt-viewer ];
}
