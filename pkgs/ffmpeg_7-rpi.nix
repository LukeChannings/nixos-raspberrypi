{
  fetchFromGitHub,
  fetchpatch2,
  callPackage,
  ffmpeg,
  ffmpegVariant ? "small",
}:

let
  # https://github.com/jc-kynesim/rpi-ffmpeg/tree/test/7.1.2/main
  ffmpegVersion = "7.1.2";
  rpiFfmpegSrc = fetchFromGitHub {
    owner = "jc-kynesim";
    repo = "rpi-ffmpeg";
    # rev   = "test/${ffmpegVersion}/main"; # this branch is being forced-push to
    rev = "de943d66dab18e89fc10c74459bea1d787edc49d";
    hash = "sha256-Qbgos7uzYXF5E557kR2EXhX9eJRmO0LVmSE2NOpEZY0=";
  };

in
callPackage ./ffmpeg-rpi.nix {
  inherit ffmpeg;
  version = ffmpegVersion;
  source = rpiFfmpegSrc;
  inherit ffmpegVariant;

  # nixos-26.05 applies this to 7.1.1-7.1.2 itself; 26.11 dropped it
  excludePatches = [ "d8ffec5bf9a2803f55cc0822a97b7815f24bee83" ];

  # fixes the hardcoded-tables build: av_malloc is undeclared in tablegen
  extraPatches = [
    (fetchpatch2 {
      name = "vlc-multi-av_mallocz.patch";
      url = "https://git.ffmpeg.org/gitweb/ffmpeg.git/patch/d8ffec5bf9a2803f55cc0822a97b7815f24bee83";
      hash = "sha256-lmSI5arShb2/W84FMnSNs3lb6rd5vWdUSzfU8oza0Ic=";
    })
  ];
}
