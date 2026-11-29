# Galaxy Book Linux

Reinstall the Linux hardware workarounds tested on the **Samsung Galaxy Book 960XHA / NP964XHA**, Intel Lunar Lake, IPU7 and OmniVision OV02E10. The reference system runs **Ubuntu 26.04 amd64, KDE Plasma 6.6, kernel 7.0.0-44-generic, Secure Boot enabled**. This is a community integration, not a Samsung or Intel product.

| Component | What this repository configures |
| --- | --- |
| Camera | Intel hardware ISP, Samsung tuning, on-demand `Samsung Intel Camera` at `/dev/video50`, upright 1080p output and exact V4L2 30/1 negotiation |
| Alternative camera | Patched libcamera 0.7.0 software ISP, local OV02E10 profile, package holds and mode selector |
| Speakers | Two signed MAX98390 DKMS modules, four amplifier enumeration and boot services |
| Microphone | Standard Ubuntu SOF firmware, ALSA UCM, PipeWire and WirePlumber; no microphone-specific override was found |
| Fn keys | Settings, touchpad, keyboard backlight, microphone mute, Intel camera toggle and Fn-lock OSD |

The source laptop was inspected without changing its running configuration. Camera reopen and capture tests had passed during the original fixes; reboot and suspend/resume remain unverified. See [the inventory and validation record](docs/INVENTORY.md).

## Install

Use a normal clone or download of this repository. Inspect the scripts, then run from its directory:

```sh
sudo ./install.sh --dry-run
sudo ./install.sh
```

Internet access and working Ubuntu `main`, `universe` and `restricted` archives are required. The scripts reject other hardware unless `--force` is supplied; Ubuntu 26.04 amd64 is required even with that flag. Do not use `--force` to assume compatibility with another speaker layout or camera sensor.

The default installs all five components. You can repeat selectors or use comma-separated names:

```sh
sudo ./install.sh --only camera
sudo ./install.sh --only camera,fnkeys
sudo ./install.sh --skip speakers
sudo ./install.sh --only libcamera
```

`camera` installs the Intel stack and sensor driver; `libcamera` separately builds the alternative software ISP. Building libcamera installs Ubuntu build dependencies and takes longer than other components. The five local packages use version `0.7.0-1ubuntu2+galaxybook1`. An existing different libcamera ABI/version is rejected rather than replaced silently. APT operations refuse package removal; exact-version development/Python dependencies can require an explicit matching-package upgrade first.

The installer configures services for the **next boot**. It never reboots, suspends, reloads running hardware modules, restarts the graphical session or restarts PipeWire during installation. Finish MOK enrollment if requested, then reboot when convenient. Repeating installation compares managed files and preserves originals. A different source already registered under the same DKMS name/version causes a stop. A previously selected libcamera mode is preserved.

## Secure Boot

The scripts use Ubuntu's standard `dkms generate_mok` flow and existing DKMS framework settings. Ubuntu normally uses `/var/lib/shim-signed/mok/MOK.der`. An already enrolled certificate is reused, without exporting the private key. Administrator signing overrides are respected.

For a fresh certificate, the installer requests enrollment using `update-secureboot-policy --enroll-key` (or `mokutil --import` for an explicitly configured alternative certificate). Choose a one-time password at its prompt. At the next boot's blue **MOK Manager** screen, select **Enroll MOK → Continue → Yes**, enter that password, then boot again. The DKMS modules cannot load under Secure Boot until enrollment is confirmed. No password or private key is stored in this repository. Uninstall deliberately retains MOK material because other modules may depend on it.

Check after boot:

```sh
mokutil --sb-state
dkms status
modinfo -F signer ov02e10
modinfo -F signer snd_hda_scodec_max98390
```

## Camera

The Intel path combines Ubuntu's Canonical-signed IPU7 PSYS and v4l2loopback modules, the OEM Solutions Group IPU7/IPU6 PPAs, `icamerasrc`, `v4l2-relayd` and genuine Samsung OV02E10 tuning. A separate `/etc/camera/galaxybook-intel/` configuration preserves the packaged files. The service uses on-demand capture, rotates NV12 by 180 degrees, converts to YUY2 and exposes `/dev/video50` with `exclusive_caps=1`. An `ExecStartPost` ioctl helper normalizes `timeperframe` to **1/30**, fixing Chrome/PipeWire startup negotiation.

The sensor DKMS package ports Intel's OV02E10 initialization/control correction from [ipu6-drivers commit 2107299b](https://github.com/intel/ipu6-drivers/commit/2107299b85dfc4e7ce666873a29fc8afe1961d03) onto the Linux 7.0 CCI driver. Explicit zero flip controls prevent stale libcamera flips from corrupting Intel-mode orientation/colour. This correction eliminated the observed right-side column stripes in the original camera work.

The OEM key fingerprint is verified before installation:

```text
23CBDB455F3792D18EF17E63A630CA96910990FF
```

APT checks archive signatures and package checksums. The PPA preferences allow only the selected camera userspace packages and reject unrelated PPA packages. Tested userspace versions are pinned; kernel metapackages are allowed to advance.

No Samsung `.aiqb`, Intel closed library, firmware, Windows driver or compiled module is included here. At install time the Samsung sensor-driver **70.26100.0.13 CAB** is downloaded directly from Microsoft's Update Catalog CDN. Both CAB and extracted AIQB SHA256 checksums must match before use. The CAB is treated as data and never executed. If the URL disappears, obtain exactly that version from [Microsoft Update Catalog](https://www.catalog.update.microsoft.com/Search.aspx?q=70.26100.0.13), verify the hashes in [PROVENANCE](docs/PROVENANCE.md), and update the fetch URL only after checking it. Do not substitute a newer DOL/HDR tuning file.

After boot, choose **Samsung Intel Camera** in applications. In Chrome, enable **`chrome://flags/#enable-webrtc-pipewire-camera`** and relaunch Chrome yourself if its UI requests it. This installer does not modify browser profiles or flags.

Close camera apps before changing modes:

```sh
galaxybook-camera-mode status
galaxybook-camera-mode libcamera
galaxybook-camera-mode intel
```

Run from any terminal while one active local graphical session is present on `seat0`. Mode changes intentionally restart that user's PipeWire/WirePlumber, briefly reconnecting audio. In libcamera mode, choose **Built-in Front Camera**. Existing application previews may need reopening. Mode selection persists across boots and repeated installation.

The software ISP patch includes sensor metadata, the DMI rotation quirk, the measured Bayer phase, unpacked RAW10 selection and EGL edge-preserving filtering. The CC0 tuning is empirical, not laboratory calibration. Neither ISP integration establishes Windows HDR parity or exact per-unit optical calibration. Advertised 30 fps does not establish the physical sensor clock.

## Speakers and microphone

The speakers use `max98390-hda/1.0` with `snd_hda_scodec_max98390` and `snd_hda_scodec_max98390_i2c`. Source is retained with its upstream attribution. The I2C service finds the ACPI MAX98390 bus and probes only the expected additional amplifier addresses, `0x39`, `0x3c` and `0x3d`; ACPI already creates `0x38`.

The driver's upstream C file containing **Google Redrix DSP firmware tables** is excluded from this public tree and fetched from a pinned upstream revision with SHA256 verification when installing. Its bytes and the resulting modules are not redistributed here. Optional Windows amplifier tuning `max98390-galaxybook.bin` was absent on the source laptop and is not required or downloaded. The reference uses the driver's built-in Redrix fallback. Verify audio at a modest volume after boot.

The reference laptop also had an upstream-detection service that can automatically remove the driver. This repository installs a **diagnostic-only** version, reporting possible native support without deleting the workaround. Verify the kernel's complete Samsung codec integration and all speakers before removing DKMS.

No custom microphone UCM, modprobe option, PipeWire policy or firmware replacement was found. Ubuntu's `alsa-ucm-conf` and `firmware-sof-signed` verified without package-file differences. Normal device/profile selection and the desktop mute state still apply; no private per-user audio state is reproduced.

## Fn keys

| Key | Action |
| --- | --- |
| Fn+F1 | KDE System Settings |
| Fn+F5 | Toggle the touchpad and its paired mouse device through KWin |
| Fn+F9 | Cycle keyboard backlight through KDE Power Management |
| Fn+F10 | KDE microphone mute shortcut |
| Fn+F11 | Toggle only the Intel relay; resets on boot |
| Fn+F12 | Show the hardware Fn-lock notification |

`acpid` handles Samsung `SAM0430:00` notify events. Helpers use `loginctl` to find the active, non-remote graphical session on `seat0`; they do nothing if the session is absent or ambiguous. No account name, home directory or desktop bus address is hardcoded.

The hwdb maps internal-keyboard scancode `0x76` to F24. The installer **merges one binding** into `/etc/keyd/default.conf`:

```ini
[control+meta]
f24 = command(/usr/local/bin/galaxybook-touchpad-toggle)
```

Existing unrelated settings are preserved and the exact original file is backed up. An incompatible existing F24 binding, duplicate section or configuration that does not match the internal `0001:0001` keyboard causes an error; resolve that conflict explicitly. If another keyd config also claims the internal keyboard, consolidate it yourself first. A new default file matches only the internal keyboard. `systemd-hwdb update` and the input udev trigger run after changes. Services take effect after boot.

Fn+F11 controls the relay rather than blocking raw sensor access, and does nothing in libcamera mode. It is not a hardware privacy switch.

## Uninstall and rollback

```sh
sudo ./uninstall.sh --dry-run
sudo ./uninstall.sh
sudo ./uninstall.sh --only fnkeys

galaxybook-camera-rollback              # Intel camera component only
galaxybook-camera-sensor-rollback       # only a sensor DKMS registration this installer created
```

Original files, service enablement and managed file hashes are journaled under `/var/lib/galaxybook-linux/`. Uninstall checks for user edits before restoring files. If one changed, preserve your changes and resolve that difference before retrying. Backups survive a partial install failure. Installer-created DKMS registrations are removed for all kernels, their stock modules restored on disk, and initramfs refreshed. Inherited DKMS registrations are left alone. No live module is forcibly unloaded; reboot when convenient.

The full uninstall also restores prior libcamera package versions when this installer replaced them and removes only the holds it added. Those versions must still be available from APT. If they disappeared, rollback stops and retains the journal. `galaxybook-camera-rollback` leaves the separate libcamera component installed. Sensor-only rollback stops the relay and requires a reboot to activate the restored driver; rerun `--only camera` to reapply the correction.

Installed APT dependencies, build dependencies, MOK certificates and private keys are retained. No `autoremove`, package purge or deletion of user data is performed. Empty managed directories may remain. A preserved pre-existing setup is restored rather than erased.

## Kernel updates and troubleshooting

Both DKMS packages have `AUTOINSTALL=yes`; Ubuntu rebuilds and signs them when matching kernel headers are installed. The installer adds `linux-modules-ipu7-generic` and `linux-modules-v4l2loopback-generic` so new generic kernels receive Canonical-signed IPU7 PSYS and loopback modules. Keep the tested kernel until the new kernel works. Different kernel flavours or API changes need maintenance; only `7.0.0-44-generic` was built and checked here.

```sh
dkms status
journalctl -b -u galaxybook-intel-camera.service
journalctl -b -u max98390-hda-i2c-setup.service
journalctl -b -u max98390-hda-check-upstream.service
v4l2-ctl -d /dev/video50 --get-parm
```

Missing modules under Secure Boot: check MOK enrollment and DKMS build logs under `/var/lib/dkms/`. A camera service failure: close other camera consumers, verify PSYS and `/dev/video50`, and inspect the journal. A busy loopback device: close its consumers before switching mode; helpers never kill applications. If `/dev/video50` or v4l2loopback is already used by another application, resolve that conflict before installation.

Camera userspace pins and libcamera holds deliberately preserve the tested integration and also prevent automatic security fixes for those packages. Review upstream releases and retest before updating. Remove the camera tested-version pin only as an explicit maintenance step; never pin kernel/security updates globally.

## Validation and credits

```sh
./tests/check.sh
```

This runs ShellCheck on all shell entry points and DKMS configs, Python syntax checks, and focused tests for repeat installation, rollback, drift refusal and keyd merging. Source/download validation and the laptop dry-run record are in [INVENTORY](docs/INVENTORY.md).

Thanks to [Andycodeman's Samsung fixes](https://github.com/Andycodeman/samsung-galaxy-book-linux-fixes), Kevin Cuperus and [SOF PR #5616](https://github.com/thesofproject/linux/pull/5616), [Intel IPU7 drivers](https://github.com/intel/ipu7-drivers), [Intel IPU6 sensor drivers](https://github.com/intel/ipu6-drivers), [Intel camera HAL](https://github.com/intel/ipu7-camera-hal), [icamerasrc](https://github.com/intel/icamerasrc), [libcamera](https://libcamera.org/), and Ubuntu's OEM maintainers. See [PROVENANCE](docs/PROVENANCE.md) for exact revisions, hashes and licenses.
