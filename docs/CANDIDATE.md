**Prebuilt Linux x86-64 download for testing.** Stable v1.0 requires a passing 30-day stability test. That assessment is pending.

RC2 adds live fan RPM and a shared history chart for fan speed, CPU temperature and GPU temperature under **Hardware → Overview → Fan**. Older records remain readable.

Use the [Linux executable archive](https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2/blackbox-1.0.0-rc.2-linux-x86_64.tar.gz) on distributions with glibc 2.38 or newer and the standard dynamic loader. Check `uname -m` and `getconf GNU_LIBC_VERSION`. No compiler, Git, root privileges or package build required. Skip PKGBUILD and the source archives. There is no native ARM or musl download for RC2.

From an empty directory in Bash, download and verify the archive. The checksum is unsigned.

```sh
base=https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2
file=blackbox-1.0.0-rc.2-linux-x86_64.tar.gz
curl -fL "$base/$file" -o "$file" &&
  curl -fL "$base/SHA256SUMS" -o SHA256SUMS &&
  grep -F "  $file" SHA256SUMS | sha256sum -c - &&
  tar -xzf "$file" &&
  cd blackbox-1.0.0-rc.2-linux-x86_64 &&
  ./blackbox --help
```

After `OK` and the version banner, run `./blackbox --dashboard` and press q to exit. To try local history with no other recorder running, run `./blackbox --record --count 10` followed by `./blackbox --report 5`.

The terminal dashboard, history and reports work without Omarchy. The tray requires Omarchy. Background recording is opt-in. This candidate retains the 0.16.0 state layout. Keep a backup before upgrading.

**[Current no-build installation guide](https://github.com/sthuizen/blackbox/blob/main/docs/INSTALL.md)** · [Full feature reference](https://github.com/sthuizen/blackbox/blob/main/README.md)

Use the online guide for per-user installation, systemd or foreground recording, upgrades, rollback and troubleshooting. Please use synthetic examples in issue reports.
