from pathlib import Path
r=Path(__file__).parent
(r/'docs/FIRMWARE.md').write_text('''# Borges for Xteink X4

[Download borges-x4.bin](https://github.com/runadev-arg/borges-firmware/releases/latest/download/borges-x4.bin) · [Release notes and checksums](https://github.com/runadev-arg/borges-firmware/releases/latest) · [Source code](https://github.com/runadev-arg/borges-firmware)

Borges is the firmware installed on the reader. The KOReader ZIP is a separate download and does not install on an X4.

## Install

1. Back up your microSD card. This download is for **Xteink X4**.
2. Download `borges-x4.bin` and compare its SHA-256 against the release checksum file.
3. Connect the X4 by USB. If your current firmware supports installing a `.bin` from the SD card, use its firmware update screen. Otherwise, open the [upstream flashing tool](https://crosspointreader.com/#flash-tools), choose **X4 → Custom .bin**, and select the downloaded file.
4. Keep the device connected until installation finishes. Restart into **Borges**.
5. Connect Wi-Fi and open **Settings → System → Borges → Pair device**. Approve the code in your [Borges account](https://borges.runadev.com/devices/pair), then choose **Sync now**.

For factory USB-locked devices, follow the upstream device-specific preparation instructions before attempting a custom firmware installation. Do not select another hardware model.

## Existing installations

Borges migrates the previous settings directory, saved connection and synchronization queue on first boot. Keep your backup until you have checked your library and annotations. If migration cannot complete, it stops and asks you to retry rather than starting with empty settings.
''',encoding='utf-8')
(r/'docs/CROSSPOINT.md').write_text('# Borges firmware\n\nThe installation guide is now [Borges for Xteink X4](FIRMWARE.md).\n',encoding='utf-8')
(r/'docs/RELEASING.md').write_text('''# Publishing Borges

1. Update `borges.koplugin/plugin_version.lua` and the release notes.
2. Run `python -m unittest discover -s scripts -p 'test_*.py'`.
3. Run `python scripts/package.py --tag v<VERSION>`.
4. Check that `dist/borges.koplugin.zip` contains one root folder, `borges.koplugin/`, with `main.lua` and `_meta.lua` directly inside it.
5. Commit and push the matching version tag. The release workflow publishes the installable ZIP and SHA-256 checksums.

Published versions are immutable. Use a new version for changes. Private configuration files and test fixtures are excluded from the package.
''',encoding='utf-8')
p=r/'README.md';s=p.read_text(encoding='utf-8').replace('Borges firmware firmware','Borges firmware')
s=s.replace('Keep the folder name unchanged so existing installations and updates remain compatible.','')
s=s.replace('## Update','## Updating an earlier installation\n\nClose KOReader. Rename the existing Borges plugin folder to `borges.koplugin` before copying the new files into it. Keep your local configuration files and leave only one copy of the plugin in `plugins/`. Restart KOReader.\n\n## Update')
s=s.replace('<p align="center"><a href=', '<p align="center"><a href=',1)
s=s.replace('## Your reading, connected','<p align="center"><a href="https://github.com/totokatz/borges.koplugin/releases/latest/download/borges.koplugin.zip"><img src="docs/assets/download.svg" width="290" alt="Download Borges for KOReader"></a> <a href="https://github.com/runadev-arg/borges-firmware/releases/latest/download/borges-x4.bin"><img src="docs/assets/download-crosspoint.svg" width="290" alt="Download Borges for X4"></a></p>\n\n[Install Borges firmware on Xteink X4 →](docs/FIRMWARE.md)\n\n## Your reading, connected')
p.write_text(s,encoding='utf-8')
f=r.parent/'.task-borges-firmware'
(f/'README.md').write_text('''# Borges

Your library, on your reader too.

**[Download Borges for Xteink X4](https://github.com/runadev-arg/borges-firmware/releases/latest/download/borges-x4.bin)** · [Installation guide](https://github.com/totokatz/borges.koplugin/blob/main/docs/FIRMWARE.md) · [Open Borges](https://borges.runadev.com)

Borges is e-reader firmware with a connected library, reading progress, highlights, notes and offline synchronization. The boot screen, menus, device interface and updates all use the Borges name.

## Install

Download `borges-x4.bin` from the latest release. Back up the microSD card and verify the published SHA-256 before installing. Follow the linked installation guide for your device; the KOReader plugin is a separate package.

After installation, connect Wi-Fi and open **Settings → System → Borges → Pair device**. Approve the code in your Borges account and choose **Sync now**.

## Build

Initialize the pinned SDK and install PlatformIO, then run:

```sh
git submodule update --init --recursive
pio run -e borges_release
```

The firmware is written to `.pio/build/borges_release/firmware.bin`.

## Attribution and license

This firmware is a fork of the [upstream reader project](https://github.com/crosspoint-reader/crosspoint-reader), using [FreeInk SDK](https://github.com/Free-Ink/freeink-sdk). Original copyright notices and licenses are retained. See [LICENSE](LICENSE).
''',encoding='utf-8')
