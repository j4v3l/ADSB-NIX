# Reproducible SvelteKit server. All third-party runtime code is bundled.
{
  buildNpmPackage,
  importNpmLock,
}: let
  src = ../web/station-dashboard;
in
  buildNpmPackage {
    pname = "adsb-station-dashboard";
    version = "0.1.0";
    inherit src;
    npmDeps = importNpmLock {npmRoot = src;};
    npmConfigHook = importNpmLock.npmConfigHook;
    npmFlags = ["--ignore-scripts"];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -r build package.json "$out/"
      runHook postInstall
    '';
  }
