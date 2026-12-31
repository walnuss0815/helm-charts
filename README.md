# ⎈ Helm Charts

A collection of Helm Charts for self-hosted applications on Kubernetes.
Charts live in the `charts/` directory and are published via GitHub Pages and the GitHub Container Registry.

## Repository

```bash
helm repo add walnuss0815 https://walnuss0815.github.io/helm-charts
helm repo update
helm search repo walnuss0815
```

Or install a chart from the OCI registry, without adding the repository:

```bash
helm install <release> oci://ghcr.io/walnuss0815/helm-charts/<chart>
```

The OCI registry has only versions released since it was added; older versions are only in the repository above.

## Local Development

**1. Get the tools.** With [Nix](https://nixos.org) and [direnv](https://direnv.net), `direnv allow` (or `nix develop`) provides `helm`, `kubectl`, `ct`, `helm-docs` and `yq`. Otherwise install [Helm](https://helm.sh/docs/intro/install/), [chart-testing](https://github.com/helm/chart-testing) and [helm-docs](https://github.com/norwoodj/helm-docs) yourself.

**2. Lint a chart** the same way CI does:
```bash
helm lint --strict charts/<chart-name>
ct lint --config ct.yaml --charts charts/<chart-name>
```

**3. Render templates:**
```bash
helm template charts/<chart-name>
```

**4. Package a chart:**
```bash
helm package charts/<chart-name>
# creates <chart-name>-<version>.tgz
```

## Contributing

Contributions are welcome! Please follow these steps:

### Adding or Modifying a Chart

1. **Fork** the repository and create a new branch:
   ```bash
   git checkout -b feat/my-chart
   ```

2. **Make your changes** in the `charts/` directory. Each chart must have:
   - `Chart.yaml` – with `name`, `version`, `appVersion` and `description`
   - `values.yaml` – with documented default values (using `helm-docs` `# --` comments)
   - `templates/` – Kubernetes manifests

3. **Lint your chart** before opening a PR:
   ```bash
   helm lint --strict charts/<chart-name>
   ct lint --config ct.yaml --charts charts/<chart-name>
   ```

4. **Open a Pull Request** against `main`. Use a [Conventional Commits](https://www.conventionalcommits.org/) title; if a related issue exists, append it, e.g. `(#123)`. The CI pipeline lints and installs all changed charts. For branches in this repository, CI regenerates the chart `README.md` in the pull request and may push a `docs:` commit to your branch, so pull before pushing again; for forks this happens in the chart's next release pull request at the latest.

### Releases

[release-please](https://github.com/googleapis/release-please) keeps one release pull request per chart up to date, with the new version and the changelog. Merging it releases the chart.

- Merge a release pull request only after the latest `Release Charts` run has finished. Otherwise newer commits ship under the old version and without a changelog entry.
- Do not edit `version` in `Chart.yaml`, `CHANGELOG.md` or existing versions in `.release-please-manifest.json`.
- Commits land on `main` as they are, so every commit message counts. A commit counts for every chart whose files it changes.
- `!` or `BREAKING CHANGE` is a major release, `feat` a minor and `fix`, `perf`, `revert`, `refactor` and `chore` a patch release. Other types release nothing unless they are breaking. Commits that change only a chart's `ci/` or `tests/` never release it, not even breaking ones.
- A new chart needs an entry in `release-please-config.json` and the version `0.0.0` in `.release-please-manifest.json`. Its first release is `0.1.0`. To remove a chart, remove both entries.
- A chart that depends on a new version of a sibling chart can only be updated once that sibling is released.
- If publishing a release fails, the next run of the `Release Charts` workflow repairs it, but only as long as no newer version of that chart was released. Run it by hand to do that sooner.

### Commit Style

Please use [Conventional Commits](https://www.conventionalcommits.org/):

```
feat(immich): add a startup probe
fix(webdav): quote the claim name
docs(readme): update contributing guide
```

### Chart Documentation

All `values.yaml` parameters must be documented with [`helm-docs`-style](https://github.com/norwoodj/helm-docs) comments:

```yaml
# -- Number of replicas for the deployment
replicaCount: 1
```

To preview the generated `README.md` locally, run:

```bash
helm-docs
```

## License

Apache 2.0
