# omc-pool-chart

[Oh My CPA](https://github.com/WizisCool/oh-my-cpa) with a **Quota pool** chart on the Trends page: remaining quota summed across all OAuth accounts of a provider, projected at the recent burn rate (1h / 3h / 6h), with reset jumps, pool-empty and first-empty times.

- `patches/pool-chart.patch`: the change, applied on top of each upstream release.
- `.github/workflows/build.yml`: every 6 hours, builds the latest upstream release with the patch for linux/arm64 and publishes it as `<upstream tag>-pool.<patch hash>`. A patch that no longer applies fails the run and nothing is published.
- `omc-update.sh`: installs the newest release on a native OMC host (checksum, backup, swap, health check, rollback).
