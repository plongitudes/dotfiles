# Raspberry Pi OS (Debian, aarch64): standalone home-manager on a non-NixOS
# distro. Imported only by the raspios profile (see flake.nix), not by
# home/common, so the future NixOS host doesn't inherit any of it.
{pkgs, ...}: {
  # HM glue for a foreign distro (profile env, XDG_DATA_DIRS, …).
  targets.genericLinux.enable = true;
  # No Nix GUI apps in this config, so skip the mesa driver bundle (~270 MiB)
  # and the sudo-installed systemd unit that comes with it.
  targets.genericLinux.gpu.enable = false;

  # Editor tooling that mason supplies on the Macs but can't sensibly supply
  # here: selene has no linux arm64 binary in the mason registry, and mason
  # builds nil + alejandra with cargo, which is slow on a Pi. nixpkgs has all
  # three prebuilt in the binary cache. Keep this list in step with the
  # linux_aarch64 entry of `from_nix` in config/nvim/lua/plongitudes/langs.lua,
  # which is what stops mason installing a second copy.
  home.packages = with pkgs; [
    nil
    alejandra
    selene
  ];
}
