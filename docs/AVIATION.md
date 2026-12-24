# Aviation applications

**Applications → Available** lists optional tools. Type a name, choose **Set up**, then review the receivers, credentials and dependencies in the dialog. **Add to draft** stages the changes. **Review changes** lets you check exactly what will start before testing the generation and confirming it. The new applications and additional destinations start off. Existing stations keep their current selections.

For a first test without a spare radio, try **Plane-Alert database**. Open **Applications → Installed** after activation and select **Open**. To decode messages from an existing receiver, try **ACARS Bridge** with its network address, port, protocol and message format. The dialog adds Router and Hub as needed. Open **ACARS Hub** to check incoming messages.

[![Available applications on a sample station](screenshots/station-catalog.png)](screenshots/station-catalog.png)

## What the catalog covers

The December 2026 review covered 67 repositories in [SDR Enthusiasts](https://github.com/orgs/sdr-enthusiasts/repositories). It included 33 maintained, deployable aviation images with releases for **linux/amd64** and **linux/arm64**. Nine were already integrated, 23 are optional applications here, and one is an alternative SkyStats image. The [station catalog](../web/station-dashboard/src/lib/catalog.json) defines the settings, dependencies, destinations and image repositories used by the dashboard, NixOS and the deployment worker.

The nine existing integrations are Ultrafeeder, dump978, FlightAware, Flightradar24, Plane Finder, AirNav Radar, OpenSky Network, ADSBHub and PlaneFence. Ultrafeeder still provides the primary tar1090 map. The separate map and Telegraf container are optional.

The review excluded archived projects, unmaintained forks, libraries, data sources, image builders, documentation sites, release tooling and general-purpose proxies. Caddy already handles routing. The non-aviation ship, vessel and APRS services are outside this station's scope. [Virtual Radar Server](https://github.com/sdr-enthusiasts/docker-virtualradarserver) publishes its container as `vrs`. The archived ADS-B Exchange and VDL2 containers have alternatives in Ultrafeeder and dumpvdl2.

## Choose a service

The identifier in the middle column is the key under `services.adsb.aviation.apps`. Follow the application link for its upstream setup instructions.

### Maps and monitoring

| Application | Key | What it uses |
| --- | --- | --- |
| [Virtual Radar Server](https://github.com/sdr-enthusiasts/docker-virtualradarserver) | `vrs` | Displays local SBS tracks. Set a password for its `admin` account. |
| [Plane-Alert database](https://github.com/sdr-enthusiasts/plane-alert-db-web) | `planealert` | Search the Plane-Alert list. It fetches list updates from GitHub. |
| [Map snapshots](https://github.com/sdr-enthusiasts/browser-screenshot-service) | `screenshot` | Takes local map snapshots for PlaneFence. Requires PlaneFence. |
| [Secondary map](https://github.com/sdr-enthusiasts/docker-tar1090) | `tar1090` | Displays a separate map with a dedicated readsb process. |
| [API2SBS](https://github.com/sdr-enthusiasts/docker-api2sbs) | `api2sbs` | Requests tracks from Airplanes.live or [adsb.fi](https://adsb.fi/) using your saved position and radius. Only the secondary map receives these imports. For the dashboard radar use the separate [Open Data option](STATION_DASHBOARD.md#use-adsbfi-open-data). |
| [Telegraf ADS-B](https://github.com/sdr-enthusiasts/docker-telegraf-adsb) | `telegraf` | Adds a Prometheus endpoint on loopback port 19273. Includes UAT when dump978 is enabled. |

### Aircraft messages and audio

| Application | Key | What it uses |
| --- | --- | --- |
| [ACARS Hub](https://github.com/sdr-enthusiasts/docker-acarshub) | `acarshub` | Stores local messages and matches them to aircraft. Remote edits to shared alert terms are disabled. |
| [ACARS Router](https://github.com/sdr-enthusiasts/acars_router) | `acarsrouter` | Sends decoded messages to the local Hub by message type. |
| [ACARS Bridge](https://github.com/sdr-enthusiasts/acars-bridge) | `acarsbridge` | Brings an existing network decoder into the local Router. |
| [acarsdec](https://github.com/sdr-enthusiasts/docker-acarsdec) | `acarsdec` | Decodes VHF ACARS using a dedicated RTL-SDR. |
| [dumpvdl2](https://github.com/sdr-enthusiasts/docker-dumpvdl2) | `dumpvdl2` | Decodes VDL Mode 2 on a dedicated RTL-SDR. |
| [dumphfdl](https://github.com/sdr-enthusiasts/docker-dumphfdl) | `dumphfdl` | Decodes HF data link messages on an Airspy HF+. |
| [HFDL Observer](https://github.com/sdr-enthusiasts/docker-hfdlobserver) | `hfdlobserver` | Coordinates a network Web-888 receiver. Set the host, port and number of channels. |
| [XNG](https://github.com/sdr-enthusiasts/docker-xng) | `xng` | Choose a mode and frequencies for a dedicated RTL-SDR. Output goes to the local Router over ZeroMQ. Airframes upload is disabled. |
| [SDRReceiver](https://github.com/sdr-enthusiasts/docker-sdrreceiver) | `sdrreceiver` | Uses an RTL-SDR to supply a local satellite channel over ZeroMQ. Requires a desktop password. |
| [JAERO](https://github.com/sdr-enthusiasts/docker-jaero) | `jaero` | Decodes SDRReceiver audio locally or from a remote host. Select the topic count, set a desktop password and tune demodulation in the admin console. |
| [RTLSDR-Airband](https://github.com/sdr-enthusiasts/docker-rtlsdrairband) | `airband` | Streams selected VHF frequencies locally from a dedicated RTL-SDR. Set an Icecast admin password. |

### Alternative 1090 MHz sources

| Application | Key | What it uses |
| --- | --- | --- |
| [Airspy ADS-B](https://github.com/sdr-enthusiasts/airspy_adsb) | `airspy` | Uses an Airspy R2 or Mini to replace the 1090 MHz RTL input. |
| [SDRplay Beast1090](https://github.com/sdr-enthusiasts/docker-sdrplay-beast1090) | `sdrplay` | Uses an SDRplay RSP. Read and accept the upstream API licence before enabling it. |
| [Beast Splitter](https://github.com/sdr-enthusiasts/docker-beast-splitter) | `beast` | Takes a USB Mode-S Beast serial stream into readsb. |

### Additional feeder containers

| Application | Key | What it uses |
| --- | --- | --- |
| [RadarVirtuel](https://github.com/sdr-enthusiasts/docker-radarvirtuel) | `radarvirtuel` | Shares your name, email and antenna position. Keep the automatic label or supply a station label. MLAT is optional. |
| [Radar1090 UK](https://github.com/sdr-enthusiasts/docker-radar1090) | `radar1090` | Enter the Radar1090 sharing key and, if issued, its separate passphrase. |
| [SDR Map](https://github.com/sdr-enthusiasts/docker-sdrmap) | `sdrmap` | Enter the assigned username and password. Shares position, with optional MLAT. System information uploads are disabled. |

In **Feeders**, choose **Configure** for [the same settings dialog](screenshots/station-feeder-settings.png) as in **Applications**. RadarVirtuel and Radar1090 can print contributor information or a complete command including credentials. Their two units suppress Docker and journal output. Use service status and your provider's station page to check delivery.

## Receiver assignment

- On the live station, plug in a radio and use **Rescan USB** in [the setup dialog](screenshots/station-catalog-mobile.png). The scan reads the station's USB descriptors. A project editor sees the computer running that editor. For a VM, pass the device through to the guest first.
- Use unique hardware serials, preserving leading zeroes. Assign a separate tuner to each active decoder, including 978 MHz. If the primary RTL receivers use indices such as `0` and `1`, change them to serials before adding another USB decoder. New decoders get an individual USB device or the selected serial port. An SDRplay without a USB serial uses its physical USB port.
- For a remote Beast stream use **Receiver → Network Beast input** and set the host and TCP port, normally 30005. Selecting Airspy, SDRplay, Beast Splitter or a network source replaces the 1090 MHz RTL input. RTL gain control is suspended while another source is selected. Return to the saved RTL assignment by disabling that source.
- The **978 MHz · readsb link** indicator checks the live connection to dump978. A disconnected link can appear before Docker detects a failure. An unknown link means readsb has no current connector metric.
- For a network input, the dashboard can report an open readsb connection. RF signal and noise ratings require fresh local receiver statistics. For satellite reception, use an appropriate antenna, channel and decoder setup. The dashboard cannot infer frequencies or confirm reception from USB enumeration.

## Direct feed destinations

**Feeders** has 28 separate switches. Seventeen connections run through readsb and eleven use a separate container. **Community feeds** changes only the five destinations marked below. Each MLAT choice is independent and applies only while its network is enabled. The [Ultrafeeder feed table](https://github.com/sdr-enthusiasts/docker-adsb-ultrafeeder#feeding-directly-from-ultrafeeder) is the source for the direct destinations.

| Destination | Profile key | MLAT available | Setup |
| --- | --- | --- | --- |
| [ADSB.fi](https://adsb.fi/) | `adsbfi` | Yes | Community group |
| [ADSB.lol](https://adsb.lol/) | `adsblol` | Yes | Community group |
| [Airplanes.live](https://airplanes.live/) | `airplanes` | Yes | Community group |
| [Planespotters](https://www.planespotters.net/) | `planespotters` | Yes | Community group |
| [The Air Traffic](https://theairtraffic.com/) | `airtraffic` | Yes | Community group |
| [ADS-B Exchange](https://www.adsbexchange.com/feed/) | `adsbx` | Yes | Existing station UUID |
| [AVDelphi](https://www.avdelphi.com/) | `avdelphi` | — | No additional key |
| [Fly Italy ADSB](https://www.flyitalyadsb.com/) | `flyitaly` | Yes | No additional key |
| [AussieADSB](https://aussieadsb.com/) | `aussieadsb` | Yes | Australia and Oceania only. Enter the assigned port. |
| [ADSBItalia](https://adsbitalia.it/) | `adsbitalia` | Yes | No additional key |
| [PlaneTrack](https://planetrack.ai/) | `planetrack` | Yes | No additional key |
| [Skydex](https://skydex.online/) | `skydex` | Yes | Obtain a separate station UUID. Creates a public station page. |
| [map.flights](https://map.flights/stations/build) | `mapflights` | — | No additional key |
| [AvioADSB](https://avioadsb.org/) | `avioadsb` | Yes | No additional key |
| [planedata.io](https://planedata.io/) | `planedata` | Yes | No additional key |
| [Ulster Radar](https://ulsterradar.com/receiver-setup) | `ulster` | Yes | No additional key |
| [Squawk](https://getsquawk.app/feed) | `squawk` | — | No additional key |

Use [AirNav Radar](https://github.com/sdr-enthusiasts/docker-airnavradar) on new installations. Existing RadarBox stations keep working. Before turning off legacy RadarBox, check your AirNav sharing key. Normal dashboard edits cannot reactivate the legacy image after it has been disabled.

**Connected** means readsb reports positive connection uptime for the configured host and port. **Running** reports a local service. Check the provider's page for accepted messages and MLAT participation. Destination registration is separate from enabling a switch. The station does not sign you up for external accounts.

## Access and data handling

Operators can propose a setup. Administrators supply credentials, test the build and decide whether to keep it. Credentials are write-only in the dashboard. The station encrypts them using SOPS and renders environment files at runtime. Keep keys out of `station.json`, Nix expressions and image tags.

Caddy publishes each enabled web interface at its own private HTTPS name. For example, `view-acarshub.adsb.local` must resolve to the station. Use **Open** from a signed-in dashboard. The dashboard posts a single-use ticket valid for 30 seconds. Each app gets its own host-only cookie for up to 15 minutes. Each proxied request checks the parent session and current role. If a link expires, reopen the app. The dashboard's session cookie stays on the dashboard host.

- Signed-in viewers can use the secondary map, Virtual Radar, Plane-Alert, ACARS Hub, XNG and the audio player. JAERO and SDRReceiver desktops, Virtual Radar WebAdmin and Icecast admin paths require a dashboard admin. The upstream apps can also require their own passwords.
- The default `.local` setup publishes the enabled names through Avahi when service announcements are enabled. If multicast DNS is unavailable, add the names to local DNS. A custom `services.adsb.aviation.applicationDomain` overrides the station's Caddy subdomain suffix. A forwarded VM uses the HTTPS port in `ORIGIN`.
- Browser ports 18101–18108 and Telegraf port 19273 bind to station loopback. Other links between apps use the private Docker network. Limit access to the host and Docker daemon to trusted users. Session checks cover Caddy traffic. Existing applications keep their existing access rules.
- The optional [ADSB.fi Open Data radar](STATION_DASHBOARD.md#use-adsbfi-open-data) works with outgoing sharing off. For a continuous secondary map import, API2SBS uses the [v2 aircraft response](https://github.com/sdr-enthusiasts/docker-api2sbs/blob/main/rootfs/scripts/json_keys) and sends the precise saved location and selected radius. Both coordinates must be present and valid. The station disables the API2SBS statistics cache and suppresses Docker and journal output that could include those coordinates. Read the [personal, non-commercial use terms](https://github.com/adsbfi/opendata#terms) before enabling either option.
- Before enabling a feed or API, review where your position, identifiers or messages will go. API2SBS sends the selected area to the provider. It writes to port 32006 on the secondary map only. Local aircraft, reception statistics and feeds come from the original decoder.
- The ACARS decoders target the local Router and Hub. Monitor disk usage under `/var/lib/adsb/aviation` and review storage and sharing for your location.

## SkyStats

The bundled SkyStats selection is unchanged. To try [SDR-E SkyStats](https://github.com/sdr-enthusiasts/docker-skystats), enable SkyStats and choose **Services → SDR-E SkyStats image**. Make a separate off-station backup first. Allow space for a database copy and an archive. The PostgreSQL 17 service must be ready and the primary database free of other connections for the copy.

On the first start the preparation step runs a custom-format dump, checks its archive listing and creates `skystats_sdre` from the original database. The dump defaults to `/var/lib/adsb/skystats/before-sdre.dump`. A failed preparation prevents the alternate image from starting. Both databases use the same PostgreSQL role. Scheduled backups follow the active selection.

Clear the switch to resume using the original database. Each database keeps its own later history. Returning to the alternate image reuses its existing copy. Switching does not merge records.

## NixOS configuration

The station imports [the aviation module](../modules/nixos/aviation). The dashboard writes a data-only profile, then the host translates it to Nix options. Version 1 expands its `defaults` value into the five community choices in memory. Loading a profile preserves the original file, revision and encrypted bundle. Saving an edit writes version 2. Keep the dashboard code, host modules and catalog together when deploying.

Other flakes can import `inputs.adsb-nix.nixosModules.aviation`. This includes Ultrafeeder, its sidecars, radio support and image options. For example, on a host with a configured Ultrafeeder Docker network, an ACARS decoder on the LAN can be connected with the following options.

```nix
services.adsb.aviation.apps = {
  acarshub.enable = true;
  acarsrouter.enable = true;
  acarsbridge = {
    enable = true;
    settings = {
      bridgeHost = "messages.lan";
      bridgePort = 15550;
      bridgeProtocol = "tcp";
      bridgeFormat = "ACARS";
    };
  };
};
```

If using a standalone module, configure your own dashboard and Caddy integration or access the services on the host. For a separate 1090 MHz network input, disable `services.adsb.ultrafeeder.readsb.useSdr` and set `services.adsb.aviation.network1090` to the desired host and port with `enable = true`. For direct feeds set `services.adsb.ultrafeeder.feeds.enableDefaults = false` to start with no group selected, then enable individual `feeds.networks.<key>` entries. ADS-B Exchange retains `feeds.adsbExchange`. AussieADSB uses `feeds.aussiePort` and Skydex needs `feeds.skydexUuidFile`.

Each app accepts typed `settings`, trusted non-secret `environment` overrides and `environmentFiles` for credentials. Use [the station's SOPS templates](../hosts/adsb-station/secrets.nix) as a reference. Advanced configurations can set `profileFile` on `xng` (TOML), `airband` (rtl_airband.conf), `hfdlobserver` (YAML) or `sdrreceiver` (INI). Use a runtime path as a string and keep any credentials in a protected file.

```nix
services.adsb.aviation.apps.hfdlobserver = {
  enable = true;
  profileFile = "/run/credentials/hfdlobserver.yaml";
};
```

Keep the Router and Hub enabled for that example. The operator file controls native routing and external sharing. Maintain the local output and USB assignments in the file. These advanced overrides require a Nix edit. New images default to multi-architecture digests. **Updates** accepts a tag or a full `sha256:…` digest for each fixed repository.

## Verification

- `just dashboard-test` runs the helper and browser suites. The full encrypted-profile tests need SOPS and age.
- `nix build .#checks.x86_64-linux.aviation` evaluates the container wiring for all applications and feeds. Use `nix eval --raw .#checks.aarch64-linux.aviation.drvPath` to check the ARM configuration from another machine.
- `nix build -L .#checks.x86_64-linux.dashboard-vm` exercises the live sign-in, TLS access controls, session revocation, readsb stream and trial rollback in a disposable guest.
- On x86-64 Linux with KVM, `nix build -L .#aviation-stack` runs a separate integration test. Nix fetches six pinned images. The guest disconnects its external network before starting the containers and uses a synthetic Beast source and ACARS messages. It checks aircraft decoding, the Bridge → Router → Hub path, Plane-Alert and Telegraf. The guest never opens a physical receiver. To refresh an image, run `nix-prefetch-docker --arch amd64 --image-name REPOSITORY --image-digest SHA256_DIGEST --final-image-tag latest` and update the archive hash in [the integration test](../tests/aviation-stack.nix).
- When testing hardware, use a spare receiver or test station. Check installation, the input connection and actual message counters separately. A local trial can contact any destination you enable immediately.
