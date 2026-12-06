# ESP32 (ESPHome)

| Device | Config | IP |
|---|---|---|
| Living room dial (Elecrow 1.46") | `living-room-dial.yaml` | 10.0.1.10 |
| Living room panel (Guition 4848S040) | `living-room-panel.yaml` | 10.0.1.11 |

## Build

```sh
nix build --impure -f esphome.nix -o result-esphome   # once; FHS wrapper for NixOS
./result-esphome/bin/esphome run living-room-dial.yaml --device 10.0.1.10
./result-esphome/bin/esphome logs living-room-dial.yaml --device 10.0.1.10
```

First flash over USB: `--device /dev/ttyACM0` (dial) or `/dev/ttyUSB0` (panel).

## Secrets

`secrets.yaml` (gitignored):

```yaml
wifi_ssid: "..."
wifi_password: "..."
wifi_hidden: true          # SSID is hidden
dial_api_key: "..."      # head -c32 /dev/urandom | base64
dial_fallback_ap_password: "..."
panel_api_key: "..."
panel_fallback_ap_password: "..."
```
