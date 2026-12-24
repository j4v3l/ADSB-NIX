{buildNpmPackage}:
buildNpmPackage {
  pname = "adsb-flight-board";
  version = "0.1.0";

  src = ../web/adsb-board;
  npmDepsHash = "sha256-xrRTp4GLQ+NOd3/7MftK18ZKTc7cn8rxUpp3wJYg1gk=";

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -r dist/* "$out"/
    runHook postInstall
  '';
}
