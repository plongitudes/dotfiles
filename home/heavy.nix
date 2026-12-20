# Packages too big for a small machine. Opt-in per profile (see flake.nix), not
# part of home/common, so a storage-tight box like the Raspberry Pi skips them.
{pkgs, ...}: {
  home.packages = [
    # prettybat drags in rustfmt + clang-tools + prettier: ~2.8 GiB of closure
    # (rustc, clang, two LLVMs, node) for one formatter-aware `bat` wrapper.
    pkgs.bat-extras.prettybat
  ];
}
