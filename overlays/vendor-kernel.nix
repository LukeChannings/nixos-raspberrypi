# One kernel derivation per (board model, tracked version), named
# `linux_rpi<model>_v<version>`, e.g. `linux_rpi5_v7_3_8`.
#
# `pkgs/linux-rpi/linux-sources.nix` decides which versions exist. An entry
# there may carry per-version build arguments as well as its source — e.g.
# `structuredExtraConfig`, `fixupStructuredConfig` or `kernelPatches` — and
# they are merged over the common arguments below. The merge is recursive so
# that a version adding its own `kernelPatches` extends the common list
# instead of silently replacing it.
let
  # the latter value is retained when it can't be merged
  recursiveMerge =
    pkgs:
    with pkgs.lib;
    attrList:
    let
      f =
        attrPath:
        zipAttrsWith (
          n: values:
          if tail values == [ ] then
            head values
          else if all isList values then
            unique (concatLists values)
          else if all isAttrs values then
            f (attrPath ++ [ n ]) values
          else
            last values
        );
    in
    f [ ] attrList;

  sources = import ../pkgs/linux-rpi/linux-sources.nix;

  # `6.12.87` -> `v6_12_87`, the key used throughout the flake.
  versionKey = source: "v${builtins.replaceStrings [ "." ] [ "_" ] source.modDirVersion}";

  # Every tracked version builds for every board model. Publishing (what CI
  # builds and pushes to the cache) is narrower — see `packages` in flake.nix.
  models = [
    "02"
    "3"
    "4"
    "5"
  ];

  toolsU128Types =
    pkgs:
    let
      name = "tools-add-128-bit-integer-types-for-aarch64";
    in
    {
      inherit name;
      patch = pkgs.fetchpatch {
        name = "${name}.patch";
        url = "https://github.com/torvalds/linux/commit/10a47fb67340bca274276faf855d7d460afd9a7a.patch";
        hash = "sha256-w6ZnvodW2kS3bqtZVvVN5qDt1Zc7fJvnywki3MBsER0=";
      };
    };

  mkLinux = pkgs: source: rpiModel: {
    # as in https://github.com/NixOS/nixpkgs/blob/master/pkgs/top-level/linux-kernels.nix
    "linux_rpi${rpiModel}_${versionKey source}" = pkgs.callPackage ../pkgs/linux-rpi/package.nix (
      recursiveMerge pkgs [
        {
          kernelPatches =
            with pkgs.kernelPatches;
            [
              bridge_stp_helper
              request_key_helper
            ]
            # linux-headers >= 7.3 use __u128 in the arm64 UAPI headers, and
            # older kernel trees lack the matching typedef in tools/, which
            # breaks tools/bpf/resolve_btfids (nvmd/nixos-raspberrypi@6fdf35c).
            # nixpkgs carried the fix as kernelPatches.tools_128bit_types
            # (NixOS/nixpkgs#581990) until stable backported it (6.18.67,
            # 6.12.121), then dropped it; 26.11 ships 7.3 headers and no such
            # patch. The 6.18.59 and 6.12.87 rungs predate the backport, so
            # carry it here. Drop it once every rung below 7.3 has the typedef
            # in tools/include/linux/types.h; it fails to apply on one that
            # does.
            ++ pkgs.lib.optional (
              pkgs.lib.versionAtLeast pkgs.linuxHeaders.version "7.3"
              && pkgs.lib.versionOlder source.modDirVersion "7.3"
            ) (toolsU128Types pkgs);

          # The Compute Blade's agent mmaps /dev/mem to reach the GPIO and PWM
          # peripheral registers that drive the fan and the edge LEDs; both
          # vendor defconfigs leave the restrictions off for exactly that kind
          # of bare-metal access. nixpkgs' common-config.nix turns them back on
          # for every kernel it builds, so say it again here — in the kernel
          # this repo publishes, rather than in each consumer, where it would
          # cost a from-source rebuild of a kernel the cache already holds.
          structuredExtraConfig = with pkgs.lib.kernel; {
            STRICT_DEVMEM = no;
            IO_STRICT_DEVMEM = no;
          };

          # Per-defconfig, keyed the way pkgs/linux-rpi/package.nix reads it:
          # <defconfig base>.<arch>.
          fixupStructuredConfig = with pkgs.lib.kernel; {
            bcm2711.aarch64 = {
              # bcm2711_defconfig ships ARM64_VA_BITS_39 — a 512 GiB
              # per-process virtual address space, too small for the up-front
              # reservations LMDB and the GHC RTS make.
              ARM64_VA_BITS_48 = yes;

              # Intel's discrete-GPU driver. Nothing in bcm2711_defconfig asks
              # for it; nixpkgs' autoModules builds it because a 4K-page arm64
              # kernel satisfies its PAGE_SIZE_4KB dependency (bcm2712 runs 16K
              # pages, so the Pi 5 kernel never sees it). rpi-7.2.y at 7.2.12
              # shipped a half-applied i915 display refactor that failed to
              # compile there, and no Pi has a use for the driver anyway.
              DRM_XE = no;
            };
          };

          inherit rpiModel;
        }
        source
      ]
    );
  };

in
final: prev:
prev.lib.mergeAttrsList (prev.lib.concatMap (source: map (mkLinux final source) models) sources)
