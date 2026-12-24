# Contributing to ADSB-NIX

Small fixes, clearer setup instructions, hardware compatibility reports and accessibility improvements are welcome. You can work on the whole dashboard with simulated traffic.

Read the [code of conduct](CODE_OF_CONDUCT.md) and [support guide](SUPPORT.md). Use [private reporting](SECURITY.md) for security concerns. Never attach a station export, pairing code, USB serial, feeder identifier, location or decrypted file.

## Start locally

Use `dev` as the base for features, fixes and dependency updates. GitHub opens the repository on `main`, the release branch. Keep development separate from your private station and review the flake before entering its shell.

In a clone of the project, fetch the latest `dev` and create a topic branch. If you cloned a fork, add the original repository as `upstream` and substitute `upstream` for `origin` below.

```sh
git fetch origin dev
git switch --no-track -c improve-receiver-setup origin/dev
nix develop
just dashboard-demo
```

Open [the demo](http://127.0.0.1:4174/dashboard/). Try **Viewer**, **Operator** and **Admin** in the role selector. Use `just dashboard-dev` for the local Vite development server. The production demo builds with the Node adapter. Both local modes bind to loopback. Use synthetic inputs for screenshots and recordings.

The development shell includes Node.js, Python, SOPS, age, the Nix formatters and the workflow checkers. In a Git checkout it attempts to install the [pre-commit hooks](.pre-commit-config.yaml). Review them before enabling direnv. Run `just --list` to see the available commands.

## Sign your commits

Every commit you propose needs a verified signature on GitHub. If you already sign with SSH, GPG or S/MIME, check that Git uses the right account and email in this clone. Otherwise, with Git 2.34 or later and your SSH private key loaded in your agent, [add the public key to GitHub as a signing key](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/adding-a-new-ssh-key-to-your-github-account). A key used for SSH login needs a separate signing entry.

Set the path to your own public key. These settings apply only to this clone.

```sh
git config --local gpg.format ssh
git config --local user.signingkey "$HOME/.ssh/id_ed25519.pub"
git config --local commit.gpgsign true
git var GIT_COMMITTER_IDENT
```

Use a verified email or your GitHub-provided no-reply address. Check for **Verified** on the pull request’s **Commits** tab. If a new commit is still local, fix the signing setup and run `git commit --amend --no-edit -S`. A DCO sign-off (`git commit -s`) only adds a text trailer. See [GitHub’s signing guide](https://docs.github.com/en/authentication/managing-commit-signature-verification/telling-git-about-your-signing-key) for other key types.

Force pushes are blocked on every upstream branch. Add follow-up commits to an open pull request. To catch up with the base, run `git fetch origin dev` and `git merge -S origin/dev` on your topic branch. Substitute `upstream` when working from a fork. If you need to replace published commits, push a new branch and open a replacement pull request.

## Find the right files

| Area | Start here |
| --- | --- |
| NixOS targets, packages and checks | [flake.nix](flake.nix), [pkgs](pkgs), [tests](tests) |
| Host policy and station profile | [station.nix](hosts/adsb-station/station.nix), [profile.nix](hosts/adsb-station/profile.nix), [dashboard wiring](hosts/adsb-station/dashboard-profile.nix) |
| Receivers and integrations | [Ultrafeeder](modules/nixos/ultrafeeder), [aviation modules](modules/nixos/aviation), [services](modules/nixos/services) |
| Validation, secret handling and live changes | [station profile](dashboard/station_profile.py), [worker](dashboard/worker.py), [NixOS service](modules/nixos/services/dashboard.nix) |
| Dashboard and APIs | [SvelteKit](web/station-dashboard/src), [catalog](web/station-dashboard/src/lib/catalog.json), [browser tests](web/station-dashboard/tests) |
| Flight board | [Web app](web/adsb-board), [Nix package](pkgs/flight-board.nix) |
| Signal, analytics and training | [Gain control](autogain), [exporters](ml), [training](training) |

Use existing patterns for Nix options, component spacing, typography, keyboard interactions and theme tokens. Format Nix with `alejandra`. Keep individual changes focused and explain why they help an operator.

## Run the checks

```sh
nix develop
just audit
```

`just audit` checks Nix formatting, unused code, static analysis, both Python suites, workflow syntax, the release script, local documentation links and flake evaluation. For a frontend change install the browser once on a Linux development machine with Chromium dependencies available.

```sh
cd web/station-dashboard
npm ci --ignore-scripts
node_modules/.bin/playwright install --only-shell chromium
cd ../..
just dashboard-test
```

You can also set `CHROMIUM_PATH` to a compatible Chromium executable. The browser tests use two disposable servers on loopback ports 4194 and 4195. Stop conflicting development processes first. For the flight board use `cd web/adsb-board && npm ci --ignore-scripts && npm run build`.

On x86_64 Linux with KVM, run the same package and VM checks as CI.

```sh
nix build --no-link --no-write-lock-file .#flight-board .#station-dashboard
nix flake check --no-write-lock-file --show-trace --keep-going
```

The dashboard guest exercises trusted HTTPS, pairing, roles, telemetry and recovery. The Grafana guest checks first-run credentials and password persistence. For a single test use `nix build -L .#checks.x86_64-linux.dashboard-vm` or `nix build -L .#checks.x86_64-linux.grafana-vm`. See [aviation testing](docs/AVIATION.md) for the additional, opt-in container test.

## Dashboard gallery

Use the production build with the browser installed as above. From the repository root, run

```sh
just dashboard-gallery
just docs-check
```

This regenerates [the gallery](docs/GALLERY.md) and [screenshots](docs/screenshots) using a fresh browser and a temporary server. It rejects external requests and checks the station name and sample inventory. Sign-in, project setup, account security and remote traffic use local fixtures in [the capture script](web/station-dashboard/scripts/screenshots.mjs). Keep them aligned with the production interfaces.

After `npm test` in `web/station-dashboard`, run `node scripts/screenshots.mjs --check` for an in-memory walkthrough with temporary captures. It checks page coverage, browser errors, file names and the gallery index. Rendering varies by host, so review the actual images manually at phone and desktop widths. Check light, dark, system, reduced motion, keyboard focus and empty states.

To refresh the two silent walkthroughs, run `npm run walkthroughs` in `web/station-dashboard`. Recording requires Playwright’s Chromium and FFmpeg downloads plus a system `ffmpeg` with the libx264 encoder on your PATH. Still captures do not need the encoder. Review both videos before committing them.

## Add a setting or integration

1. Describe the upstream source, licensing, maintained images, CPU support, required radios, ports, outbound destinations and credentials. Document how to tell whether it is actually working.
2. Add the Nix module or option under [modules/nixos](modules/nixos). Keep new sharing and optional applications disabled by default. Provide runtime secret files and assertions for incompatible settings.
3. Update the shared [catalog](web/station-dashboard/src/lib/catalog.json), TypeScript and Python validation, Nix mapping and migrations together. Keep existing profiles readable. Never evaluate user-supplied expressions or insert secret values into Nix derivations.
4. Update the [fresh station defaults](dashboard/station-defaults.json) and the independent [populated demo](web/station-dashboard/src/lib/server/sample.json) as needed. Preserve the [legacy migration fixture](tests/fixtures/station/hosts/adsb-station/station.json).
5. Add failure and permission tests, the user-facing guide and a gallery entry for a new page. Explain what must restart and how to roll back. If adding a dependency, update the relevant lockfile and [build the Nix package](docs/RELEASING.md#dependency-updates).

## Send a pull request

Choose **base: dev** in GitHub. From a topic branch, the equivalent GitHub CLI command is `gh pr create --base dev`. Maintainers promote tested changes from `dev` to `main` for releases and bring any urgent fixes on `main` back to `dev`.

- Use the [pull request template](.github/PULL_REQUEST_TEMPLATE.md). Explain the behavior before and after, the commands you ran and which hardware or architectures you tested.
- Include synthetic screenshots for visible changes. Describe new permissions, network access, migrations and compatibility with existing stations.
- Check `git diff --check` and `git diff --cached`. In a public Git checkout run `python3 -B scripts/public_source.py --check` and `gitleaks dir --redact=100 --no-banner` from the development shell.
- Keep your topic branch free of station files. Add new source paths to the [public exporter](scripts/public_source.py) and [station creator](dashboard/community.py) only when needed. Retain license notices for imported work.

[CI and releases](docs/RELEASING.md) · [Security policy](SECURITY.md) · [MIT license](LICENSE)
