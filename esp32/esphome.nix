# FHS wrapper so ESP-IDF's prebuilt toolchain runs on NixOS
let
  pkgs = (builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem};
in
pkgs.buildFHSEnv {
  name = "esphome";
  targetPkgs = p: with p; [ esphome zlib libusb1 stdenv.cc.cc.lib git udev ];
  runScript = "esphome";
}
