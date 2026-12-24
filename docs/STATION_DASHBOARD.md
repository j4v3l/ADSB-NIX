# ADSB-NIX station dashboard

Use the dashboard to manage the receiver, feeder networks, applications, monitoring, notifications, backups, local inference and container image versions. It edits the station profile and encrypted credentials. Boot and disk configuration, system accounts, networking, additional Nix modules and custom services still belong in the flake.

[Light overview](screenshots/station-light.png) · [Dark overview](screenshots/station-dark.png) · [Phone layout](screenshots/station-mobile.png) · [Expanded radar](screenshots/station-radar.png) · [Aircraft list](screenshots/station-aircraft.png) · [Station walkthrough with simulated traffic](screenshots/station-traffic.mp4)

[My account](screenshots/station-account.png) · [1090 MHz reception](screenshots/station-reception.png) · [Station guide](screenshots/station-guide.png) · [Search](screenshots/station-search.png) · [USB receivers](screenshots/station-receivers.png) · [GPS](screenshots/station-gps.png) · [Feeders](screenshots/station-feeders.png) · [Services](screenshots/station-services.png) · [Applications](screenshots/station-applications.png)

[Draft edits](screenshots/station-draft.png) · [Review changes](screenshots/station-review.png) · [Five-minute test](screenshots/station-confirm.png) · [Notifications](screenshots/station-notifications.png) · [Activity](screenshots/station-activity.png)

[Browse the full gallery](GALLERY.md) · [Return to ADSB-NIX](../README.md)

## Try it first

Run commands from the repository root. Use `nix develop` for the station tools, or install Python 3.11+, Node.js 24 with npm and just. Secret editing also needs a recent SOPS with `set --value-stdin` and age. The local launcher installs locked web dependencies on first use. It needs internet access for that step.

| Command | Where to open it | What changes |
| --- | --- | --- |
| `just dashboard-demo` | [Demo](http://127.0.0.1:4174/dashboard/) | Simulated radios, GPS, flights, accounts and changes. Restart to reset the station. |
| `just dashboard-demo-usb` | [USB demo](http://127.0.0.1:4174/dashboard/) | Opt into local USB discovery. Actual device identifiers can appear. Traffic and station changes are simulated. |
| `just dashboard-project` | [Local project](http://127.0.0.1:4175/dashboard/) | Saves to the current checkout. No connection to the station. |
| `just dashboard-new` | [New project](http://127.0.0.1:4175/dashboard/#Setup) | Opens the setup page in the editor. **Create project** makes a separate copy with its own age identity. |
| Installed station | [Station dashboard](https://adsb.local/dashboard/) | Builds, tests and confirms new NixOS generations on the receiver. |

For a quick walkthrough, try **Receiver**, change **Maximum range**, then choose **Review changes → Build configuration → Start test**. Try rolling back or confirming. Change the demo role in the sidebar to see what guests can do. Only enter sample values in the demo.

Local servers listen on loopback. Keep them private. The editor prints a one-time pairing code on its first run. Paste the code in the browser and choose a username and a password with at least 12 characters. Each project has separate accounts in `~/.local/state/adsb-dashboard/`. Use Ctrl+C to stop a local server.

## Find your way around

New accounts open the [station guide](screenshots/station-guide.png) after pairing or accepting an invitation. Use **Next** and **Back**, jump directly to a section or skip the guide. You can reopen **Station guide** at the bottom of the sidebar. Existing accounts keep their normal starting page. Dismissing the guide is saved per account on the station.

Admins can use **Setup** to check connected receivers, saved position fields, network sharing, missing credentials and pending changes. Save all three fallback coordinates, including antenna altitude in meters, even when GPS is enabled. Operators get guidance on proposals. Viewers get a tour of the scope and applications. Opening the guide does not edit the profile or deploy anything.

On a desktop, use the button beside the ADSB-NIX logo to collapse the sidebar to icons. The browser remembers your choice. On a phone, use the menu at the top left. You can move between sections while editing and open **Review changes** when you're ready.

Choose [**Search**](screenshots/station-search.png) or press **Ctrl+K** (**⌘K** on Mac). Type a page or setting name, move with the arrow keys and press **Enter**. **Escape** closes search. Results follow your account permissions. Only labels and catalog descriptions are searchable. For example, searching for `latitude` takes an administrator to the masked fallback location field.

The logo has a small surprise after sign-in. Try searching for `snow` too. Both effects stay in the header, respect reduced motion and leave aircraft readings untouched.

| I want to… | Where to go |
| --- | --- |
| Check my antenna signal | Choose the **signal bars** on **Overview** or **Receiver** to see [local reception](#check-local-reception). |
| Change my display or password | Select your name at the bottom of the sidebar to open [My account](#my-account). |
| See nearby traffic from [adsb.fi](https://adsb.fi/) | On a live station, open the [radar source menu](#use-adsbfi-open-data) at the top left of the radar. |
| Follow a flight | Choose **Expand radar** beside **Flights**. Select a row to keep the track and the flight list in view. |
| Check the running NixOS generation | **Overview → System** shows the NixOS version and generation for administrators and operators. A temporary activation shows **Test system** until confirmed or rolled back. |
| Check which feeders are running | **Overview → Feeder networks** shows each enabled feeder and its status. **View networks** opens the full list. |
| See satellite reception | Open [**GPS**](#use-a-usb-gps) to check the receiver, signal levels, satellite positions and fix quality. |
| Set latitude, longitude or altitude | Admins can use **GPS → Use GPS fix** or type coordinates in **Receiver → Location & GPS**. Leave a field blank to keep the saved value. |
| Find missing keys | Choose **Review missing credentials** in **Changes**, or open **Secrets → Missing required**. The fields stay in place as you type. |
| Find a failed service | Select the failure count under **System** on **Overview**. **Services** shows failures first. Search by name or status across the full list, or expand it beyond the first ten. |
| Investigate an alert | Open **Monitoring**. When the station has Grafana enabled, the shortcuts under **Active alerts** open Grafana and Prometheus. **Applications** lists the configured addresses. |
| Pin a container image | Open **Updates → Image versions** and search by name or repository. |
| Inspect a failed deployment | Select **View details** in the notice. The failure stays in **Changes** after you leave the page. |

## My account

[Watch the preferences demo](screenshots/station-preferences.mp4) to check signal quality, switch to metric units and change the default radar and chart ranges with simulated aircraft.

Select your name at the bottom of the sidebar, or press **Ctrl+K** and search for `preferences`. On a phone, open **Menu** first. Viewers, operators and administrators each have their own [account page](screenshots/station-account.png). **Users** is for administrators managing other people's access.

- **Edit profile** changes the name you see on your dashboard. Clear the field to show your username again. Keep signing in with the original username.
- **Dashboard preferences** save automatically to your account on this station. Choose aviation (NM, feet, knots), metric (km, meters, km/h) or US customary (miles, feet, mph). The radar and flight list use the same units. Station configuration fields retain their labeled units.
- Set the starting radar radius and message chart period. You can zoom or change the period on **Overview** without changing these defaults. The header, radar and chart can show UTC or your device's local time. **Reduce motion** lets you turn off animations even when your device allows them.
- **Reset preferences** restores aviation units, a 100 NM radius, one hour of chart history, UTC and system motion. Your display name stays intact.
- **This browser** controls appearance and routine pop-ups on this device. **Recent notices** lets you clear individual notices or the full list.
- **Sign-in & security** shows this session's expiry and the number of other sessions. **Sign out others** keeps this browser signed in. To change your password, enter your current password and confirm a new one of 12–256 characters. The station replaces this session and signs out all other sessions for your account.

Personal preferences stay in the dashboard's SQLite database. They never enter station drafts, proposals, exports or NixOS generations. Removing an account deletes its preferences. The demo keeps preferences separately for each sample role until the tab closes and accepts no passwords.

## Add an application

1. Open **Applications → Available** and search for a decoder, feed or viewer. The [catalog](AVIATION.md) lists the hardware and credentials for each one.
2. Choose **Set up**. Select a free receiver or enter the network settings. Check the dependencies listed in [the dialog](screenshots/station-catalog-mobile.png) before you add them to your draft.
3. Choose **Review changes**. Check any new destinations, source replacements and credential requirements. On a live station an administrator builds and tests the generation. Confirm the trial within five minutes to keep it.
4. Open a web interface from **Applications → Installed**. Background processes show their service state. Use **Feeders** to manage sharing or change an individual MLAT setting.

[![Optional station apps](screenshots/station-catalog.png)](AVIATION.md)

## Choose your receivers

1. Open **Receiver → Rescan USB**. The local editor and the opt-in USB demo read USB descriptors on the computer running the dashboard. A deployed dashboard reads the station's USB bus, even when opened on your phone. Admins and operators see the inventory. Viewers cannot access it.
2. Select the **1090 MHz ADS-B** receiver. If you have a separate **978 MHz UAT** radio, turn on the second receiver and choose it too. **Match by device name** appears when a single radio identifies its band and differs from the current setting. Check the serials before saving.
3. **Review changes** shows the old and new serials. Choose **Save project** for local edits, **Submit proposal** as an operator or **Build configuration** for a live change. The selector preserves leading zeros and stores the serial independently of the USB port.

For an alternative 1090 MHz input use **Network Beast input** on **Receiver** or set up Airspy, SDRplay or Beast Splitter in **Applications**. The signal indicator switches to input connection status when readsb runs in network mode. Other radio decoders need their own receiver. See [receiver assignment](AVIATION.md#receiver-assignment).

The scanner recognizes the same Realtek IDs as the station's udev rules (`0bda:2832`, `0bda:2838`, `0bda:283f`). On Linux it reads sysfs without opening the radio or changing its firmware. It checks again on each dashboard refresh. If discovery is unavailable, or you are preparing a different computer, enter the serial manually. A missing or duplicate serial cannot uniquely identify a radio. Unplugging a device leaves its configured serial intact.

With UAT enabled, **978 MHz · readsb link** shows whether readsb is connected to dump978. This can change before a Docker health check runs. A USB listing confirms the device is connected. If the DVB driver has claimed it, decoding may be blocked. Check the station's RTL-SDR module and reboot after applying its driver blacklist. Use the [signal bars](#check-local-reception) to verify that the local radio is decoding aircraft messages.

## Use a USB GPS

Connect the GPS to the station. For a VM, pass the USB device through to the guest first. The station profile recognizes u-blox USB receivers such as the u-blox 7 / VK-172 (`1546:01a7`). It creates `/dev/gps0` and starts GPSD in read-only mode. The **GPS** page also works with an existing local GPSD in the project editor. The demo only shows sample data.

[![GPS receiver, fix quality and sky view with sample data](screenshots/station-gps.png)](screenshots/station-gps.png)

**Check reception.** GPSD can receive data before it has a fix. Give the antenna a clear view of the sky and allow several minutes after a cold start. The satellite count shows how many signals contribute to the fix out of all satellites in view. The table shows signal strength, azimuth and elevation when supplied. A receiver may report signal strength first. The sky view plots only known directions, with north at the top and the point overhead in the center. A dash means the receiver has not supplied a current measurement.

**Save the station position once.**

1. An administrator opens **GPS → Use GPS fix**. The [review dialog](screenshots/station-gps-review.png) freezes one reading. Check the estimated error. Use **Refresh fix** if reception improves.
2. A 2D fix supplies latitude and longitude only. A 3D fix can also supply altitude above mean sea level. Leave **Update antenna altitude** off to keep the previous height. Enter a positive offset in meters when the ADS-B antenna is above the GPS, or a negative offset when it is below. Use **Location settings** to enter a surveyed altitude.
3. Choose **Add to draft**. The preview expires after a minute and requires a fresh fix from the same receiver. Saved coordinates stay masked. Check **Review changes** and follow [the normal deployment steps](#change-a-running-station). Only the applied configuration updates readsb, map defaults, configured feeders and other consumers of the three encrypted location fields. ADSB.fi still requires a saved and applied latitude and longitude.

**Follow GPS automatically.** Enable **Use GPS when available** and apply the change to let Ultrafeeder follow GPSD. The movement threshold controls when a move warrants restarting multilateration. Keep the three fallback values saved for poor reception. Live GPS updates never rewrite those secrets. With automatic positioning off, the station can still read a connected u-blox for diagnostics and one-time setup through a loopback-only GPSD listener.

For troubleshooting, check `ls -l /dev/gps0`, `systemctl status gpsd adsb-dashboard-gps.socket` and `journalctl -u gpsd -b` on the station. Check the station clock if the receiver reports an old or future timestamp. The dashboard uses the [GPSD JSON protocol](https://gpsd.io/gpsd_json.html) and reads [NMEA GSV](https://gpsd.io/NMEA.html) satellite signals during acquisition when GPSD has no sky view. It never asks for browser geolocation.

## Read the scope

Select the aircraft count in the header to open the [traffic color key](screenshots/station-traffic.png). The navigation, scope and chart follow the receiver's total count. This includes aircraft without a position and aircraft outside the selected range. Changing the zoom or chart period leaves the color unchanged.

| Tracked aircraft | Activity | Accent |
| --- | --- | --- |
| 0 | Quiet | Slate blue |
| 1–4 | Light | Violet |
| 5–19 | Moderate | Blue |
| 20–49 | Active | Cyan |
| 50 or more | Busy | Teal |
| No fresh count | Unavailable | Neutral gray |

Choose **Light**, **Dark** or **System** in the header. All three modes keep the same activity ranges. Health indicators, alerts and the selected flight keep their own colors. The [station walkthrough](screenshots/station-traffic.mp4) shows the radar, GPS, feeder settings, application catalog and rollback in the demo.

Use the buttons at the bottom right to choose a range of 50, 100 or 200 nautical miles. [My account](#my-account) also offers 100, 200 or 400 kilometers and 50, 100 or 200 statute miles. **Flights** lists the nearest positioned aircraft first, including those beyond the current range. Search by callsign, hex ID or aircraft type (such as `B738`), then select a row to bring the aircraft into view. Scroll for more results or select **Show more aircraft**.

Select the **ⓘ** in the last column of **Flights** for the [aircraft symbol guide](screenshots/station-symbols.png). A filled aircraft points along its reported ground track. If the track is missing, the radar uses the true heading or calculated track when available. An outline means the direction is unknown. An aircraft with no fresh position still contributes to the receiver total but cannot be placed on the radar.

Icon sizes use typical wingspans for 388 types in the [FAA Aircraft Characteristics Database](https://www.faa.gov/airports/engineering/aircraft_char_database). The smallest and largest icons are limited for readability. If the type is missing or unrecognized, the radar uses the [ADS-B emitter category](https://www.faa.gov/sites/faa.gov/files/aircraft/air_cert/design_approvals/transport/FAA-003_CNS_Guidance_Harmonization.pdf#page=37) when available. An unidentified aircraft gets a medium-sized plane. Helicopters, gliders, balloons and ground vehicles have distinct symbols.

The radar sweeps once when a new reading places an aircraft inside the selected range. Aircraft arriving during a sweep share that pass. Opening the page, expanding the radar and changing the range leave the sweep idle. An empty scope stays still. The dot beside the readsb time pulses with each reading. Both effects respect **Reduce motion** in My account and your device settings.

Use **Expand radar** for a [larger scope with a searchable list](screenshots/station-radar.png). On a phone, the list moves below the scope. The left and right arrows cycle through aircraft when a marker has keyboard focus. The selected aircraft leaves a short trail of actual positions, held in this tab for up to 90 seconds. Selecting another flight or losing the feed clears the trail. **Exit** or Escape returns to the overview with the same selection and range.

The readsb clock shows the decoder’s own timestamp, in UTC by default. A fresh empty list means the receiver sees zero aircraft. An unavailable count appears as a dash. When there is no selected aircraft, the lower strip shows the radio's sample rate and accepted messages if available. If aircraft have positions but the station lacks a location, check **Receiver → Location & GPS**. The demo uses simulated flights.

On **Overview**, choose a time period above the message rate chart. Point at the graph, drag on a touch screen or focus it and use the arrow keys to inspect a reading. Gaps mean a reading was unavailable. A zero means the decoder reported no messages for that interval.

### Use ADSB.fi Open Data

1. Sign in as an administrator on a live station. Check **Receiver → Location & GPS**. Both latitude and longitude must be saved and applied. If they are already configured, leave them blank. A draft, a GPS fix or a browser location alone cannot enable the lookup.
2. On **Overview**, select **readsb / 1090** at the top left of the radar. You can also search for **Radar source** with **Ctrl+K**. Opening the [source dialog](screenshots/station-radar-source.png) makes no external request.
3. Choose **Use ADSB.fi**. The radar, **Flights** list and message chart switch to [adsb.fi](https://adsb.fi/). The statistics below the chart, traffic color and signal rating continue to use your receiver. Switching sources leaves outgoing feeders unchanged. Choose **ADSB.fi → Use receiver** to switch back. Leaving Overview, refreshing the page or changing the station revision also restores readsb.

The [**ADSB.fi rate** chart](screenshots/station-adsbfi.png) (shown with simulated traffic) estimates messages per second from the per-track `messages` counters in the [readsb JSON format](https://github.com/wiedehopf/readsb/blob/dev/README-json.md). It needs two fresh snapshots. The dashboard adds up the increases for matching tracks and divides by elapsed provider time. It skips new and departed tracks, counter resets and missing counters. A dash or gap means there was no usable comparison. Zero means the matched counters stayed unchanged.

Select **Estimate** for the sample interval, contributing tracks and your receiver's own rate. The estimate covers the nearby tracks returned to the dashboard, including those beyond the current zoom. The selected flight's **Est. msg/s** uses only that track. Choose a 1, 5 or 15 minute window. Readings stay in this tab until you switch sources, leave Overview or hide the tab. This estimate measures activity in the ADSB.fi data and cannot measure your antenna's performance.

While the radar is visible, the station queries a 220 NM circle about every five seconds. The centre sent to adsb.fi is rounded to two decimal places. The station calculates distances and bearings using your precise saved coordinates. The browser receives up to 400 relative tracks. Hidden tabs pause, concurrent tabs share results, and expired tracks disappear when the service is unavailable.

The [provider's API guide and terms](https://github.com/adsbfi/opendata) limit Open Data to personal, non-commercial use. The location lookup defaults to v3. Select **v2 · Legacy** for compatibility with the older location endpoint. Neither version requires enabling the **ADSB.fi** outgoing feed or the separate [API2SBS secondary map](AVIATION.md#maps-and-monitoring).

### Check local reception

Open the [signal bars](screenshots/station-reception.png) beside **Refresh** on **Overview**, or at the top of **Receiver**. The indicator uses the most recent local 1090 MHz window in [readsb statistics](https://github.com/wiedehopf/readsb/blob/dev/README-json.md#statsjson). Aircraft counts, network messages and 978 MHz UAT traffic do not contribute to the rating. The demo uses simulated readings.

**Samples processed** measures raw radio input. Around 144 million samples in 60 seconds is about 2.4 million samples per second. **Accepted messages** counts successfully decoded Mode S frames, including corrected ones. **Without error correction** counts clean frames. A radio can process millions of samples while decoding nothing.

| Reading | What it means |
| --- | --- |
| Good, fair or weak signal | After at least 20 clean messages, the dashboard subtracts the [estimated noise power](https://github.com/wiedehopf/readsb/blob/dev/stats.c#L90-L105) from mean decoded signal power. A margin of 10 dB or more is good, 6 to under 10 dB is fair, and under 6 dB is weak. |
| [No decodes](screenshots/station-no-decodes.png) | The radio is sampling with zero accepted messages. The details check a matching full 15-minute window when available. If you expect aircraft, check the 1090 MHz antenna connection, cable and assigned radio. |
| No samples | Check the receiver assignment, USB connection and power. |
| Corrected only, Low traffic or Receiving | There are accepted messages, but too few clean frames or incomplete power readings to give a rating. |
| Sample loss, High noise or Check gain | Inspect the USB stream and CPU load for gaps. For high noise or possible overload, review nearby interference and gain. |
| Awaiting data or RX offline | The local statistics are missing, over 25 seconds old or the decoder stream is unavailable. Old good ratings are cleared. |

The dashboard flags combined dropped and lost samples above 0.1%, noise above −15 dBFS or more than 10% of messages stronger than −3 dBFS. The last two checks follow the [default autogain guard values](../modules/nixos/services/autogain.nix). These rules estimate recent reception. They cannot measure total coverage or tell you how many aircraft should be nearby. Opening the diagnostics never retunes a radio.

### Use a local receiver before deploying NixOS

The production build can display a local 1090 MHz feed while you edit the checkout. If you already run readsb, point the dashboard at its JSON output directory.

```sh
ADSB_READSB_DIR=/run/readsb just dashboard-project
```

Open [the local dashboard](http://127.0.0.1:4175/dashboard/). For the first account, use the startup code or run `just dashboard-pair` from the same checkout to get a fresh one. The code expires after 15 minutes.

If you have a spare RTL-SDR, install readsb with RTL-SDR support. Choose the ADS-B serial in **Receiver** and run the following in a separate terminal, replacing `SERIAL` with that radio's USB serial.

```sh
mkdir -p -m 700 "$XDG_RUNTIME_DIR/adsb-readsb"
readsb --device-type rtlsdr --device SERIAL --gain auto --write-json "$XDG_RUNTIME_DIR/adsb-readsb" --write-json-every 1
```

Use `ADSB_READSB_DIR="$XDG_RUNTIME_DIR/adsb-readsb" just dashboard-project` for this example. Only one decoder can use the radio at once. **Local RX** means the decoder is writing current aircraft data. Radio sample counters come from a separate statistics file. Check **1090 MHz reception** for accepted messages and frames that needed no correction. A USB connection alone cannot establish reception. The scope needs the receiver location in `receiver.json` and fresh aircraft positions to plot relative tracks. The dashboard reads these files locally and shows a rolling hour of rate samples collected while the page is open. A stopped decoder shows **RX offline**. Saving project settings does not retune the local decoder, start network feeders or activate a NixOS generation.

## Keep an existing receiver

1. Use `just dashboard-project`. Nonsecret settings work even if the workstation lacks the original private key. For secret editing, restore the **matching** age identity at `~/.config/sops/age/keys.txt` or set `SOPS_AGE_KEY_FILE` to its absolute path. Protect this file with mode 0600. A newly generated identity cannot decrypt an existing station.
2. Check **Setup**, **Receiver** and **Feeders**. Verify the USB serials and the machine's actual hardware configuration. Save under **Changes**. Review `git diff` locally. Keep plaintext files out of Git.
3. Apply your reviewed private project using your normal NixOS or Colmena deployment. The station must have its matching root-only identity at `/var/lib/sops-nix/age/keys.txt`. Existing deployments keep their credentials. Pair the live dashboard after the first successful switch.

The public template has placeholder disks, an empty secrets file and no hardware identifiers. A switch check blocks activation without a hardware configuration and a SOPS policy. Keep an existing station’s files and encryption keys in its private project. For a new installation use the steps below.

## Start a separate community station

Start from the public source in a trusted checkout. Use a machine already running NixOS and keep local console access available. Review SSH and disk settings before switching. The new `adsb` system user has wheel, passwordless sudo and Docker access. Give it **your own trusted SSH public key**. Dashboard users are separate.

1. Run `just dashboard-new`, pair locally and select **Create an independent station**. Choose a short project name, target platform and an Ed25519 public key. Never paste a private key. The generated project switches off feeder sharing and omits the original operator's hardware, encrypted credentials and account access.
2. Stop the editor and enter `~/.local/share/adsb-nix/stations/PROJECT`. Back up `~/.config/adsb-nix/PROJECT/keys.txt` privately. Run `just dashboard-project` from the new directory. It finds the new key automatically unless you override `SOPS_AGE_KEY_FILE`.
3. Generate the target's hardware configuration on that machine. For example, from the new project on the workstation, substitute your trusted SSH destination for `operator@receiver`.

```sh
ssh operator@receiver 'nixos-generate-config --show-hardware-config' > hosts/adsb-station/hardware-configuration.nix
```

4. Check the generated mounts. Setup uses UEFI on PC and a generic extlinux boot profile on ARM64. Adjust the boot configuration for your board. In the editor enter receiver serials, fallback latitude, longitude and antenna altitude in metres. The encrypted fallback location is required for deployment even if you have GPS. Only enable providers you want to send data to. Use the provider links to register, then add their keys. For SkyFeed, also configure your Discord application, server and roles in the host environment before enabling it. Review **Changes** and save.
5. Install the new private age key on the target using a trusted connection. Verify the host’s SSH fingerprint independently and connect once to save it in known hosts. In the development shell, give the [installer](../scripts/install_host_key.py) an explicit station identity and a target with noninteractive sudo or direct root access. It refuses to replace an existing key. The target directory must be root-owned with mode 0700. Use the target console if sudo is unavailable.

```sh
just sops-install-host-key operator@receiver ~/.config/adsb-nix/PROJECT/keys.txt
```

6. Initialize a **private** Git repository in the new directory so flakes use the tracked files. Include the generated `community.json`, machine configuration, `station.json`, `.sops.yaml` and encrypted YAML. Inspect the list before committing. Keep the age identity outside this directory. Never use a workstation checkout containing untracked plaintext secrets as a `path:` flake.
7. Deploy. If running from the target checkout with the correct NixOS hardware file and key, use the commands below. For a remote deployment, use Colmena from the developer shell with `ADSB_STATION_HOST` and `ADSB_STATION_USER` set to the **existing** SSH target and sudo user for the first activation. The community defaults after activation are `adsb@adsb.local`.

```sh
nix build .#nixosConfigurations.adsb-station.config.system.build.toplevel
sudo nixos-rebuild switch --flake .#adsb-station
```

The station expects a dedicated LAN hostname, `adsb.local`. Make sure there is only one device advertising that name on your LAN. A first installation still requires a working NixOS system, a hardware profile and a trusted deployment path.

## Pair the live dashboard

Caddy serves the management page on HTTPS port 443 for private network clients. The existing HTTP dashboard path redirects there. The management app and privileged helper listen on Unix sockets. The original applications retain their own access rules. Do not forward this station to the public internet.

The new [application interfaces](AVIATION.md#access-and-data-handling) use private HTTPS hosts such as `view-acarshub.adsb.local`. Open them from the dashboard to establish a temporary session. The existing application shortcuts still use the station's HTTP virtual hosts. Check that your browser can resolve `adsb.local` and the enabled service names, such as `grafana.adsb.local`. For a VM with forwarded ports, set `systemd.services.adsb-dashboard.environment.DASHBOARD_APP_HOST` to the application hostname and port, such as `adsb.localhost:8181`. Configure Caddy to serve the same host and service subdomains. Set the dashboard service's `ORIGIN` to its separate HTTPS address, including the forwarded port.

1. Obtain the **public** Caddy root certificate over a verified SSH connection. Replace `operator@receiver` with the account you use to administer the station.

```sh
ssh operator@receiver 'sudo cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt' > adsb-local-root.crt
openssl x509 -in adsb-local-root.crt -noout -fingerprint -sha256
```

2. Verify the fingerprint on the station console and trust that root in your browser or OS using [Caddy's local HTTPS guidance](https://caddyserver.com/docs/automatic-https#local-https). A trusted root can sign other certificates. Keep the private CA key on the station. Never submit credentials through a certificate warning.
3. Run `sudo adsb-dashboard-pair` on the station and open [https://adsb.local/dashboard/](https://adsb.local/dashboard/). Enter the one-time code within 15 minutes and create the first administrator. Running the command again before registration replaces an expired code.
4. Under **Users**, create one-use invitations. Share them privately. They expire after 24 hours. Sessions expire after eight hours and changing a user's role revokes their sessions.

| Role | Access |
| --- | --- |
| Viewer | Overview, application links and personal account settings |
| Operator | Also sees nonsecret settings, runs listed maintenance actions and submits proposals |
| Admin | Reviews proposals, edits credentials, manages accounts, exports and deploys |

To add an account, open **Users → Invite user**, choose an access level and select **Create invitation**. Copy the code before you close the dialog. The recipient has 24 hours to use it once through **I have an invitation**. Use **Manage** to change access or remove an account. Both actions end that user's sessions.

Only invite trusted operators. Backups, watchdog checks, notifications and restarts can affect the station. External apps such as Grafana and Dozzle are outside dashboard authorization.

## Change a running station

On **Overview**, **Feeder networks** shows [one destination](screenshots/station-feeder-single.png) or a [list of enabled networks](screenshots/station-feeder-networks.png). Failed services and disconnected links appear first. When the list overflows, scroll, swipe or use the arrows. The arrows wrap at either end. Select **Manage** to open **Feeders** and filter by sharing status.

**Running** means the feeder service is active on the station. **Connected** means readsb has an open link to that network. Both count as active. Check the provider's dashboard to confirm it receives your data.

On [**Feeders**](screenshots/station-feeders.png), the **Share** switch stages a network change. Select **Configure** or the sliders icon to open [one provider's settings](screenshots/station-feeder-settings.png). A key icon indicates missing credentials on an enabled feed. The dialog groups sharing, MLAT, provider-specific settings, registration links and masked keys. You can configure a feed while sharing is off. **Add to draft** stages the edits for review. **Cancel** or **Escape** discards only the edits made since opening the dialog. The same settings are available for RadarVirtuel, Radar1090 and SDR Map in **Applications**.

In [**Changes**](screenshots/station-draft.png), select an edit to return to its field. Use the curved arrow beside it to remove just that edit from your draft. Undoing a credential replacement removes the new text from this tab and keeps the saved value.

1. Edit settings. The draft lives in this tab. **Secrets** shows presence without returning saved values. Leave a field blank to preserve it. SOPS encrypts replacements on the host. For an existing SkyStats password, back up PostgreSQL first and submit the password change by itself with SkyStats running. The worker changes the actual database role and checks authentication.
2. Select **Review changes** in the bottom bar or on the **Changes** page. Compare current and proposed values. Credential replacements appear by name only. Close the dialog to continue editing. Reloading the tab before submitting will lose your draft.
3. Choose **Build configuration**. The station checks the profile, builds with the installed locked flake and runs a dry activation. This requires disk space and access to flake inputs and binary caches. The running configuration stays in place. If the build fails, review the error in **Changes** and re-enter any credential replacements before trying again.
4. When the build passes, inspect **Configuration changes** and **Affected services**. Choose **Start test** to try the new generation for five minutes, or **Discard build** to leave the station as it is. Some services restart during activation. You can close the dialog to check the receiver, map and feeds. Use **Resume deployment** in the bottom bar to return, even after reloading. The station checks service health and dashboard access. Verify reception and external feeds yourself.
5. Before the timer runs out, select **Confirm and keep** to make the tested generation persistent or **Roll back now → Roll back** to restore the previous one. Wait for the station to report the result. If you lose access, the station attempts to restore the previous generation after the deadline. The old boot target stays selected during testing. Keep console access and backups available. Rollback cannot undo every data migration, mutable image tag or provider registration.
6. After a successful confirmation, choose **Changes → Export configuration**. Transfer the JSON privately to the workstation, then run `just dashboard-import /path/to/adsb-station-export.json` in the matching project. Review and commit the profile and encrypted YAML together. Exports include settings, revision history and ciphertext. They exclude dashboard accounts, host private keys and application databases.

The importer verifies revision ancestry, the profile schema, SOPS integrity and recipient metadata. It rejects divergent workstation changes. Preserve local work separately before reconciling a conflict. The pre-switch check also rejects stale deployments over confirmed web edits. Avoid running Colmena or another rebuild during an active trial. **Restore previous configuration** prepares the previous dashboard profile for another review.

## Notifications and activity

- The **bell** shows current station alerts and USB warnings. Its badge counts unseen issues in this tab. Use **Mark as seen** to clear the badge. A warning stays in **Active** until the problem clears. If it returns, the badge lights up again.
- **Bell → Recent notices** and [**Notifications → This browser**](screenshots/station-notifications.png) show up to 15 recent notices in this tab. Consecutive repeats share a row. Click the text of a pop-up to open the list. Dismissing a pop-up leaves its notice in the list. Use **×** in the list to clear one notice. Viewers can open their own notice list from the bell.
- **Clear all** (or **Clear notices** in the bell) clears the list and open pop-ups. Browsers with cross-tab messaging also clear other open dashboard tabs for the same account and role. Only the clear signal is shared. Messages stay in memory until the page reloads or you sign out. Clearing the list leaves station alerts, activity, drafts and ntfy deliveries intact.
- Turn off **Pop-up notifications** under **My account → This browser** or **Show pop-up notifications** under **Notifications → This browser** to hide routine confirmations. Errors and deployment progress remain visible. This browser preference takes effect immediately across tabs and requires no deployment.
- Under **Notifications → ntfy alerts**, changes to automatic alerts, the topic and thresholds go through the deployment steps above. On a running station, **Test alert → Send test alert** sends one message to the saved topic, even when automatic alerts are off. A successful test confirms that the station's ntfy server accepted it. Check your subscribed device for delivery. The demo simulates this action.
- Open **Administration → Activity** to see station actions and deployment results. The station keeps up to 2,000 events. Scroll to load older entries or select **Load older activity**. If more events arrive while you read older ones, **Show latest activity** returns to the newest entries. Use **View changes** to return to drafts and proposals.

Under **Backups**, expand a date to see the original directory name. Times follow the station clock. **Updates → Edit version** opens the corresponding image setting for a recognized container. Changing its tag or digest still requires a review and deployment.

## Live data on NixOS

The dashboard follows the decoder selected in Nix. With Ultrafeeder, a read-only service requests the [readsb aircraft snapshot](https://github.com/wiedehopf/readsb/blob/dev/README-json.md) at `/?all` on the configured loopback API port. It uses `receiver.json` and `stats.json` from the local web port for the reference position and diagnostics. With standalone `services.adsb.readsb`, it reads those files and `aircraft.json` from the configured `dataDir` and follows `writeJsonEvery`. Keep the data directory readable to the service. Each frame uses one aircraft snapshot for the count, positioned count and markers. Prometheus supplies the receiver chart history independently. The ADSB.fi chart reuses the radar snapshots in memory.

- At the default cadence the decoder publishes about once a second. The dashboard forwards each new timestamp. It drops snapshots older than five seconds and positions older than 30 seconds. It plots up to 400 nearby aircraft. Coordinates stay on the station. The browser receives bearing and distance along with the flight details.
- SvelteKit keeps one reader open across active tabs through `adsb-dashboard-radar.socket`. The reader runs under a dynamic user and can reach only local endpoints. The web process uses Unix sockets. The signed-in `/dashboard/radar` endpoint sends server-sent events through [Caddy's streaming proxy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#streaming). Hidden tabs disconnect and resume on return. The last disconnect stops the reader.
- The **GPS** page opens a separate authenticated `/dashboard/gps` stream via `adsb-dashboard-gps.socket`. One unprivileged reader watches local GPSD while the page is visible. Operators can inspect diagnostics. Only admins receive live coordinates and altitude. Viewers have no GPS access. A fix older than ten seconds cannot be copied. The stream never reads saved SOPS values.
- The optional `adsb-dashboard-adsbfi.socket` helper runs with a separate dynamic user. systemd supplies only the two position credentials for each request. The helper checks the applied station revision, validates the coordinates, queries the fixed HTTPS endpoint and returns projected tracks. It accepts no custom URL or browser coordinates.
- Host resources and USB changes are sampled about every two seconds. The decoder publishes sample counters on its own schedule. Deployment progress, access changes and proposals trigger a separate role-filtered refresh. A periodic check also refreshes station state about every 15 seconds, more often during a deployment. A radar update leaves edits in this tab untouched.

## Operations and development

- The station profile is `hosts/adsb-station/station.json`. The field and credential catalog is `web/station-dashboard/src/lib/catalog.json`. Nix translates that data in `hosts/adsb-station/dashboard-profile.nix`. Never put credentials in the profile.
- The [SvelteKit Node adapter](https://svelte.dev/docs/kit/adapter-node#Socket-activation) runs as `adsb-dashboard`. State lives in `/var/lib/adsb-dashboard`. A separate worker stores deployment state in `/var/lib/adsb-deploy`. [sops-nix](https://github.com/Mic92/sops-nix) renders runtime secrets. Do not share logs or exports publicly.
- For a failed deployment inspect `sudo journalctl -u adsb-dashboard-apply -u adsb-dashboard-recover -b`. For connectivity check `systemctl status caddy adsb-dashboard.socket adsb-dashboard-radar.socket adsb-dashboard-gps.socket adsb-dashboard-adsbfi.socket adsb-dashboard-worker.socket`. Use the [NixOS manual](https://nixos.org/manual/nixos/stable/) for console recovery and generations.
- The radar uses a bundled [aircraft type table](../web/station-dashboard/src/lib/airframes.ts). To update it, download the [FAA spreadsheet](https://www.faa.gov/airports/engineering/aircraft_char_database) and run `uv run --with openpyxl python scripts/dashboard_airframes.py path/to/aircraft.xlsx` from the repository root. The script rounds the larger listed wingspan to whole feet and includes the maximum takeoff weight and propulsion type. Check the source date and review the diff before rebuilding. The installed dashboard never downloads the workbook.
- `just dashboard-dev` starts Vite in demo mode. `just dashboard-test` runs the worker tests, Svelte diagnostics, a production build and Playwright. Provide Chromium through `CHROMIUM_PATH`, `/usr/bin/chromium` or Playwright. Run with SOPS and age installed for the encrypted round-trip test.
- `nix build .#station-dashboard` builds the packaged server. `nix build .#checks.x86_64-linux.dashboard-vm -L` tests trusted HTTPS, pairing, the guide, personal preferences after a restart, authenticated radar and reception data, role-filtered GPS streams, generation reporting and recovery with simulated receiver units in a disposable NixOS VM. A Linux builder with virtualization support is required.
