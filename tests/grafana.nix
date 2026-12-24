# Test first-run credentials in an isolated Grafana database. No radios or Docker images.
{pkgs}:
pkgs.testers.runNixOSTest {
  name = "station-grafana";
  nodes.machine = {lib, ...}: {
    imports = [../modules/nixos];
    services.adsb = {
      grafana.enable = true;
      ultrafeeder = {
        enable = true;
        locationFromEnvironmentFiles = true;
        environmentFiles = ["/dev/null"];
        feeds.enableDefaults = false;
      };
    };
    virtualisation.oci-containers.containers = lib.mkForce {};
    virtualisation.memorySize = 2048;
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("grafana.service")
    url = "http://127.0.0.1:3000/api"
    machine.wait_until_succeeds(f"curl -fsS {url}/health >/dev/null")
    initial = "/var/lib/adsb-grafana/initial-password"
    machine.succeed(f'test "$(stat -c %a:%U {initial})" = 400:root')
    machine.succeed(f'test "$(wc -c <{initial})" = 65 && cp {initial} /root/original')
    # All password handling stays inside the guest.
    machine.succeed(f"""
      set -e
      umask 077
      password=$(cat {initial})
      echo "machine 127.0.0.1 login admin password $password" >/root/first.netrc
      curl -fsS --netrc-file /root/first.netrc {url}/user | grep -q '"login":"admin"'
      replacement=$(cat /proc/sys/kernel/random/uuid)
      echo "machine 127.0.0.1 login admin password $replacement" >/root/updated.netrc
      printf '{{"oldPassword":"%s","newPassword":"%s","confirmNew":"%s"}}' "$password" "$replacement" "$replacement" |
        curl -fsS --netrc-file /root/first.netrc -H "Content-Type: application/json" -X PUT --data-binary @- {url}/user/password
    """)
    machine.succeed("systemctl restart grafana-secret-key.service grafana.service")
    machine.wait_for_unit("grafana.service")
    machine.succeed(f"cmp /root/original {initial}")
    machine.wait_until_succeeds(f"""curl -fsS --netrc-file /root/updated.netrc {url}/user | grep -q '"login":"admin"'""", timeout=60)
  '';
}
