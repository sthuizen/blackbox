Blackbox is a local Linux flight recorder written in Blood. Review slowdowns, resource peaks, app history and one-second incident captures. Recording is opt-in. The Omarchy tray and process history are optional.

**Testing release for Linux x86-64.** The 30-day stability assessment is still open. Keep a backup of important history. This release uses the 0.16.0 state layout. Existing services keep their current executable until restarted.

Download the Linux archive, PKGBUILD and SHA256SUMS together. In the download directory run the following commands.

```sh
sha256sum -c SHA256SUMS
tar -xzf blackbox-1.0.0-rc.1-linux-x86_64.tar.gz
cd blackbox-1.0.0-rc.1-linux-x86_64
./blackbox --help
./blackbox --dashboard
```

For a per-user installation, choose `tools/install-linux.sh` or `tools/install-omarchy.sh`. Neither starts recording on a fresh install. Checksums detect damaged downloads and are unsigned.

See the [installation and rollback guide](https://github.com/sthuizen/blackbox/blob/v1.0.0-rc.1/docs/INSTALL.md) for Arch packaging and service activation. Please report reproducible issues with synthetic examples. Keep personal logs and process names private.
