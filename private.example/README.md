# Private Per-Unit Overlay Template (`private.example/`)

Copy this directory to `private/` (which is ignored by Git) or store the same layout in a separate **private GitHub repository** referenced by `PIANO_PRIVATE_REPO` + `PIANO_PRIVATE_TOKEN`.

Never commit real per-unit files to a public repository.

## Required Layout

```text
private/
├── build.env                      # User credentials, hostname, timezone, autologin
├── device/
│   ├── thp-calibration.json       # Extracted from stock ODM piano_nova_{csot,boe}_thp_config.ini
│   ├── bluetooth-address          # Stock Bluetooth MAC (XX:XX:XX:XX:XX:XX)
│   ├── wlan-address               # Stock Wi-Fi MAC (XX:XX:XX:XX:XX:XX)
│   └── sensor-registry.tar        # Optional: tar of usr/share/piano/sensors/registry-private
├── fingerprint/
│   └── piano-fp/                  # 30 Goodix TA & payload files (gfpia.mdt, gfpia.b00..b08, 20 *.bin)
└── partitions/                    # Optional: LUN 0 GPT backup for single-boot GPT generation
    ├── lun0-head.bin
    ├── lun0-tail.bin
    └── lun0-blocks.env
```

Use `tools/extract-private-files.sh --serial <ADB_SERIAL>` to populate `private/` automatically from your rooted tablet.
