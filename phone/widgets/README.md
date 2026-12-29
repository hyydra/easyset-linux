# Phone widgets (Android)

Two home-screen widgets for an Android phone (tested on a Samsung S22, Android 16; the Wi-Fi debugging switch is untested until the first run on the phone):

- **Wi-Fi debugging switch**: turns Wireless debugging (adb over Wi-Fi) on or off. It writes the
  system setting `adb_wifi_enabled`, which needs `WRITE_SECURE_SETTINGS`; `build.sh` grants it over `adb`.
  Switching it off ends an adb connection that runs over Wi-Fi; the port changes at every switch-on.
- **Mute switch**: drawn like the iPhone side switch, orange when the phone is silent.

## Build and install

Only packages from the Ubuntu archive are needed:

    sudo apt install default-jdk-headless aapt apksigner zipalign dalvik-exchange android-sdk-platform-23
    phone/widgets/build.sh

The phone must be on USB with USB debugging allowed. `build.sh` installs the APK and grants it
secure-settings write access (Wi-Fi debugging switch) and Do Not Disturb access over `adb`; use `--no-install` to only
build. The APK is signed with a local key in `~/.config/easylinux/widgets.keystore`.

## On the phone

Long-press the home screen > Widgets > **easylinux widgets**, add the ones you want.

## Limits

- The switch state is read when you tap and every 30 minutes; a change made with the hardware
  buttons shows up on the next refresh.
- Without the `adb` grant the Wi-Fi debugging widget shows "Needs adb grant" and changes nothing.
- Without Do Not Disturb access the mute switch only vibrates (it never mutes completely).
