# Non-NixOS only: noctalia's PAM helper must use the distro's libpam to read /etc/pam.d.
{ pkgs, ... }:
let
  pamHelper = pkgs.stdenv.mkDerivation {
    pname = "noctalia-host-pam-helper";
    inherit (pkgs.noctalia) version src;

    buildInputs = [ pkgs.pam ];
    dontConfigure = true;
    dontPatchELF = true;

    buildPhase = ''
      runHook preBuild
      $CXX -std=c++20 -O2 -Isrc -DNOCTALIA_PAM_SERVICE='"login"' \
        -static-libstdc++ -static-libgcc \
        src/auth/pam_helper_main.cpp -lpam -o noctalia-pam-helper
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 noctalia-pam-helper $out/libexec/noctalia/noctalia-pam-helper
      runHook postInstall
    '';

    # Load the host's glibc and libpam instead of the Nix store ones.
    postFixup = ''
      ${pkgs.patchelf}/bin/patchelf \
        --set-interpreter /lib64/ld-linux-x86-64.so.2 \
        --remove-rpath \
        $out/libexec/noctalia/noctalia-pam-helper
    '';
  };
in
{
  programs.noctalia.package = pkgs.symlinkJoin {
    name = "noctalia-host-pam-${pkgs.noctalia.version}";
    paths = [ pkgs.noctalia ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/noctalia \
        --set NOCTALIA_PAM_HELPER_PATH ${pamHelper}/libexec/noctalia/noctalia-pam-helper
    '';
    inherit (pkgs.noctalia) meta version;
  };
}
