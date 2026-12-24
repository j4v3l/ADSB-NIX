# Security policy

ADSB-NIX manages a NixOS host, attached radios, encrypted credentials and optional outbound feeds. Treat access to a running station and its private deployment repository as privileged.

## Report a vulnerability privately

Use **Security → Report a vulnerability** in the upstream GitHub repository. Include the affected commit or tag, operating mode, expected behavior, impact and the smallest reproduction you can run with synthetic data. Mention whether a viewer, operator, administrator or unauthenticated client is involved. Please allow time for a coordinated fix before publishing details.

If the button is missing, ask a maintainer to enable [private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/configure-vulnerability-reporting/configure-for-a-repository). Keep a public request limited to arranging a confidential channel. Keep the report, logs and proof of concept private. Use the upstream project's own security channel for a problem confined to a third-party component.

This community project has no guaranteed response time or long-term support branches. Include the version you run even if you cannot reproduce the problem on the default branch.

## If a credential has escaped

1. Revoke or rotate the affected key, password or token at its issuer. Replace it on the station and review other places that used it. Replacing a configuration default leaves previously set account passwords in place.
2. Restrict access to the affected repository, logs and artifacts. Check existing branches, tags, forks, clones and caches. Follow [GitHub's guidance for removing sensitive data](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) before making anything public.
3. Review dashboard users, invitations, active sessions, sharing destinations and recent deployments. If an age identity was exposed, treat every secret it could decrypt as exposed. Rotate those credentials and re-encrypt for the new recipients.

## Keep station data private

- Change the [initial Grafana password](docs/OPERATIONS.md#grafana-and-prometheus) on first use. Existing databases retain their previous password after upgrades. Keep anonymous access read-only.
- Keep the dashboard and application endpoints on a trusted network. Use the station's verified HTTPS certificate. Review each external application's own authentication and firewall settings.
- Run `just dashboard-demo` for screenshots. It uses sample hardware and a simulated GPS fix. The USB demo, project editor and live dashboard can reveal device identifiers.
- Keep private station repositories, exports, hardware files, SOPS policies, recovery material, serials, precise locations, feed IDs and browser session data out of public issues, CI and support bundles. Even encrypted files can reveal key names, recipients and deployment history.
- Use **Secrets** or SOPS for credentials. Nix expressions, derivation arguments and files copied to the Nix store can be readable by other users. Review [NixOS account management](https://wiki.nixos.org/wiki/User_management) before provisioning login credentials.
- Review the [data shared by each integration](docs/AVIATION.md#access-and-data-handling). Selecting ADSB.fi on a live station sends rounded coordinates to the provider. Configured outbound feeds are independent of the radar source.
- Build untrusted pull requests only on disposable runners without radios, station keys, deployment access or a shared Docker daemon. The [release workflow](.github/workflows/release.yml) prepares a source archive. Applying a configuration remains a separate, local action.

See [release and publication checks](docs/RELEASING.md) and the [dashboard access model](docs/STATION_DASHBOARD.md#pair-the-live-dashboard).
