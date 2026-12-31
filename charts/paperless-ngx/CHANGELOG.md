# Changelog

## [8.0.0](https://github.com/walnuss0815/helm-charts/compare/paperless-ngx-7.0.8...paperless-ngx-8.0.0) (2026-12-31)


### ⚠ BREAKING CHANGES

* **paperless-ngx:** with webdav.enabled, webdav.config uses snake_case keys, passwords not wired by the webdav chart must be bcrypt hashes, and access rules match differently.

### Features

* **paperless-ngx:** upgrade webdav to v6 ([c94dad6](https://github.com/walnuss0815/helm-charts/commit/c94dad6328d3efa45ad6ee6fa9c817c7341f37e1))


### Maintenance

* **deps:** update helm release webdav to v4 ([504d568](https://github.com/walnuss0815/helm-charts/commit/504d5688c596295807d659373d2e5fb27cd7fcff))
