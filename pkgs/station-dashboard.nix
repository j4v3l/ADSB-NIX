# Reproducible SvelteKit server. All third-party runtime code is bundled.
{buildNpmPackage}:
buildNpmPackage {
  pname = "adsb-station-dashboard";
  version = "0.1.0";
  src = ../web/station-dashboard;
  npmDepsHash = "sha256-hCnfH8QICgGibEbWW0YoUNyf71gVpnZ8FJVhCt7CC/g=";
  npmFlags = ["--ignore-scripts"];
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -r build package.json "$out/"
    runHook postInstall
  '';
}
