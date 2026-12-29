# NVIDIA GPU for Serpantinum

A bar gauge for NVIDIA cards, drawn like the shell's system monitor.

![NVIDIA GPU](preview.png)

- The ring shows load, temperature, video memory or power draw.
- Hover for load, temperature, VRAM and power against the cap.
- Optional: click to switch between a Quiet and a Full power limit. The icon
  turns into a leaf while Quiet.

On a laptop whose card can power down, the gauge reads it only every 30 seconds
while it is awake, and not at all while it sleeps. This has been tested with a
simulated card, not yet on a real laptop.

## Install

```sh
serpantinum plugin install ddewar.nvidia-gpu
```

Then add **NVIDIA GPU** in **Settings → Bar → General**.

## Needs

- Serpantinum 2.8.0 or newer.
- `nvidia-smi`, which comes with the NVIDIA driver. AMD and Intel cards are not
  supported.

Tested on one desktop RTX card on NixOS with Hyprland.

## What it runs

- `nvidia-smi` as one long-running process, to read the card.
- `sudo -n nvidia-smi -i N -pl WATTS`, only when you click and only if the power
  limit toggle is on. It is off by default.

It sends nothing over the network.

## Power limit toggle

`sudo -n` never asks for a password, so it needs a sudo rule. Be aware that a
rule for `nvidia-smi` lets any program running as your user change GPU settings
as root. Skip this if you only want the gauge.

NixOS:

```nix
security.sudo.extraRules = [{
  users = [ "you" ];
  commands = [{
    command = "/run/current-system/sw/bin/nvidia-smi -i * -pl *";
    options = [ "NOPASSWD" ];
  }];
}];
```

Other distributions, with `sudo visudo -f /etc/sudoers.d/nvidia-power`:

```
you ALL=(root) NOPASSWD: /usr/bin/nvidia-smi -i * -pl *
```

Then turn on **Click toggles the power limit** in **Settings → Plugins**. The
limit goes back to the card's default after a reboot.

The ring uses a shader that ships with the shell and is not part of the plugin
SDK. If an update moves it, the icon and tooltip keep working without the ring.
