# Opt-in. Real upstream images are heavy, so keep them out of flake check.
{
  pkgs,
  aviation,
}: let
  inherit (pkgs) lib;
  catalog = builtins.fromJSON (builtins.readFile ../web/station-dashboard/src/lib/catalog.json);
  # These are the amd64 docker-archive hashes from nix-prefetch-docker,
  # using the catalog's image digest and the final image tag "latest".
  hashes = {
    acarsbridge = "sha256-lGeP/uKPfD7FjX63vLPW6xDRZNKijanYkoLpY6d14Tg=";
    acarshub = "sha256-ItB0/db/Cu9ARpe6EfvxCfml+jAs/9zAgBe1Aeugvp8=";
    acarsrouter = "sha256-vw+2C+GmKu3TVNb7cpIEkiD9KoFBZoYsSxwTqgqU7ls=";
    planealert = "sha256-lYq7tncwJoqXytDmvDnbqyzIDLIK3eEWS6wzLcskNNk=";
    telegraf = "sha256-Qi34OevKIBViIFlArjBMQZG8W7xVUKLg+VSVaWvzFwY=";
    ultrafeeder = "sha256-ySzOX6Dne7YX+vU2o0G1WjWdtoWAWDRA8HKWWemfgGY=";
  };
  fields = name: catalog.fields."image_${name}";
  images = lib.mapAttrsToList (name: hash:
    pkgs.dockerTools.pullImage {
      inherit hash;
      arch = "amd64";
      imageName = (fields name).repository;
      imageDigest =
        if name == "ultrafeeder"
        then "sha256:a49da244b5eb53848c84af542e0587d87f3800776f7471d90af20b0de46a4de8"
        else (fields name).default;
      finalImageTag = "latest";
    })
  hashes;
  apps = removeAttrs hashes ["ultrafeeder"];
  fixture = pkgs.dockerTools.buildLayeredImage {
    name = "station-source";
    tag = "test";
    config.Cmd = ["${pkgs.python3}/bin/python3" "-B" ./aviation_source.py];
  };
in
  pkgs.testers.runNixOSTest {
    name = "aviation-stack";
    nodes.machine = {
      lib,
      pkgs,
      ...
    }: {
      imports = [aviation];
      environment.systemPackages = [pkgs.curl pkgs.jq];
      services.adsb = {
        images = {pullPolicy = "never";} // lib.mapAttrs (name: _: (fields name).repository + ":latest") hashes;
        ultrafeeder = {
          enable = true;
          location = {
            latitude = 52.0;
            longitude = 4.0;
            altitudeMeters = 80;
          };
          readsb.useSdr = false;
          feeds.enableDefaults = false;
          ports.prometheusReadsb = 9274;
          metrics.prometheus.enable = true;
          gpsd.enable = false;
        };
        aviation = {
          network1090 = {
            enable = true;
            host = "fixture";
            port = 30005;
          };
          apps = lib.mapAttrs (name: _: {enable = true;} // lib.optionalAttrs (name == "acarsbridge") {settings.bridgeHost = "fixture";}) apps;
        };
      };
      # Keep the normal Docker bridge and its loopback bindings. Disconnect
      # the test guest from external networks before starting any containers.
      networking.useDHCP = false;
      networking.enableIPv6 = false;
      virtualisation = {
        memorySize = 3584;
        cores = 3;
        diskSize = 6500;
        docker.enable = true;
        additionalPaths = images ++ [fixture];
        oci-containers.containers = lib.mapAttrs (_: _: {autoStart = false;}) hashes;
      };
    };

    testScript = ''
      machine.start()
      machine.wait_for_unit("docker-network-adsb.service")
      machine.succeed("for link in /sys/class/net/*; do if test -e $link/device; then ip link set $(basename $link) down; fi; done")
      machine.fail("ip route get 192.0.2.1")
      for image in "${lib.concatStringsSep " " (map toString (images ++ [fixture]))}".split():
          machine.succeed(f"docker load -i {image}")
      machine.succeed("docker run -d --pull never --network adsb --name fixture station-source:test")
      machine.succeed("systemctl start docker-ultrafeeder docker-acarsbridge docker-planealert docker-telegraf")
      machine.wait_until_succeeds("curl -fsS localhost:18102/ | grep -i html", timeout=60)
      machine.wait_until_succeeds("curl -fsS localhost:18104/ | grep -i html", timeout=60)
      machine.wait_until_succeeds("curl -fsS localhost:19273/metrics | grep -q HELP", timeout=60)
      machine.wait_until_succeeds("docker exec acarshub sh -c 'grep -a -q \"STATION LOCAL CHECK\" /run/acars/messages.db*'", timeout=60)
      machine.wait_until_succeeds("curl -sf localhost:9274/metrics | grep readsb_net_connector_status | grep fixture | grep -E ' [1-9][0-9]*$'",timeout=60)
      machine.wait_until_succeeds("curl -sf localhost:8080/data/aircraft.json | jq -e '.aircraft[] | select(.hex == \"40621d\" and .messages > 1)'",timeout=60)
    '';
  }
