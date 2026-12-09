# oMPX
open source dual channel FM Multiplex network transport with Stereo, RDS and SCA support using 192khz FreeLosslessAudioCodec

## Installation (Ubuntu/Debian)

The supported baseline installer deploys the Web UI backend, Nginx reverse
proxy, and Liquidsoap preview runtime. It installs the runtime under
`/opt/mpx-radio` and creates the dedicated `ompx` service account.

Run from a fresh Ubuntu or Debian checkout:

```bash
sudo ./install install
```

For a file-only deployment that does not start or enable services:

```bash
sudo ./install install --no-start
```

The optional Nginx setup can be omitted with `--skip-nginx`. The installer
does not automatically enable the ALSA/Icecast broadcast-processing chain:
that part requires configured audio hardware, source endpoints, and Icecast
credentials. The legacy source/MPX services are not advertised as installed
until their runtime scripts and configuration are included and tested.

A clean Ubuntu 24.04 install and Web UI/API smoke test runs in
[`.github/workflows/ubuntu-install-test.yml`](.github/workflows/ubuntu-install-test.yml).

## Modules

Additional processing modules live in [modules/README.md](modules/README.md).

Current module:
- [modules/multiband_agc.sh](modules/multiband_agc.sh): 3-band compressor + AGC + limiter pipeline using FFmpeg.


## Dependencies

You must have Liquidsoap installed for all processing and preview services to work:

- Install on Debian/Ubuntu:
	sudo apt-get update && sudo apt-get install liquidsoap

Liquidsoap is required for:
- Main processing (ompx-processing.liq)
- Preview processing (ompx-preview.liq)
- All real-time audio streaming and preview endpoints

## Live Web Control UI

The installer now supports an optional oMPX web control service with:
- live channel patch preview from selected ALSA capture endpoint
- real-time waveform and frequency-band visualizers in browser
- patch monitoring to local audio hardware output (optional)
- configurable bind IP, port, and CIDR whitelist (Stereo Tool style workflow)
- optional login authentication (username/password)

This is configured in:
- `encoder/oMPX-Encoder-Debian-setup.sh`

Runtime defaults:
- service: `ompx-web-ui.service`
- default bind: `0.0.0.0`
- default port: `8082`

## RDS Metadata Sidecar

When Program 1/2 RDS sync is enabled, the installer now also writes sidecar JSON files:
- `/home/ompx/rds/prog1/rds-info.json`
- `/home/ompx/rds/prog2/rds-info.json`

Each sidecar includes adjustable RDS fields:
- `ps`, `pi`, `pty`, `tp`, `ta`, `ms`
- `ct` (clock time; local or UTC mode)
- `rt` (current RadioText)

These values are configured in the installer RDS dialog and persisted in `/home/ompx/.profile`.

## Uninstall

Run the root-level uninstaller from the repository checkout:

```bash
sudo ./uninstall
```

The standard uninstaller asks for an explicit `YES` confirmation. It removes the oMPX runtime directory (`/opt/mpx-radio`), oMPX service units, and the oMPX log directory. It preserves the `ompx` service account and home directory, shared system packages, Nginx, Icecast, and ALSA configuration.

The legacy destructive options `--nuke`, `--nuke-packages`, and `--scorch` are not supported by the current safe uninstaller. Do not rely on old instructions describing those options.
