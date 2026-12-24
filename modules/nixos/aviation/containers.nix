# Private container-to-container connections only. Caddy handles browser access.
{
  pkgs,
  lib,
  cfg,
  enabled,
  station,
  state,
  uatEnabled,
}: let
  s = lib.mapAttrs (_: v: v.settings) cfg.apps;
  beastSource = {
    BEASTHOST = station;
    BEASTPORT = "30005";
  };
  bool = lib.boolToString;
  messagePorts = {
    ACARS = 5550;
    VDLM2 = 5555;
    HFDL = 5556;
    IMSL = 5557;
    IRDM = 5558;
    XNG = 5559;
  };
  zmq = {
    ZMQ_MODE = "server";
    ZMQ_ENDPOINT = "tcp://0.0.0.0:45555";
  };
  profile = key: generated: let
    custom = cfg.apps.${key}.profileFile;
  in
    if custom != null
    then custom
    else generated;
  persistent = key: dir: {
    directories = [key];
    volumes = ["${state}/${key}:${dir}"];
  };
  # Generated decoder files contain only typed settings, never shell fragments.
  observer = (pkgs.formats.yaml {}).generate "settings.yaml" {
    receivers.web888 = {
      receiver = "web888";
      client = {
        address = s.hfdlobserver.observerHost;
        port = s.hfdlobserver.observerPort;
      };
    };
    dumphfdl.default = {
      station_id = "local";
      airframes_enabled = false;
      output = [
        {
          format = "json";
          protocol = "tcp";
          address = "acarsrouter";
          port = messagePorts.HFDL;
        }
      ];
    };
    # Default ground station order from the Web-888 example. Operators can
    # choose regional priorities in a full HFDL Observer profile.
    observer.conductor.ranked_stations = [1 4 11 9 2 3 7 13 17 14 10 16 5 15 6 8];
    observer.local_receivers =
      lib.genList (i: {
        name = "web888-${lib.fixedWidthNumber 2 (i + 1)}";
        receiver = "web888";
      })
      s.hfdlobserver.observerCount;
  };
  # Upstream ships a dynamically linked executable in a scratch image. Supply
  # only its ELF loader and runtime libraries for this station architecture.
  bridgeRuntime = pkgs.runCommand "acars-bridge-runtime" {} ''
    mkdir -p "$out"
    cp -L ${pkgs.stdenv.cc.bintools.dynamicLinker} "$out/loader"
    cp -L ${pkgs.glibc}/lib/{libc.so.6,libm.so.6} \
      ${pkgs.stdenv.cc.cc.lib}/lib/{libgcc_s.so.1,libstdc++.so.6} "$out/"
  '';
  sat = s.sdrreceiver;
  receiverIni = pkgs.writeText "SDRReceiver.ini" ''
    sample_rate=1536000
    center_frequency=${toString (sat.satelliteChannel + 100000)}
    zmq_address=tcp://*:6003
    correct_dc_bias=1
    tuner_gain=496
    auto_start=1
    auto_start_tuner_serial=${sat.sdrreceiverSerial}
    [main_vfos]
    size=1
    1\frequency=${toString sat.satelliteChannel}
    1\out_rate=192000
    [vfos]
    size=1
    1\frequency=${toString sat.satelliteChannel}
    1\gain=5
    1\data_rate=600
    1\filter_bandwidth=0
    1\topic=VFO01
  '';
  airspySerial = value: "0x${lib.removePrefix "0x" (lib.removePrefix "AIRSPY SN:" value)}";
in {
  radarvirtuel =
    persistent "radarvirtuel" "/data"
    // {
      environment =
        beastSource
        // {ENABLE_MLAT = bool s.radarvirtuel.radarvirtuelMlat;}
        // lib.optionalAttrs (s.radarvirtuel.radarvirtuelLabel != "auto") {
          RV_STATION_LABEL = s.radarvirtuel.radarvirtuelLabel;
        };
    };
  radar1090.environment = {BEASTHOST = station;};
  sdrmap.environment =
    beastSource
    // {
      SEND_SYSINFO = "false";
      MLAT = bool s.sdrmap.sdrmapMlat;
      MLAT_PRIVACY = "true";
      MLAT_RESULTS = "beast,connect,${station}:31004";
    };

  vrs =
    persistent "vrs" "/root/.local/share/VirtualRadar"
    // {
      environment = {
        VRS_SBSHOST = station;
        VRS_SBSPORT = "30003";
        VRS_ADMIN_USERNAME = "admin";
      };
      # The first-run server answers HTTP for 15 seconds before the initializer
      # writes its receiver configuration and launches the permanent server.
      extraOptions = [
        "--health-cmd=grep -q '<DatabaseFileName>' /root/.local/share/VirtualRadar/Configuration.xml && curl -fsS -o /dev/null http://127.0.0.1:8080/VirtualRadar/AircraftList.json"
        "--health-interval=10s"
        "--health-start-period=45s"
        "--health-timeout=5s"
      ];
    };
  planealert.environment.UPDATE_INTERVAL = "3h";
  screenshot = {
    # s6 clears the command environment otherwise, including the local map URL.
    cmd = ["/command/with-contenv" "/opt/app/snapapi.py"];
    environment = {
      BASE_URL = "http://${station}/";
      MAP_ARGS = "zoom=11&hideSidebar&hideButtons";
      SE_MANAGER_PATH = "/station-chromium";
    };
    volumes = ["${./chromium-paths.sh}:/station-chromium:ro"];
  };
  # This is intentionally a separate readsb process. Its SBS input cannot
  # reach the station decoder, its RF metrics or any external feeders.
  tar1090.environment =
    beastSource
    // {
      READSB_NET_SBS_INPUT_PORT = "32006";
      TAR1090_PAGETITLE = "Secondary map";
      UPDATE_TAR1090 = "false";
    };
  api2sbs.environment = {
    SBS_SERVER = "tar1090";
    SBS_PORT = "32006";
    # The optional stats cache embeds coordinates in filenames. The upstream
    # ADSB.fi adapter expects the v2 aircraft array (v3 returns ac instead).
    STATS_INTERVAL = "0";
    API_URL =
      if s.api2sbs.apiProvider == "ADSB.fi"
      then "https://opendata.adsb.fi/api/v2/lat/{LAT}/lon/{LON}/dist/{DIST}"
      else "https://api.airplanes.live/v2/point/{LAT}/{LON}/{DIST}";
  };
  telegraf = {
    ports = ["127.0.0.1:19273:9273"];
    environment =
      {
        PROMETHEUS_ENABLE = "true";
        URL_1090 = "http://${station}";
      }
      // lib.optionalAttrs uatEnabled {
        HOST_978 = "dump978";
        URL_978 = "http://dump978/skyaware978";
      };
  };
  acarshub =
    persistent "acarshub" "/run/acars"
    // {
      environment =
        {
          ENABLE_ADSB = "true";
          # Signed-in viewers use the Socket.IO stream. Disable writes on it.
          ALLOW_REMOTE_UPDATES = "false";
          ADSB_URL = "http://${station}/data/aircraft.json";
        }
        // lib.genAttrs (map (x: "ENABLE_${x}") ["ACARS" "VDLM" "HFDL" "IMSL" "IRDM" "XNG"]) (_: "true");
    };
  acarsrouter.environment =
    lib.mapAttrs' (protocol: port: lib.nameValuePair "AR_SEND_UDP_${protocol}" "acarshub:${toString port}") messagePorts
    // lib.optionalAttrs (enabled ? xng) {AR_RECV_ZMQ_XNG = "xng:45559";}
    // lib.optionalAttrs (enabled ? dumpvdl2) {AR_RECV_ZMQ_VDLM2 = "dumpvdl2:45555";}
    // lib.optionalAttrs (enabled ? dumphfdl) {AR_RECV_ZMQ_HFDL = "dumphfdl:45555";};
  acarsbridge = {
    volumes = ["${bridgeRuntime}:/runtime:ro"];
    cmd = ["/runtime/loader" "--library-path" "/runtime" "/acars-bridge"];
    environment = {
      AB_SOURCE = s.acarsbridge.bridgeHost;
      AB_SOURCE_PORT = toString s.acarsbridge.bridgePort;
      AB_SOURCE_PROTOCOL = s.acarsbridge.bridgeProtocol;
      AB_DESTINATION = "acarsrouter";
      AB_DESTINATION_PROTOCOL = "tcp";
      AB_DESTINATION_PORT = toString messagePorts.${s.acarsbridge.bridgeFormat};
    };
  };
  acarsdec.environment = {
    RTL_SERIAL = s.acarsdec.acarsdecSerial;
    FREQUENCIES = s.acarsdec.acarsChannels;
    FEED_ID = "local";
    MODE = "J";
    OUTPUT_SERVER = "acarsrouter";
    OUTPUT_SERVER_PORT = "5550";
    OUTPUT_SERVER_MODE = "tcp";
  };
  dumpvdl2.environment =
    zmq
    // {
      FEED_ID = "local";
      RTL_SERIAL = s.dumpvdl2.dumpvdl2Serial;
      FREQUENCIES = s.dumpvdl2.vdlChannels;
      SERVER = "";
    };
  dumphfdl.environment =
    zmq
    // {
      FEED_ID = "local";
      SOAPYSDRDRIVER = "driver=airspyhf,serial=${airspySerial s.dumphfdl.dumphfdlSerial}";
      SOAPYSAMPLERATE = "768000";
      FREQUENCIES = s.dumphfdl.hfdlChannels;
      SERVER = "";
    };
  hfdlobserver.volumes = ["${profile "hfdlobserver" observer}:/run/hfdlobserver/settings.yaml:ro"];
  xng = {
    environment =
      {
        XNG_STATION_ID = "local";
        XNG_DRIVER = "rtlsdr";
        XNG_SERIAL = s.xng.xngSerial;
        XNG_CHANNELS = s.xng.xngChannels;
        XNG_MODE = s.xng.xngMode;
        XNG_FEED_AIRFRAMES = "false";
        XNG_HTTP = "0.0.0.0:8080";
        XNG_ZMQ = "tcp://0.0.0.0:45559";
      }
      // lib.optionalAttrs (cfg.apps.xng.profileFile != null) {XNG_CONFIG = "/etc/station-xng.toml";};
    volumes = lib.optional (cfg.apps.xng.profileFile != null) "${cfg.apps.xng.profileFile}:/etc/station-xng.toml:ro";
  };
  sdrreceiver = {
    environment.CONFIG_FILE = "station.ini";
    # Its init script touches CONFIG_FILE. Keep operator files and the Nix
    # store immutable, and let the application update a private working copy.
    extraOptions = ["--entrypoint=/bin/bash"];
    cmd = ["-ec" "cp /station-source.ini /station.ini; chmod 0644 /station.ini; exec /init"];
    volumes = ["${profile "sdrreceiver" receiverIni}:/station-source.ini:ro" "${state}/sdrreceiver:/config"];
    directories = ["sdrreceiver"];
  };
  jaero =
    persistent "jaero" "/config"
    // {
      environment = {
        SET_STATION_ID = "local";
        ENABLE_BASESTATION_FORMAT = "false";
        DISABLE_PLANE_LOGGING = "true";
        SDRX_ADDRESS = "${s.jaero.jaeroHost}:${toString s.jaero.jaeroPort}";
        SDRX_TOPIC_NAME = "VFO";
        NUMBER_OF_SDRX_TOPICS = toString s.jaero.jaeroTopics;
        ENABLE_FEEDING = "true";
        FEEDERS = ''1\format=4 1\host=acarsrouter 1\port=5557'';
      };
    };
  airband = {
    environment =
      {
        RTLSDRAIRBAND_SERIAL = s.airband.airbandSerial;
        RTLSDRAIRBAND_FREQS = lib.replaceStrings [" "] [","] s.airband.audioChannels;
        RTLSDRAIRBAND_MODE =
          if lib.hasInfix " " s.airband.audioChannels
          then "scan"
          else "multichannel";
        RTLSDRAIRBAND_MOUNTPOINT = "airband";
        ICECAST_HOSTNAME = "airband";
      }
      // lib.optionalAttrs (cfg.apps.airband.profileFile != null) {RTLSDRAIRBAND_CUSTOMCONFIG = "true";};
    volumes = lib.optional (cfg.apps.airband.profileFile != null) "${cfg.apps.airband.profileFile}:/run/rtlsdr-airband/rtl_airband.conf:ro";
  };
  airspy.environment.AIRSPY_ADSB_SERIAL = airspySerial s.airspy.airspySerial;
  sdrplay.environment.I_AGREE_TO_THE_SDRPLAY_LICENSE = bool s.sdrplay.sdrplayLicense;
  beast.environment = {
    BEAST_SPLITTER_SERIAL = "/dev/beast";
    BEAST_SPLITTER_LISTEN = "0.0.0.0:30005:R";
  };
}
