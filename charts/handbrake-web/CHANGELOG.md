# Changelog

## [4.0.0](https://github.com/walnuss0815/helm-charts/compare/handbrake-web-3.0.5...handbrake-web-4.0.0) (2026-12-31)


### ⚠ BREAKING CHANGES

* **handbrake-web:** webdav.config uses snake_case keys, passwords not wired by the webdav chart must be bcrypt hashes, and access rules match differently.

### Features

* **handbrake-web:** upgrade webdav to v6 ([70d8d94](https://github.com/walnuss0815/helm-charts/commit/70d8d94cca16215e40e468496fdd1b256adb7d97))

## [3.0.5](https://github.com/walnuss0815/helm-charts/compare/handbrake-web-3.0.4...handbrake-web-3.0.5) (2026-12-31)


### Maintenance

* **deps:** update helm release webdav to v4 ([504d568](https://github.com/walnuss0815/helm-charts/commit/504d5688c596295807d659373d2e5fb27cd7fcff))
