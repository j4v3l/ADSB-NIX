# Exercise socket activation, TLS and timeout recovery in a disposable NixOS VM.
{pkgs}: let
  fixture = ../tests/fixtures/station;
  catalogFile = ../web/station-dashboard/src/lib/catalog.json;
in
  pkgs.testers.runNixOSTest {
    name = "station-dashboard";
    nodes.machine = {
      pkgs,
      lib,
      ...
    }: let
      catalog = builtins.fromJSON (builtins.readFile catalogFile);
      containers = ["ultrafeeder" "dump978" "skystats" "skystats-db" "planefence"] ++ lib.mapAttrsToList (_: feed: builtins.elemAt feed 1) catalog.feeds;
    in {
      # A local GPSD protocol fixture with a fresh UTC fix and satellite data.
      systemd.sockets.fixture-gps = {
        wantedBy = ["sockets.target"];
        socketConfig = {
          ListenStream = "127.0.0.1:2947";
          Accept = true;
        };
      };
      # Simulate the Docker services without requiring radios or feeder credentials.
      systemd.services =
        lib.genAttrs (map (name: "docker-" + name) containers) (_: {
          wantedBy = ["multi-user.target"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.coreutils}/bin/true";
          };
        })
        // {
          "fixture-gps@" = {
            serviceConfig = {
              StandardInput = "socket";
              StandardOutput = "socket";
            };
            path = [pkgs.jq];
            script = ''
              read -r watch
              test "$watch" = '?WATCH={"enable":true,"json":true,"nmea":true};'
              echo '{"class":"SKY","device":"/dev/gps0","nSat":9,"uSat":7,"hdop":0.8}'
              while true; do
                jq -cn '{class:"TPV",device:"/dev/gps0",mode:3,time:(now|todateiso8601),lat:0,lon:13.4321,altMSL:16.1,altHAE:42,eph:4.5}'
                sleep 1
              done
            '';
          };
          adsb-dashboard.environment = {
            DASHBOARD_PRIVATE_DOMAIN = "adsb.local";
            DASHBOARD_PRIVATE_APPS = "planealert,vrs,jaero,acarshub";
          };
          "adsb-dashboard-adsbfi@".environment.SSL_CERT_FILE = lib.mkForce "/run/adsbfi-ca.crt";
          # A decoder directory, readable by the dynamic user, with no radio or
          # network dependencies. Exercise the actual socket and Caddy SSE path.
          "adsb-dashboard-radar@".environment.ADSB_READSB_DIR = "/run/readsb-fixture";
        };
      imports = [../modules/nixos/services/dashboard.nix];
      services.adsb.dashboard = {
        enable = true;
        source = fixture;
      };
      # Keep the VM independent of the deployer's keys, settings and hardware.
      # The module computes its revision from the two fixture files. Provide
      # the worker with those exact files plus the current, shared catalog.
      environment.etc."adsb-dashboard/source".source = lib.mkForce (pkgs.runCommand "dashboard-test-station" {} ''
        cp -r ${fixture} "$out"
        chmod u+w "$out"
        install -Dm444 ${catalogFile} "$out/web/station-dashboard/src/lib/catalog.json"
      '');
      # Exercise the real HTTPS client and credential delivery entirely in the VM.
      networking.hosts."127.0.0.1" = ["opendata.adsb.fi"];
      services.caddy = {
        enable = true;
        virtualHosts =
          (import ../modules/nixos/networking/aviation-proxy.nix {
            inherit lib;
            domain = "adsb.local";
            apps = {inherit (catalog.apps) planealert vrs jaero acarshub;};
            crowdsec = false;
          })
          // {
            "http://:18102, http://:18101, http://:18104".extraConfig = ''
              bind 127.0.0.1
              respond "upstream:{http.request.header.Cookie}" 200
            '';
            "https://opendata.adsb.fi".extraConfig = ''
              tls internal
              root * /run/adsbfi
              file_server
            '';
            "https://adsb.local".extraConfig = ''
              tls internal
              header Referrer-Policy no-referrer
              reverse_proxy unix//run/adsb-dashboard.sock
            '';
          };
      };
      environment.systemPackages = [pkgs.curl pkgs.jq];
      virtualisation.memorySize = 2048;
      specialisation.trial.configuration.environment.etc."trial-marker".text = "temporary";
    };
    testScript = ''
      machine.start()
      machine.wait_for_unit("multi-user.target")
      machine.wait_for_unit("adsb-dashboard.socket")
      machine.wait_for_unit("adsb-dashboard-radar.socket")
      machine.wait_for_unit("adsb-dashboard-gps.socket")
      machine.wait_for_unit("adsb-dashboard-adsbfi.socket")
      machine.wait_for_unit("caddy.service")
      machine.succeed("adsb-dashboard-pair >/dev/null && test -s /var/lib/adsb-dashboard/pair")
      curl = "curl -sf --cacert /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt --resolve adsb.local:443:127.0.0.1 https://adsb.local/dashboard/"
      machine.wait_until_succeeds(curl + " | grep -q 'theme.js'", timeout=50)
      api = curl + "api -H 'Origin: https://adsb.local' -H 'Content-Type: application/json' -H 'X-Dashboard: 1' "
      machine.succeed(api + """ -d '{"op":"state"}' | jq -e .setup""")
      machine.succeed("""echo 'vm-test-pair' > /var/lib/adsb-dashboard/pair; chown adsb-dashboard /var/lib/adsb-dashboard/pair""")
      machine.succeed(api + """ -c /tmp/session -d '{"op":"login","name":"admin","password":"temporary-test","code":"vm-test-pair"}'""")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.mode=="live" and .user.role=="Admin" and .settings.range>0'""")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.welcome and .stream'""")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"finishGuide"}'""")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.welcome == false'""")
      # A signed-in administrator can request a local projection only with both fixes.
      machine.succeed("install -m 444 /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt /run/adsbfi-ca.crt")
      machine.succeed("mkdir -p /run/secrets; chmod 700 /run/secrets; echo 60.3179 > /run/secrets/adsb_location_latitude")
      state = api + """ -b /tmp/session -d '{"op":"state"}' """
      machine.succeed(state + "| jq -e '.locationReady == false'")
      machine.succeed("echo 24.9496 > /run/secrets/adsb_location_longitude")
      machine.succeed(state + "| jq -e .locationReady")
      machine.fail("runuser -u adsb-dashboard -- cat /run/secrets/adsb_location_latitude")
      revision = machine.succeed("cat /etc/adsb-dashboard/revision").strip()
      lookup = api + """ -d '{"op":"adsbfi","version":"v3","revision":"REVISION"}' """.replace("REVISION",revision)
      machine.fail(lookup)
      machine.fail(lookup.replace("v3","invalid") + " -b /tmp/session")
      machine.fail(lookup.replace('"op":','"lat":2,"op":') + " -b /tmp/session")
      remote_dir = "/run/adsbfi/api/v3/lat/60.32/lon/24.95/dist"
      machine.succeed("mkdir -p " + remote_dir)
      machine.succeed("""jq -n '{now:(now*1000),ac:[{hex:"a0b1c2",flight:"TEST21",lat:60.42,lon:25,seen_pos:1,category:"A3",t:"B738",messages:7200,true_heading:0}]}' > """ + remote_dir + "/220")
      machine.succeed(lookup + """ -b /tmp/session | tee /tmp/remote | jq -e '.status=="live" and .contacts[0].call=="TEST21" and .contacts[0].nm>1
          and (.contacts[0] | .messages==7200 and .typeCode=="B738" and .category=="A3" and .track==null and .heading==0)
          and (.contacts[0]|has("lat")|not) and (has("metrics")|not)'""")
      machine.succeed("rm " + remote_dir + "/220")
      machine.succeed(lookup + """ -b /tmp/session | jq -e '.status=="live"'""")
      # Exercise the real TLS handoff, grant scoping and proxy cookie stripping.
      private = "curl -sf --cacert /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt --resolve view-planealert.adsb.local:443:127.0.0.1 https://view-planealert.adsb.local/"
      machine.fail(private)
      machine.fail(curl+"apps/planealert")
      machine.fail(curl+"apps/xng -b /tmp/session")
      machine.succeed(curl+"apps/planealert -b /tmp/session > /tmp/launch")
      machine.succeed("grep -q strict-origin /tmp/launch")
      redeem = private + """.station/open -H 'Origin: https://adsb.local' -d "ticket=$(sed -n 's/^.*name="ticket" value="\\([^"]*\\)".*$/\\1/p' /tmp/launch)" """
      machine.succeed(redeem + " -c /tmp/lease")
      machine.fail(redeem)
      machine.succeed(private+" -b /tmp/lease | grep -Fx upstream:")
      machine.fail(private+" -b /tmp/lease -H 'Origin: https://other.test'")
      # A viewer can use the read-only stream. No access to remote desktops,
      # web administration, writes, or another application's session.
      code = machine.succeed(api + """ -b /tmp/session -d '{"op":"invite","role":"Viewer"}' | jq -er .code""").strip()
      machine.succeed(api + """ -c /tmp/reader -d '{"op":"login","name":"reader","password":"temporary-reader","code":"CODE"}'""".replace("CODE", code))
      machine.fail(curl + "apps/jaero -b /tmp/reader")
      machine.fail(lookup + " -b /tmp/reader")
      # The GPS stream is separate from radar. Only admins see the exact current
      # position, even with an operator subscribed to the same GPSD connection.
      gps = curl + "gps -H 'Accept: text/event-stream' --no-buffer --max-time 4 "
      machine.fail(gps)
      machine.fail(gps + "-b /tmp/reader")
      machine.fail(gps + "-b /tmp/session -H 'Origin: https://other.test'")
      code = machine.succeed(api + """ -b /tmp/session -d '{"op":"invite","role":"Operator"}' | jq -er .code""").strip()
      machine.succeed(api + """ -c /tmp/operator -d '{"op":"login","name":"operator","password":"temporary-user","code":"CODE"}'""".replace("CODE", code))
      machine.succeed("(" + gps + "-b /tmp/operator >/tmp/diagnostics || test $? = 28) & " + gps + "-b /tmp/session >/tmp/gps || test $? = 28; wait")
      frames = "sed -n 's/^data: //p' "
      machine.succeed(frames + """/tmp/gps | jq -es 'any(.[]; .status=="3d" and .position.lat==0 and .position.lon==13.4321 and .position.altitude==16.1 and .sky.used==7)'""")
      machine.succeed(frames + """/tmp/diagnostics | jq -es 'any(.[]; .status=="3d" and .horizontal==4.5 and .sky.hdop==0.8) and all(.[]; .position==null)'""")
      machine.fail("grep -E '13.4321|altMSL|altitude|latitude' /tmp/diagnostics")
      machine.succeed(state + """ | jq -e '.locationReady and .position==null'""")
      for app in ("acarshub", "vrs"):
          machine.succeed(curl+"apps/"+app+" -b /tmp/reader > /tmp/launch")
          machine.fail(redeem)
          machine.succeed(redeem.replace("view-planealert", "view-"+app)+" -c /tmp/"+app)
          view = private.replace("view-planealert", "view-"+app)
          machine.succeed(view+" -b /tmp/"+app+" | grep -Fx upstream:")
          machine.fail(view+" -b /tmp/"+app+" -d write=1")
          if app == "acarshub":
              machine.succeed(view+"socket.io/?transport=polling -b /tmp/acarshub -d read=1")
          else:
              machine.fail(view+"VirtualRadar/WebAdmin/ -b /tmp/vrs")
      machine.succeed(api + """ -b /tmp/reader -d '{"op":"logout"}'""")
      machine.fail(view+" -b /tmp/vrs")
      # Personal preferences survive a web service restart without creating
      # station edits. Preferences and session metadata are private to the login.
      machine.succeed(api + """ -b /tmp/session -d '{"op":"preferences","account":"admin","patch":{"units":"metric","history":15}}' | jq -e '.preferences.units=="metric"'""")
      machine.succeed("systemctl restart adsb-dashboard.service")
      machine.wait_until_succeeds(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.preferences.history==15 and .preferences.units=="metric" and .session.others==0 and .settings.units==null'""", timeout=30)
      machine.succeed(api + """ -d '{"op":"state"}' | jq -e '.preferences==null and .session==null'""")
      radar = curl + "radar --no-buffer -H 'Accept: text/event-stream' --max-time 3 "
      machine.fail(radar)
      machine.succeed("""mkdir -m 755 /run/readsb-fixture
          cd /run/readsb-fixture
          echo '{"lat":40,"lon":-74}' > receiver.json
          jq -n '{now:now,aircraft:[{hex:"ab1234",lat:41,lon:-74,flight:"TEST123",category:"A1",t:"C172",messages:1234}]}' > aircraft.json
          jq -n '{last1min:{start:(now-60),end:now,messages_valid:540,local:{samples_processed:144000000,accepted:[48,2],signal:-20.1,noise:-34.5,peak_signal:-2.5,strong_signals:1}}}' > stats.json
          chmod 644 receiver.json aircraft.json stats.json""")
      machine.succeed(radar + "-b /tmp/session > /tmp/frames || test $? = 28")
      machine.succeed("""grep -q '^event: frame' /tmp/frames
          sed -n 's/^data: //p' /tmp/frames | jq -es 'any(.[]; .status=="live" and .metrics.aircraft==1 and .contacts[0].call=="TEST123"
              and (.contacts[0] | .typeCode=="C172" and .category=="A1" and (has("messages")|not))
              and .metrics.messages==50 and .metrics.uncorrected==48 and .metrics.signal==-20.1 and .metrics.noise==-34.5 and .metrics.strong==1)'""")
      machine.fail("grep -E 'lat|lon|receiver.json|settings|serial' /tmp/frames")
      prior=machine.succeed("readlink -f /run/current-system").strip()
      machine.succeed("nix-env -p /nix/var/nix/profiles/system --set "+prior)
      machine.succeed("nixos-rebuild dry-activate --no-reexec --store-path "+prior+"/specialisation/trial")
      import json
      target=machine.succeed("readlink -f "+prior+"/specialisation/trial").strip()
      revision=machine.succeed("cat /etc/adsb-dashboard/revision").strip()
      ready=json.dumps(dict(stage="ready",id="trial",prior=prior,path=target,revision=revision,candidate=revision,ancestry=[revision]))
      machine.succeed("echo '"+ready+"' > /var/lib/adsb-deploy/job.json")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"test","id":"trial"}'""")
      machine.wait_until_succeeds("grep -q testing /var/lib/adsb-deploy/job.json",timeout=85)
      machine.succeed("test -f /etc/trial-marker && test -f /run/adsb-dashboard-events/deployment")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.system.temporary and .system.generation==null'""")
      trial=json.dumps(dict(stage="testing",deadline=0,prior=prior))
      machine.succeed("echo '"+trial+"' > /var/lib/adsb-deploy/job.json")
      machine.wait_until_succeeds("test ! -e /etc/trial-marker && grep -q restored /var/lib/adsb-deploy/job.json",timeout=100)
      machine.succeed("test $(readlink -f /run/current-system) = "+prior)

      # Repeat the trial and exercise an explicit confirmation and profile update.
      machine.succeed("echo '"+ready+"' > /var/lib/adsb-deploy/job.json")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"test","id":"trial"}'""")
      machine.wait_until_succeeds("grep -q testing /var/lib/adsb-deploy/job.json",timeout=85)
      machine.succeed(api + """ -b /tmp/session -d '{"op":"confirm","id":"trial"}'""")
      machine.wait_until_succeeds("grep -q 'Changes confirmed' /var/lib/adsb-deploy/job.json",timeout=60)
      machine.succeed("test $(readlink -f /nix/var/nix/profiles/system) = "+target)
      machine.succeed(api + """ -b /tmp/session -d '{"op":"state"}' | jq -e '.system.temporary==false and .system.generation>0 and .system.version!=null'""")
      machine.succeed("test -s /var/lib/adsb-deploy/previous/secrets/adsb-station.yaml")
      machine.succeed(api + """ -b /tmp/session -d '{"op":"logout"}'""")
      machine.fail(private+" -b /tmp/lease")
    '';
  }
