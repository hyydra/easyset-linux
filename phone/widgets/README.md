# Phone widgets (Android)

Two home-screen widgets for an Android phone (tested on a Samsung S22, Android 16, both switches):

- **WireGuard switch**: turns a WireGuard tunnel on or off. It tells the official WireGuard
  app to do it (the app's intent API), so the app still owns the keys and the tunnel.
- **Mute switch**: drawn like the iPhone side switch, orange when the phone is silent.

## Build and install

Only packages from the Ubuntu archive are needed:

    sudo apt install default-jdk-headless aapt apksigner zipalign dalvik-exchange android-sdk-platform-23
    phone/widgets/build.sh --tunnel NAME        # NAME = the tunnel's name in the WireGuard app

The phone must be on USB with USB debugging allowed. `build.sh` installs the APK and grants it
the WireGuard control permission and Do Not Disturb access over `adb`; use `--no-install` to only
build. The APK is signed with a local key in `~/.config/easylinux/widgets.keystore`.

## On the phone

1. WireGuard app: menu > Settings > turn on **Allow remote control apps**.
2. Long-press the home screen > Widgets > **easylinux widgets**, add both.

## Limits

- The switch state is read when you tap and every 30 minutes; a change made with the hardware
  buttons shows up on the next refresh.
- Without Do Not Disturb access the mute switch only vibrates (it never mutes completely).
- The WireGuard widget shows "Connected" while any VPN is up, not only this tunnel.
