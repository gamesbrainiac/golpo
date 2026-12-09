# First device test: Samsung Galaxy Tab S8 (SM-X700)

This installs the debug build of Golpo on the tablet over USB and checks that it launches.
It needs the Mac toolchain (FVM and the Android SDK at `~/Library/Android/sdk`) and a USB-C
cable that carries data, not only power.

## 1. Prepare the tablet

1. Open Settings > About tablet > Software information.
2. Tap Build number seven times. Enter the lock screen PIN if asked. A message says
   Developer mode has been turned on.
3. Go back to Settings. Open the new Developer options entry and turn on USB debugging.

## 2. Connect it

1. Plug the tablet into the Mac with the USB-C cable.
2. On the tablet, accept the "Allow USB debugging?" prompt. Tick "Always allow from this
   computer" to avoid seeing it again.
3. Check from the Mac. `adb` is not on your PATH; the repo scripts add it, so use the SDK copy:

   ```
   ~/Library/Android/sdk/platform-tools/adb devices
   ```

   The tablet must be listed with the state `device`.

## 3. Install and launch

From the repo root:

```
make setup
make install-android
```

`make setup` reports whether the Android SDK and `adb` were found. `make install-android`
builds the debug APK, installs it with `adb install -r`, launches Golpo and checks the
process is running. The first build can take several minutes.

## What success looks like

The last line reads like this, and Golpo is open on the tablet:

```
OK: me.nafiulis.golpo running on SM-X700 (<serial>), pid <number>
```

For live development with hot reload, use `make run-android`. The debug APK is built at
`app/build/app/outputs/flutter-apk/app-debug.apk` (`make build-android-host` builds it
without a device).

## Troubleshooting

- "device ... is unauthorised": unlock the tablet and accept the "Allow USB debugging"
  prompt. If it does not appear, run `adb kill-server`, unplug and replug the cable, or in
  Developer options use "Revoke USB debugging authorizations" and connect again.
- "no device attached": check that USB debugging is on, the tablet is unlocked, and
  `adb devices` lists it. Try another USB port.
- Nothing listed at all, or the tablet only charges: the cable is probably charge-only.
  Use a cable that supports data. If a USB mode notification appears on the tablet, choose
  file transfer (MTP).
- "several devices attached": unplug the others, or choose one with
  `ANDROID_SERIAL=<serial> make install-android` (serials come from `adb devices`).
- "Android SDK not found" or "adb not found": install the SDK platform-tools, or set
  `ANDROID_HOME` to the SDK folder.
- The install is refused or the app does not appear: read the message `adb install` printed,
  and check `adb logcat` for the launch.
