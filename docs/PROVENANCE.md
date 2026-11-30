# Provenance and licensing

The public tree contains no captured images, local logs, Windows binaries, firmware/DSP byte arrays, proprietary AIQB/CPF tuning, compiled modules, MOK certificates or private keys. The references below are public hardware/software identifiers, not machine serials. Upstream authors' public attribution, including their `MODULE_AUTHOR` contacts, is retained in unchanged GPL sources.

## Redistributed source

| Path | Origin / changes | License |
| --- | --- | --- |
| `dkms/galaxybook-ov02e10-0.1.0/` | Working sensor source from the reference installation; Linux v7.0 CCI OV02E10 driver with the Intel register/control correction and kernel API compatibility check | GPL-2.0, as marked in source |
| `patches/ov02e10-intel2107299.patch` | Port of [Intel commit 2107299b85dfc4e7ce666873a29fc8afe1961d03](https://github.com/intel/ipu6-drivers/commit/2107299b85dfc4e7ce666873a29fc8afe1961d03) against [Linux v7.0 ov02e10.c](https://github.com/torvalds/linux/blob/v7.0/drivers/media/i2c/ov02e10.c); the full DKMS source also includes packaging/version and API compatibility support | GPL-2.0 |
| `dkms/max98390-hda-1.0/` | Byte-identical source and DKMS configuration from [Andycodeman/samsung-galaxy-book-linux-fixes](https://github.com/Andycodeman/samsung-galaxy-book-linux-fixes/tree/4f3f39b036cca18bdab3c41da2160fdb3269e3ac/speaker-fix), revision **4f3f39b036cca18bdab3c41da2160fdb3269e3ac**, except the firmware-bearing `max98390_hda_filters.c` is omitted | GPL-2.0, as marked in source |
| `bin/max98390-hda-i2c-setup.sh` | Same upstream revision; byte-identical to reference installation | GPL-2.0 |
| `bin/max98390-hda-check-upstream.sh` | New reporting-only adaptation of upstream's detector; never removes DKMS | GPL-2.0 |
| `patches/libcamera-0.7.0-galaxybook.patch` | Complete local working-tree diff against libcamera v0.7.0, revision **b7854fd07d42168f099b5ce30d1702e0e0875bf5**; includes later EGL/RAW10 changes absent from the earlier saved patch | LGPL-2.1-or-later |
| `config/camera/ov02e10-uf.json` | Apache-2.0 Intel sensor JSON from packaged IPU7x HAL; Samsung tuning name, disabled AIQD persistence, explicit HFLIP/VFLIP=0 | Apache-2.0 |
| `config/camera/ov02e10.yaml` | Local empirical profile, not a laboratory calibration | CC0-1.0 |
| Other integration scripts/configuration | Generalized from the reference setup; installer/journal, session detection and keyd merge are new | GPL-2.0-only |

Full license texts are in `LICENSES/`. Kernel source author names and notices are retained. Kevin Cuperus authored the upstream MAX98390 driver and filter integration; Andycodeman supplied the out-of-tree packaging, I2C enumeration and associated integration. The register/control change comes from Intel's OV02E10 sensor work, not invented register values.

The sensor C source SHA256 is:

```text
791ebd098ed7497e81e5824f7e92afcbcaf44461dbcc246f3cf5b8dd21d3b22a
```

Its tested module srcversion is `922DD7CE9FDFA0F101A0AB5`; the stock Ubuntu/Linux v7.0 driver srcversion was `C44AB6EF116E0C557D09F59`.

## Runtime downloads

### Samsung camera tuning

Microsoft Update Catalog item **8ab3757e-2cc0-402e-908d-2369315a73c8**, Intel Corporation System sensor-driver version **70.26100.0.13**. Only `OV02E10_KADC832_LNL.aiqb` is extracted, using `cabextract`; no executable is run.

Official download:

```text
https://catalog.s.download.windowsupdate.com/c/msdownload/update/driver/drvs/2024/11/14a4d428-f6bf-4280-830a-6f7b6e739f05_7b3808b5855317f990f10189a9602454e8ad54d5.cab
```

| Artifact | Size / SHA256 |
| --- | --- |
| Complete CAB | `957ae7cc929073023e69a267eafa27dfd982f9c374deca98bfb46646e50cf371` |
| `OV02E10_KADC832_LNL.aiqb` | 367665 bytes; `fd7360c108ca668434526c2d91a342efd496ef3bcc69e8a5ff7efa42e8dd0965` |

Both hashes were checked using a fresh official-source download and the AIQB hash matched the reference installation. The CAB contains a signature trailer for which cabextract may print an extra-bytes warning; the pinned full CAB and extracted-file hashes remain mandatory. Distribution/use rights for proprietary vendor content remain with its vendor; this repository does not relicense it.

### Speaker DSP tables

The omitted `max98390_hda_filters.c` includes upstream's Google Redrix DSM tables, whose separate firmware licensing was not established during this task. It is intentionally **not redistributed** here. At install time it is retrieved from the upstream speaker-fix project, not described as an official Samsung firmware download:

```text
https://raw.githubusercontent.com/Andycodeman/samsung-galaxy-book-linux-fixes/4f3f39b036cca18bdab3c41da2160fdb3269e3ac/speaker-fix/src/max98390_hda_filters.c
SHA256: 0171ee0f45f6bb338ad1f55603aa414bac7f82f65686e6a7b192f862d7d505b8
```

This hash matches the reference installation's source. It is fetched as source data, compiled with the remaining GPL driver, and installed only on the target machine. Optional extracted Windows per-amplifier tables are absent and unused. Do not infer that GPL markings on a wrapper establish redistribution rights for all embedded firmware data.

### Intel userspace and kernel modules

[OEM IPU7 PPA](https://launchpad.net/~oem-solutions-group/+archive/ubuntu/intel-ipu7) and [OEM IPU6 PPA](https://launchpad.net/~oem-solutions-group/+archive/ubuntu/intel-ipu6) for Ubuntu `resolute`. Their shared Launchpad signing-key fingerprint is **23CBDB455F3792D18EF17E63A630CA96910990FF**. The installer downloads that public key from Ubuntu's keyserver and checks its fingerprint. APT authenticates signed metadata and each package's checksum. No unverified `apt-key` trust or unsigned package fetch is used.

The exact tested userspace versions are recorded in `config/camera/tested-versions`. Intel's closed HAL dependencies/firmware come from these authenticated distro packages and Ubuntu firmware packages. Canonical-signed PSYS and v4l2loopback modules come from Ubuntu's signed kernel packages; they are not rebuilt or signed with a local key.

Related upstream projects: [ipu7-drivers](https://github.com/intel/ipu7-drivers), [ipu7-camera-bins](https://github.com/intel/ipu7-camera-bins), [ipu7-camera-hal](https://github.com/intel/ipu7-camera-hal), [icamerasrc](https://github.com/intel/icamerasrc), [v4l2-relayd](https://launchpad.net/v4l2-relayd).

### libcamera source build

Ubuntu archive sources, exact package baseline **0.7.0-1ubuntu2**:

```text
https://archive.ubuntu.com/ubuntu/pool/main/libc/libcamera/libcamera_0.7.0.orig.tar.gz
SHA256: ebd90a3aa2ca87a39323ffb7a4f5bbf72090b43a2431133759620b63e982db87

https://archive.ubuntu.com/ubuntu/pool/main/libc/libcamera/libcamera_0.7.0-1ubuntu2.debian.tar.xz
SHA256: 0ee3195d74ad85b089c62eb7b2904023f8556544b2d9dbcc67aa834ddde5a09e
```

The installer verifies both hashes, applies Ubuntu's quilt series, the complete local patch and `libcamera-debian-nodoc.patch` (explicitly disabling Meson documentation to match the nodoc packaging profile), builds with the Debian packaging and tests, and installs/holds the five runtime packages. Source-build temporary signing material and artifacts remain outside the public tree and are removed with the temporary build directory. Nothing is copied from the reference machine's private signing infrastructure.

### Egis SDCP fingerprint driver

Community source (downloaded at installation, not redistributed here):

```text
https://github.com/david-bartlett/libfprint-egismoc-sdcp
Branch: egismoc-sdcp
Commit: f0234b3d81c6f90e1808f2854c2e6a3e63836a3b
License: LGPL-2.1-or-later (upstream COPYING; LICENSES/LGPL-2.1.txt)
```

The installer fetches the exact commit over HTTPS and requires `git rev-parse HEAD` to equal the full pinned revision before building unmodified source. Only `egismoc` is compiled, with TOD disabled; documentation, introspection, GTK examples, installed tests, udev rules and hwdb are disabled. Only `libfprint-2.so.2.0.0` and its SONAME symlink are installed under `/opt/galaxybook-fprint/f0234b3/lib/`. Built-file SHA256 and link-text hashes enter the rollback journal. Build outputs depend on the Ubuntu toolchain; the commit verification pins source, not a universal binary hash. No vendor Linux driver, firmware blob, distro-library replacement, PPA or global `ldconfig` configuration is used.

The fprintd drop-in, explicit opt-in SDDM PAM merger and libinput quirk merger are new GPL-2.0-only integration code. The quirk follows the [keyd README FAQ](https://github.com/rvaiya/keyd#why-is-disable-while-typing-not-working), marking `keyd virtual keyboard` as internal so libinput can pair it with the touchpad. No keyd source is redistributed for this addition. Upstream libfprint MR !547 and issue #635 were unmerged at the reference date (2026-11-30); reconsider this workaround when Ubuntu supports `1c7a:05a5` natively.
