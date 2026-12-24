# Get help with ADSB-NIX

For a possible security problem, use the [private reporting process](SECURITY.md). For a setup question, open a **Setup and hardware help** issue. Use **Bug report** for a reproducible failure and **Feature request** for a proposed change.

## Find the right starting point

| Symptom | First check |
| --- | --- |
| No aircraft on the radar | Open **Overview → 1090 MHz reception**. Check for samples, accepted messages and a recent position. A working decoder can receive aircraft outside the selected range. |
| Missing SDR or GPS | In **Receiver**, rescan USB on the computer running the dashboard. Check VM passthrough and device ownership. Open **GPS** for fix age and satellite counts. |
| Provider shows no data | Check **Overview → View networks**, the **Feeders** settings and the provider's own status page. A running local process cannot confirm delivery. |
| Build blocked by a key | Check **Secrets → Missing required** in the private project. [Create a station](docs/STATION_DASHBOARD.md#start-a-separate-community-station) if you are still in the public template. |
| A test is about to expire | Use **Resume deployment** on the station. Confirm only after checking access and reception. Let the test expire or choose rollback if you need the previous system. |
| Unsure which screen to use | Browse the [screenshot gallery](docs/GALLERY.md), [dashboard guide](docs/STATION_DASHBOARD.md) or [operations guide](docs/OPERATIONS.md). |

## Before filing an issue

Try the same steps in `just dashboard-demo` if possible. Include the ADSB-NIX revision, NixOS version, CPU architecture, browser and operating mode. Useful commands include `git rev-parse --short HEAD`, `nix --version` and, on a station, `systemctl is-active adsb-dashboard.socket`. Quote the smallest relevant, redacted error.

Use a product family such as RTL-SDR or u-blox for hardware questions. Keep serials, account names, IP addresses, station coordinates, tokens, private hostnames and exported data out of the report. For an account, provider quota or feeder registration problem, contact the provider directly.
