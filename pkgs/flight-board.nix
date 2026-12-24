{
  buildNpmPackage,
  importNpmLock,
}: let
  src = ../web/adsb-board;
in
  buildNpmPackage {
    pname = "adsb-flight-board";
    version = "0.1.0";

    inherit src;
    npmDeps = importNpmLock {npmRoot = src;};
    npmConfigHook = importNpmLock.npmConfigHook;

    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -r dist/* "$out"/
      runHook postInstall
    '';
  }
