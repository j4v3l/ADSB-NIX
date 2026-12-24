# ![ADSB-NIX — Aircraft tracking on NixOS](docs/media/masthead.svg)

[![NixOS on x86_64 and ARM64](docs/media/nixos.svg)](docs/OPERATIONS.md#architecture-selection)
[![GitHub Actions CI](docs/media/ci.svg)](.github/workflows/ci.yml)
[![SvelteKit dashboard](docs/media/dashboard.svg)](docs/STATION_DASHBOARD.md)
[![MIT license](docs/media/license.svg)](LICENSE)

**ADSB-NIX turns a NixOS machine and a radio into an ADS-B receiver.** Watch local aircraft, check your antenna signal and manage the station from a browser. Nix builds each configuration, and you can try a change for five minutes before keeping it.

[Try the demo](#try-the-demo) · [Browse the gallery](docs/GALLERY.md) · [Set up a receiver](#set-up-a-receiver) · [Contribute](CONTRIBUTING.md)

<a href="docs/GALLERY.md">
  <picture>
    <source media="(max-width: 520px) and (prefers-color-scheme: dark)" srcset="docs/screenshots/station-phone-dark.png">
    <source media="(max-width: 520px)" srcset="docs/screenshots/station-phone-light.png">
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/station-dark.png">
    <img src="docs/screenshots/station-light.png" alt="Northfield demo station showing the radar, message rate, radio assignments and an OpenSky feeder alert" width="100%">
  </picture>
</a>

*Northfield is a simulated station. One feeder is missing a key so you can practice diagnosing it.* [Light](docs/screenshots/station-light.png) · [Dark](docs/screenshots/station-dark.png) · [Phone](docs/screenshots/station-mobile.png)

[Watch the station walkthrough](docs/screenshots/station-traffic.mp4) · [Tour account preferences](docs/screenshots/station-preferences.mp4)

## Try the demo

From a trusted checkout with [Nix flakes](https://wiki.nixos.org/wiki/Flakes) enabled, run

```sh
nix develop
just dashboard-demo
```

Open [the local dashboard](http://127.0.0.1:4174/dashboard/). The first launch downloads the locked web dependencies. No radio, account or provider key is required. If you already have Python 3.11+ and Node.js 24 with npm, you can run `python3 -B dashboard/start.py demo 4174` directly.

1. Open **Overview → Good signal** to inspect reception. Expand the radar and select a flight.
2. Open **Feeders → OpenSky Network** to see the missing credential. Use only made-up values in the demo.
3. Change **Receiver → Maximum range**. Open **Changes**, review the draft, build it and start a simulated test. Try rolling back.

Stop with Ctrl+C. Restarting resets the simulated station. Personal display preferences can persist in the browser. To inspect real hardware while keeping flights and changes simulated, use `just dashboard-demo-usb`. Device identifiers can appear in that mode.

## Inside the station

![Receiver data enters readsb in Ultrafeeder. The dashboard reads local traffic. Sending data to feeder networks is optional.](docs/media/signals.svg)

| What you want to do | Where to look |
| --- | --- |
| See what your antenna receives | [Radar](docs/screenshots/station-radar.png) reads local readsb tracks. [Reception](docs/screenshots/station-reception.png) separates signal strength, lost samples and message rate. |
| Select radios and set your position | [Receiver](docs/screenshots/station-receivers.png) assigns 1090 MHz ADS-B and optional 978 MHz UAT. [GPS](docs/screenshots/station-gps.png) shows satellites and lets you review a fix before saving it. |
| Choose where data goes | [Feeders](docs/screenshots/station-feeders.png) has individual provider settings. New stations start with sharing off. [ADSB.fi Open Data](docs/STATION_DASHBOARD.md#use-adsbfi-open-data) is a separate, optional radar source that uses your saved location. |
| Add a decoder or viewer | [Applications](docs/AVIATION.md) lists radio requirements, dependencies, network access and credentials for each integration. |
| Maintain the host | [Services](docs/screenshots/station-services.png), [Monitoring](docs/screenshots/station-monitoring.png) and [Backups](docs/screenshots/station-backups.png) cover health, Grafana, Prometheus, recovery and snapshots. |
| Share access | [Users](docs/screenshots/station-users.png) separates viewers, operators and administrators. [My account](docs/screenshots/station-account.png) keeps units, time, radar range and appearance personal. |

[Explore every dashboard page, dialog highlights and mobile views →](docs/GALLERY.md)

## Set up a receiver

Start with a working **x86_64 or ARM64 NixOS** host, a supported receiver, an antenna and an Ed25519 SSH public key. Check your board's boot requirements and keep console access for the first deployment.

> [!IMPORTANT]
> The public source is a template. Keep your station configuration, location, device IDs, age key and encrypted credentials private. Never switch a machine to the unconfigured template.

1. In `nix develop` run `just dashboard-new`. Open [Setup](http://127.0.0.1:4175/dashboard/#Setup), pair with the terminal code and choose **Create an independent station**.
2. Follow the [installation guide](docs/STATION_DASHBOARD.md#start-a-separate-community-station) to back up the new age identity, import the target's disk configuration and configure the receiver. Run `just dashboard-project` **inside the new private project** to save edits.
3. Review the host's users, SSH access and mounts. Deploy from the private project. [Verify the station certificate and pair](docs/STATION_DASHBOARD.md#pair-the-live-dashboard) at [adsb.local/dashboard](https://adsb.local/dashboard/) on your trusted network.

### Apply a change

The dashboard edits a versioned [station profile](hosts/adsb-station/profile.nix) and writes credentials through SOPS. The local editor saves to disk. On an installed station, an administrator can [review the diff](docs/screenshots/station-review.png), [build](docs/screenshots/station-ready.png) and [test a generation](docs/screenshots/station-testing.png). Confirm while connected or let the trial expire to restore the previous generation.

Keep boot, disks, users and custom services in Nix. [Sync live changes back to your private checkout](docs/STATION_DASHBOARD.md#change-a-running-station) before deploying again.

![ADSB-NIX aircraft track](docs/media/route.svg)

## Guides and development

- [Dashboard handbook](docs/STATION_DASHBOARD.md) covers hardware, account roles, browser notifications and deployment recovery.
- [Operations reference](docs/OPERATIONS.md) covers NixOS modules, sidecars, gain control, monitoring and troubleshooting.
- [Aviation catalog](docs/AVIATION.md) lists supported applications and [feed destinations](docs/AVIATION.md#direct-feed-destinations).
- [Local analytics](docs/OLLAMA_AI_INTEGRATION.md) and [model training](docs/ADSB_MODEL_TRAINING.md) are optional.
- Start new work from `dev` and target `dev` in pull requests. `main` is the release branch. [Contributing](CONTRIBUTING.md) covers checks and screenshot generation. [Release guide](docs/RELEASING.md) explains CI and draft releases.

Use [Support](SUPPORT.md) for setup questions and reproducible bugs. Report vulnerabilities [privately](SECURITY.md). Contributions follow the [code of conduct](CODE_OF_CONDUCT.md).

Project code is [MIT licensed](LICENSE). Third-party services and [product marks](web/station-dashboard/static/marks/NOTICE.txt) retain their own terms.
