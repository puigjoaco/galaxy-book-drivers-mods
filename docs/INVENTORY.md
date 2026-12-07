# Reference inventory and validation

Inspected **2026-11-29**. Personal account names, machine network identity, DMI serials, captured media and MOK identity/key material are intentionally omitted.

## Reference system

Samsung DMI product `960XHA`, model family NP964XHA, Intel Lunar Lake, Ubuntu 26.04.1 LTS amd64, kernel `7.0.0-44-generic`, KDE Plasma 6.6. Secure Boot is enabled.

### Camera

- `galaxybook-ov02e10/0.1.0`, installed through DKMS for the running kernel; GPL source under `/usr/src/galaxybook-ov02e10-0.1.0/`. The existing enrolled local MOK signs it. No private keys were read or transferred.
- Canonical-signed `linux-main-modules-ipu7-7.0.0-44-generic` and `linux-modules-ipu7-generic`, `7.0.0-44.44`; PSYS is used by the Intel hardware ISP. The reference also has the signed version-specific v4l2loopback module, but lacks its generic metapackage; this repo adds that metapackage for future kernels.
- OEM IPU7/IPU6 `resolute` archives with a dedicated keyring and allowlist/preferences. Exact userspace versions are in the repository config.
- Samsung `OV02E10_KADC832_LNL.aiqb`, matching the SHA256 documented in PROVENANCE, plus custom Intel sensor JSON using GRBG10 and explicit zero flips.
- `galaxybook-intel-camera.service`, on-demand `v4l2-relayd`, `/dev/video50`, label `Samsung Intel Camera`, `exclusive_caps=1`, NV12 rotation by 180 degrees, conversion to YUY2, exact `timeperframe=1/30` normalization after startup.
- WirePlumber disables its libcamera monitor and raw IPU7 V4L2 nodes in Intel mode.
- Five held libcamera runtime packages at `0.7.0-1ubuntu2+galaxybook1`; profile `/etc/libcamera/ipa/simple/ov02e10.yaml`. Mode/full-Intel/sensor-only rollback helpers exist.

The earlier saved `galaxybook-camera.patch` omitted later RAW10/EGL changes. The repository carries the **complete** working-tree diff from the local v0.7.0 checkout, plus the empirical profile.

### Speakers

- `max98390-hda/1.0`, **DKMS**, not a manually copied standalone `.ko`.
- Two modules: `snd-hda-scodec-max98390` and `snd-hda-scodec-max98390-i2c`, installed under the running kernel's `updates/dkms/`, signed with the enrolled MOK.
- Source `/usr/src/max98390-hda-1.0/` matches Andycodeman's `speaker-fix/` at commit `4f3f39b036cca18bdab3c41da2160fdb3269e3ac` byte for byte.
- `max98390-hda-i2c-setup.service` plus `/usr/local/sbin/max98390-hda-i2c-setup.sh`; live amplifier devices include ACPI's first device and `0x39`, `0x3c`, `0x3d` on the detected bus.
- Original automatic upstream-removal service also exists. This repository substitutes a diagnostic-only check, keeping rollback under explicit control.
- No optional `max98390-galaxybook.bin`, special speaker modprobe file, custom speaker UCM or extra firmware file was found. The firmware-bearing Redrix table source is fetched at install time and excluded from the public tree.

### Microphone

Updated **2026-12-02**. The initial system had no microphone-specific configuration or echo/noise processing in PipeWire. `dpkg -V alsa-ucm-conf firmware-sof-signed linux-firmware` returned no differences. The card uses `sof-hda-dsp`, stock `sof-hda-generic-2ch.tplg`, `firmware-sof-signed 2025.12.2-1`, `alsa-ucm-conf 1.2.15.3-1ubuntu1.7` and PipeWire 1.6.2. The digital microphone is stereo 48 kHz; the analog headset microphone is a separate UCM node.

Before processing, simultaneous local/forwarded speech captures had matching levels (within about 0.3 dB per band), no transport gaps or clipping, speech RMS around −22 dBFS and quiet intervals around −40 dBFS. This isolates the capture/call processing path from remote-desktop transport. SOF TDFB and DRC were enabled; capture volume was 0 dB. The decoded IIR is a roughly 50 Hz high-pass with gain, not a low-pass. A speech spectrum alone does not establish a microphone transfer function. [SOF issue #11559](https://github.com/thesofproject/sof/issues/11559) remains an unresolved report for different Lunar Lake hardware, not proof of a Samsung decimation fault. [SOF issue #11410](https://github.com/thesofproject/sof/issues/11410) recommends testing duplicate dynamic processing rather than assuming a firmware regression.

The component now installs `/etc/galaxybook-microphone/echo-cancel.args`, `/usr/local/bin/galaxybook-microphone`, and a global user `galaxybook-microphone.service`, wanted by `pipewire.service`. Its separately owned WebRTC module creates **Galaxy Book Voice** (mono 48 kHz), captures only the digital microphone, and monitors only the built-in speaker sink for echo reference. It adds high-pass filtering and noise suppression with automatic gain disabled. It does not reroute playback or replace SOF firmware/topology/EQ/beamforming. The helper keeps physical/virtual mute flags synchronized, selects an available analog headset, and preserves other selected inputs. Audio commands use a stable locale because `pactl` localizes JSON availability values and subscription messages.

The component was installed on hardware through `install.sh --only microphone`, repeated without changing managed-file mtimes, and passed both a rollback dry run and a real uninstall/reinstall. Uninstall removed the virtual source and restored the physical default; reinstallation restored the voice source and the existing remote-desktop capture stream. `systemd-analyze --user verify` accepted the unit; it is enabled in PipeWire's dependency graph. Initial activation needed no audio-server restart. A subsequent user-initiated reboot independently confirmed automatic service startup and voice-source default selection at login. No agent initiated a reboot. Both directions of software mute/unmute synchronization passed live checks. Physical Fn-key/LED behavior and headset jack plug/unplug still require hardware/user checks. On 2026-12-06 a listening test recorded the raw microphone and `galaxybook_voice` at the same time for 14 seconds while the user spoke and the speakers played music and a voice clip. The filter lowered the speaker sound by about 28 dB; on playback the user reported their voice clear throughout and almost none of the speaker sound. This is one session, not a call-quality study.

**2026-12-06 stop/greeter fix:** Journals showed subscription EOF raising after systemd's normal stop at 20:05:36 and 20:19:44; the latter traceback was from SDDM's UID 107. Audio/subscription failures now allow 200 ms for the helper's SIGTERM/SIGINT handler before deciding whether to fail. A received stop signal exits cleanly; unexpected failures still raise for `Restart=on-failure`. `ConditionUser=!@system` excludes system users. Regression tests cover stop-time EOF, delayed stop signals, unexpected EOF/disconnection and failed audio queries. All 40 tests plus ShellCheck/syntax checks passed. On systemd 259, unit verification accepted the condition (with an unrelated pre-existing `spice-vdagent.service` warning); direct condition evaluation passed as UID 1000 and failed as SDDM/UID 107, whose user manager was not running. Following a dry run and real install, two user-service stop/start cycles returned `Result=success`, exit status 0 and no traceback; each restored the mono 48 kHz voice source as default. PipeWire, pipewire-pulse and WirePlumber PIDs were unchanged. A second real install preserved all managed-path hashes, modes and timestamps. PipeWire shutdown itself was not exercised.

### Fn keys

- Six acpid event files for `samsung-galaxybook SAM0430:00`: camera notify `0000006f` and Fn codes `0000007c`, `0000007d`, `0000006e`, `0000007f`, `00000080`.
- Helpers for camera relay, Fn actions and touchpad; their original fixed account selection is replaced with active graphical-session detection.
- hwdb `61-galaxybook-touchpad-key.hwdb`: scancode `76` to F24.
- Existing keyd default config includes `[control+meta] f24 = command(...)` alongside unrelated caps-lock behavior. The repo's conflict-aware merger preserves those unrelated settings.

### Fingerprint and touchpad (2026-11-30)

- USB `1c7a:05a5` LighTuning ETU906Axx-E; Ubuntu libfprint `1:1.95.1+tod1-0ubuntu2` did not detect it. Community Egis SDCP source at verified commit `f0234b3d81c6f90e1808f2854c2e6a3e63836a3b` detected **Egis Technology (LighTuning) Match-on-Chip**.
- Reference report confirms the isolated `egismoc`-only release build, TOD/docs/introspection/examples/installed-tests/udev rules/hwdb disabled, under `/opt/galaxybook-fprint/f0234b3/lib/`; only the library and SONAME symlink were installed. `fprintd` maps this library through its systemd drop-in. Distro-library hashes were unchanged. All 47 required ABI symbols were present; `ldd -r` found no unresolved relocations. `fp-print`, `fpi-sdcp` and `fp-sdcp-device` passed in a separate test build with the `virtual_sdcp` fixture enabled.
- Build dependencies include git, build-essential, meson, ninja-build, pkg-config, libglib2.0-dev, libgusb-dev, libssl-dev, libjson-glib-dev and libusb-1.0-0-dev. Reference newly installed versions: libgusb-dev / gir1.2-gusb-1.0 `0.4.9-7`, libssl-dev `3.5.5-1ubuntu3.7`, libjson-glib-dev / gir1.2-json-1.0 `1.10.8+ds-2`, libusb-1.0-0-dev `2:1.0.29-2build1`.
- The isolated-install report explicitly predates the later manual SDDM edit. Task context reports one `auth sufficient pam_fprintd.so max-tries=1 timeout=10` line before `@include common-auth`; this repo makes that edit opt-in. Detection/library loading were verified on hardware; enrollment, matching and PAM login were not verified by this implementation task.
- Reference libinput override marks `keyd virtual keyboard` internal (`MatchUdevType=keyboard`, `AttrKeyboardIntegration=internal`), following keyd's FAQ. It restores the internal keyboard/touchpad association needed by disable-while-typing after logout/login. This repo preserves existing unrelated quirk stanzas.

### Wi-Fi (2026-12-02)

- Intel BE201 (`iwlmld`) on kernel 7.0.0-44-generic, associated with a Wi-Fi 7 mesh using multi-link operation (2.4 GHz + 5.5 GHz links). On 2026-12-01 the kernel logged `WARNING: drivers/net/wireless/intel/iwlwifi/mld/mlo.c:948 _iwl_mld_select_links` every few minutes and the laptop re-associated between mesh nodes (19:12, 19:22, 19:43, 19:48); each event froze real-time remote-desktop video until the next keyframe.
- `/etc/modprobe.d/galaxybook-wifi.conf` sets `options iwlwifi disable_11be=1` (module parameter present in this kernel: "Disable EHT capabilities"). The laptop stays on Wi-Fi 6 at 5 GHz / 160 MHz. Remove the component to return to Wi-Fi 7.

## Validation performed for this repository

- ShellCheck: all shell entry points/libraries and DKMS configs. DKMS-provided/consumed configuration variables are exempted only from its unused/unassigned-variable diagnostics.
- Python: syntax checks and focused tests covering existing-config preservation, repeat keyd merge, F24 conflict rejection, keyboard mismatch/duplicates, repeat managed-file install without mtime changes, original-file rollback, new-file removal, selector flags, interrupted-write recovery, dry-run write avoidance, user-edit refusal and symlink refusal.
- Both sensor and speaker module sources compiled successfully on the local workstation against **7.0.0-44-generic** headers, using `heavy`. No modules were installed or loaded on the workstation. BTF was skipped because the matching `vmlinux` was unavailable.
- Fresh download of the official Microsoft CAB matched its pinned SHA256. Extracted AIQB matched the pinned SHA256 and reference copy. Ubuntu libcamera orig source matched its pinned checksum, and the full patch applied after all four Ubuntu quilt patches.
- The installer was copied into a temporary scratch directory on the reference laptop and run with **`sudo ./install.sh --dry-run`** and **`sudo ./uninstall.sh --dry-run`**, then the scratch directory was removed. It completed successfully. Checksums of system camera/Fn/audio-related configuration and DKMS sources before and after were identical. No configuration files, running services or session state were changed.
- In the initial 2026-11-29 validation, a real installer run on the laptop was **skipped**: generalized helpers, rollback journaling, diagnostic-only speaker check and the missing v4l2loopback metapackage are intentional changes, so a real no-op cannot be proven.
- No reboot, suspend, session/KWin/Plasma/SDDM restart, browser-profile edit or fresh camera/microphone recording was performed during the initial 2026-11-29 validation. Later component checks are documented separately.
- Public-tree scan found no source-machine usernames, home paths, MOK material, serials, captured media or proprietary artifacts. Public upstream author contacts are retained as attribution. Build artifacts, generated libcamera signing material and temporary vendor downloads were removed after validation; private validation logs were retained outside the repo for review.

- Clean local libcamera Debian package build completed successfully with the complete patch, Ubuntu quilt patches and explicit nodoc Meson fix. Upstream tests: **38 passed, 1 expected failure, 0 failures, 31 skipped** (hardware/environment dependent). Debian IPA signature verification passed; all five requested runtime `.deb` files were produced at `0.7.0-1ubuntu2+galaxybook1`. They were not installed on either machine. The initial packaging attempt exposed Ubuntu's nodoc/doxygen mismatch; the explicit documentation-disable patch corrects it without disabling tests.
- Local sensor module srcversion exactly matched the reference (`922DD7CE9FDFA0F101A0AB5`); local speaker core srcversion also matched (`C0C4A8872BC6DB517480FDA`).

## Fingerprint/touchpad repository validation

The new focused tests cover PAM/quirks idempotence without mtime changes, exact original restoration, new-file removal, conflicting configuration, drift refusal on reinstall/uninstall, dry-run write avoidance, opt-in argument validation and SONAME symlink restoration/drift (including inherited dangling links). `./tests/check.sh` passes all **22 tests**, ShellCheck and Python syntax checks. Desktop `install.sh` / `uninstall.sh --dry-run --force --only fingerprint,touchpad` paths completed without writes. The source was freshly fetched and its commit/license/library filename verified. A separate local Meson configuration stopped because this desktop lacks the `gusb` development dependency; no packages were installed and no new binary build was claimed. No real installer was run on the desktop or reference laptop for these components. Current reference functionality comes from the earlier manual installation, not a test of this installer. No new enrollment, login or physical typing/palm test was performed.

## Camera demand/privacy check, 2026-12-06

- On battery (`AC online=0`, battery discharging), the initial 60.000-second service CPU delta was **20.434325 CPU seconds**, or **34.057% of one core**. This was an active capture: the PipeWire camera source had a running client named `Porta camera`, an active 1920×1080 YUY2 30/1 link, and continuous V4L2 capture `DQBUF`/`QBUF` calls. The suspended Plasma video stream belonged to a separate screencast. Merely holding the loopback open did not establish an idle-consumer bug.
- The loopback accepted both legacy and current client-usage event subscriptions, and reported usage `1` during the active capture. The relay's existing event-driven design was retained. Earlier journal accounting (2026-12-05 17:34–18:00) recorded **1.955 CPU seconds over 26 minutes 40.715 seconds**, about **0.122% of one core**, consistent with on-demand idle behavior. Brief idle PipeWire snapshots were observed after unblocking, but no CPU delta was measured in those short windows.
- The later 60.004-second window still included the client's automatic reconnect: **20.133158 CPU seconds / 33.553% of one core**. This is not an idle or efficiency improvement measurement.
- Idle with no camera client (2026-12-06, 60.005-second window): `galaxybook-intel-camera.service` stayed `inactive` with the same invocation and zero restarts, no `v4l2-relayd` process ran and nothing held `/dev/video50`, so the relay used **no CPU**. Releasing the camera while a client is paused is the client's job; repeated capture/idle cycles with that client are not measured here.
- Added a systemd condition honoring `/run/galaxybook-camera-blocked`. The installed Fn+F11 helper was invoked as root: blocking stopped the relay, created the marker, and prevented a manual `systemctl start` (`ConditionResult=no`). A fresh PipeWire capture failed with `target not found`; V4L2 reported no supported capture stream. The existing PipeWire camera node remained cached, so applications must use the marker rather than node presence to identify privacy blocking. Repeated unblock/capture checks succeeded; the marker was absent at handback. Direct raw sensor access is outside this relay privacy control.
- A 60-frame PipeWire capture after warmup produced a visually checked, nonblack, upright 1920×1080 image. V4L2 reported YUYV and exact **30/1**. Initial on-demand frames can be the relay's black splash while the sensor starts. Captured images and diagnostic logs stay outside the repository.
- `tests/check.sh` passed ShellCheck, Python syntax checks and **35 tests**, including two privacy-toggle tests covering marker ordering and debounce. Camera install and uninstall dry-runs succeeded on the laptop. Two real camera installations succeeded, with unchanged managed camera file mtimes on the second run. The updated service condition was checked live. No PipeWire/WirePlumber restart, app termination, reboot, suspend, browser test or physical Fn keypress was performed. The laptop was left in Intel mode, unblocked.

## Open validation limits

A truly fresh OS install, first-time MOK blue-screen enrollment, boot activation, suspend/resume and future-kernel DKMS rebuilds have not been exercised here. Network URLs or pinned versions can disappear. Chrome camera capture/reopen was not tested in this pass; generalized Fn helpers were verified statically and through tests, not by pressing keys in the user's current session. A fresh installation should be followed by physical camera, microphone, speaker and Fn-key checks.
