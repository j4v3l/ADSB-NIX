[ADSB-NIX](../README.md) / [Contributing](../CONTRIBUTING.md) / Releases

# Publication and releases

The community source, private receiver project and release archive serve different purposes. Keep the public repository free of host identities and deployment access. Release automation builds and tests source. Only an operator with access to the station can apply a generation.

## First public repository

Skip this section when working in an existing clean upstream checkout.

1. Keep the original station repository private. Inspect its branches, tags, ignored files and backups. Revoke or rotate any exposed passwords, device and feeder keys or tokens. Follow [GitHub's sensitive data guidance](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) if any history was already shared.
2. From a trusted Git checkout run `just public-source ../ADSB-NIX-public`. Choose a new directory outside the private repository. The [exporter](../scripts/public_source.py) uses the **current contents of tracked paths**, including unstaged edits. Add new project files to the Git index deliberately. It skips untracked files, omits Git history and requires a new output path.
3. Review every exported path, including images, recordings, examples, text in diagrams, attribution and license notices. The exporter filters station inputs and replaces the host entry point, deployment defaults, profile and SOPS document. It cannot recognize an arbitrary value embedded in source code. Check that the public profile has sharing off and the secrets file contains only a comment.
4. Use a fresh Git repository in the reviewed output. Preserve authorship and license notices. Verify the identity and email that will be attached to the commit. The following commands operate on the new source directory only.

```sh
cd ../ADSB-NIX-public
git init -b main
git add --all
git diff --cached --stat
git diff --cached --check
python3 -B scripts/public_source.py --check
nix develop --no-write-lock-file -c gitleaks dir --redact=100 --no-banner
```

Inspect the staged contents yourself. [Configure signing](../CONTRIBUTING.md#sign-your-commits) before the first commit. Verify the entire new history and test a clean clone. Do not push the original branches, tags, reflogs, private issues or build artifacts. Use a new empty GitHub repository for the reviewed source.

```sh
nix develop --no-write-lock-file
gitleaks git --log-opts=--all --redact=100 --no-banner
just audit
just dashboard-test
nix flake check --no-write-lock-file --show-trace --keep-going
```

Install [Playwright's browser](../CONTRIBUTING.md#run-the-checks) before the web tests. Review the repository privately before changing visibility.

## GitHub settings

- Enable [private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/configure-vulnerability-reporting/configure-for-a-repository) and verify **Security → Report a vulnerability** is available. Keep [SECURITY.md](../SECURITY.md) current.
- Review [secret scanning, push protection, alerts and Dependabot](https://docs.github.com/en/code-security/getting-started/quickstart-for-securing-your-repository) for the repository. Confirm that GitHub Actions can run the explicitly pinned actions. Keep the default token read-only.
- Enable Issues and check the four issue forms. The [release categories](../.github/release.yml) use the bug, enhancement, documentation and dependencies labels.
- Keep `main` as the default branch. Create `dev` from `main` for ongoing development. Review workflow, deployment and dependency changes carefully.
- Use disposable Linux runners. Never expose a live station, receiver, user session, age identity or provider credentials to a pull request. Review [GitHub's guidance on Actions security](https://docs.github.com/en/actions/reference/security/secure-use).

### Repository rules

Apply these [GitHub rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets) under **Settings → Rules**. Check that they are active after changing repository visibility or plan.

| Target | Required protections |
| --- | --- |
| Every branch | Require signed commits and block force pushes, including for administrators. |
| `main` and `dev` | Block deletion. Require a pull request, resolved conversations, an up-to-date branch and all three GitHub Actions checks listed below. Allow merge commits and squash merges. |
| Every tag | Block updates, force pushes and deletions with no exceptions. |
| `v*` tags | Limit creation to the release maintainer in a separate rule. This grants no ability to move a tag. |

With a single maintainer, pull requests still require CI and resolved conversations. Require at least one independent approval once a second trusted reviewer has write access. Dismiss stale approvals on new commits. Keep the protection rules free of bypass accounts.

Require full commit SHAs for Actions. Allow only `actions/checkout`, `actions/setup-node`, `actions/upload-artifact`, `actions/download-artifact` and `cachix/install-nix-action`. Review any new action before allowing it. Disable pull request creation and approval by the default workflow token.

## Continuous integration

[CI](../.github/workflows/ci.yml) runs on pull requests, merge groups, pushes to `main` or `dev`, manual dispatch and release verification.

| Job | Coverage |
| --- | --- |
| Source, Python and flake evaluation | The public-source check, a redacted Gitleaks history scan, Nix formatting and lint, Python suites, actionlint, ShellCheck, documentation checks and multi-platform evaluation |
| Dashboard and flight board | Node.js 24, clean installs, npm audits for high and critical advisories, both web builds, Svelte diagnostics, Chromium tests against the demo and project editor, and a fresh walk through the gallery |
| NixOS build and VM tests | Both Nix web packages, the x86_64 station, integration checks and disposable dashboard and Grafana VMs. Requires a Linux runner with KVM. |

The public-source gate intentionally rejects a personalized station checkout, including its encrypted deployment data. Use local checks in a private project. Evaluation for a different architecture is separate from building and running on that hardware.

## Dependency updates

[Dependabot](../.github/dependabot.yml) targets `dev` for routine updates to GitHub Actions, the two npm projects and Python requirements. [Security updates target the default branch](https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference#target-branch), `main`. Bring urgent fixes back into `dev`.

Review releases, lockfile diffs and install scripts. Keep `@types/node` on the major version used by Nix and CI. Raise the Python exporter minimum only when the code requires it and the pinned Nix package supports it. Keep third-party Actions pinned by full commit SHA with a version comment. Use `just update-lock` to review changes to the flake inputs separately.

Both Nix packages use [`importNpmLock`](https://nixos.org/manual/nixpkgs/unstable/#javascript-buildNpmPackage-importNpmLock) to fetch dependencies using the integrity values in `package-lock.json`. After a change, inspect the resolved URLs and integrity fields, run `npm ci --ignore-scripts` in the web project and build the corresponding Nix package from the repository root.

| npm project | Nix package | Build |
| --- | --- | --- |
| [Station dashboard](../web/station-dashboard) | [station-dashboard.nix](../pkgs/station-dashboard.nix) | `nix build --no-link .#station-dashboard` |
| [Flight board](../web/adsb-board) | [flight-board.nix](../pkgs/flight-board.nix) | `nix build --no-link .#flight-board` |

Run `npm audit` in both web projects. Review image digests, new network destinations and application notices separately from dependency updates.

## Draft a release

1. Open a release pull request from `dev` into `main`. Wait for CI and review, then use the merged commit on `main`. Verify the previous release, profile migrations, rollback path, supported architectures, release notes and gallery.
2. Rehearse locally with `bash scripts/release.sh v1.2.3` using the intended version. Check the generated archive with `(cd dist/release && sha256sum --check SHA256SUMS)`. Extract into an empty directory and inspect it. This step creates no tag or remote release.
3. Fetch `origin/main` and confirm that the reviewed release commit is verified on GitHub and passed CI. Sign the tag with `git tag -s v1.2.3 <reviewed-commit>`, substituting the intended version and commit ID. Verify it with `git tag -v v1.2.3` using a trusted local key, then run `git push origin refs/tags/v1.2.3`. The [release workflow](../.github/workflows/release.yml) runs CI on the tag, packages the exact Git commit and produces a compressed source archive and SHA-256 checksum.
4. The final job has repository write access. It downloads the two files, verifies the checksum and tag commit, then uses [GitHub CLI](https://cli.github.com/manual/gh_release_create) to create a **draft**. It does not check out project code, update a station or publish automatically.
5. Download and verify the draft assets. Compare the tag and notes with the reviewed commit. Add upgrade steps, changes to defaults and known limitations, then publish manually. If verification fails, investigate before creating a new version. Keep published tags immutable.
