# Changelog

HyperOS 4 / Android 17 (China base). Verified on `annibale`, `OS4.0.7.0.XPKCNXM`.

## System

- SukiSU Ultra pre-patched into `boot.img`, manager installed on first boot
- APK signature check bypassed in `framework.jar` + `services.jar` — patched APKs install without re-signing
- Screenshot restriction removed
- Power menu delay removed (China build treated as global)
- Device policy version check bypassed — older APKs install
- Broadcast block removed — no more delayed notifications
- Tracking hosts blocked via `/system/etc/hosts`

## Settings

- OxygenOS-style layout (13 classes + 4 methods)
- My Device: two horizontal cards, 20px gutter, params card hidden on main page
- Device info card shows storage, OS version and XMS version
- BugOS logo replaces the HyperOS wordmark, tinted per light/dark
- OS version row shows `BugOS 1.1 | OS4.0.7.0…`
- Bootloader reports locked
- "Assisted GPS" toggle restored
- Google services entry shown on China ROM
- Setup Wizard: all three recents styles

## Notifications

- `FcmWakeFilter` baked into `services.jar`
- GMS exempted from PowerKeeper, firewall broken again on every boot
- Per-app FCM whitelist, Greezer disabled
- SystemUI whitelist patched through dex
- Blur for media island and media notification

## Performance

- `/system/bin/bugos-perf` with 3 profiles
- PowerKeeper FPS cap and battery-saver CPU bit removed
- 120Hz / 90Hz / 1Hz + SmartFPS added to `device_features`
- Advanced texture (blur), MEMC and GameTurbo animation unlocked
- Low-RAM thresholds zeroed, GPU/CPU level forced to 4
- Memory Extension no longer disabled

## Apps

- Weather and Gallery replaced
- Xiaomi market given `INSTALL_PACKAGES` so store updates install
- 62 multilang overlays, HyperOS fonts
- LunarisDolby for audio
- BugOS v6 boot animation
- China apps debloated, ROM launcher kept

## Activation

- Manual serial registration, one-time flash tickets
- Image encryption
- Recovery streaming
- Installer cleans images in background, aborts before wiping on a failed partition

## Removed

- Zygisk stack (ZygiskNext + Vector + TrickyStore), HyperIsland
- Fake Lock, GMS APEX swap, `gpsfix` mod, `MIUIThemeManager` patch
- KernelSU Next, Kaorios Toolbox, Toolbox inside Settings
- MIUI fonts, GApps mod, ThemeManager mod

## Known

- Maps blue dot sometimes missing — GMS location filter, not the ROM
- Indoors positioning uses cell / Wi-Fi, not satellites
