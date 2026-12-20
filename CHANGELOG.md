1.5.0 (12/20/2026)
------------------

* Keyboard and mouse support: `onKeyboardFound`, `onKeyboardConnected`, `onKeyboardDisconnected`, `onMouseFound`, `onMouseConnected` and `onMouseDisconnected`
* `keyboards()`, `connectedKeyboards()`, `nearbyKeyboards()`, `mice()`, `connectedMice()`, `nearbyMice()`, `inputDevices()` and `connectedInputDevices()`
* `BluetoothDevice.isKeyboard`, `isMouse`, `isInput` and `hasPointer` for keyboards with a touchpad
* Better keyboard and mouse detection from names, like K380, Keychron, MX Master and Magic Mouse
* `onPairingCode` with the code to type on a keyboard while pairing, on Android, Windows, macOS and Linux; PIN keyboards get a random PIN instead of none
* `InputPresence` tells whether a physical keyboard or mouse is connected, from the Android input devices and the connected Bluetooth ones, with `onKeyboardChange` and `onMouseChange`
* `Bluetooth.systemInputDevices()` and `onInputDevicesChanged` on Android
* Keyboards and mice are remembered, reconnected with `autoReconnect` and warned about with `onBatteryLow` like controllers
* Linux pairs with the `DisplayOnly` agent so passkeys show without waiting for an answer

1.4.0 (12/12/2026)
------------------

* `ControllerPresence` tells whether a real controller is connected, from the input system's gamepads and the connected Bluetooth controllers
* Phone sensors and buttons reported as gamepads (fingerprint readers, `gpio-keys` and others in `ignoredNames`) are ignored
* `connectDelay` and `disconnectGrace` keep touch controls from flickering on short drops
* `onChange`, `onAdded`, `onRemoved`, `controllers()`, `count()` and `primaryType()` for button prompts
* The same controller seen by Bluetooth and the input system is counted once

1.3.0 (12/11/2026)
------------------

* Bluetooth audio route: `audioRoute`, `onAudioRouteChanged`, `activeAudio()`, `audioDevices()` and `connectedAudio()`
* `suggestedOffset()` for rhythm games, from the calibrated, measured or estimated latency of the route
* Per-device calibration with `setCalibration()`, `clearCalibration()`, `calibrations()`, `setCalibrations()` and `onCalibrationChanged`
* `AudioLatency` estimates by codec (SBC, AAC, aptX, aptX HD, aptX LL, aptX Adaptive, LDAC, LC3)
* Android reports route changes with `AudioDeviceCallback`, detects LE Audio and hearing aids, and measures the output latency
* `onAudioConnected`, `onAudioDisconnected`, `BluetoothDevice.isAudio` and `BluetoothDevice.latency`

1.1.0 (12/02/2026)
------------------

* `autoReconnect` connects remembered controllers again when they are found nearby
* Controllers are remembered when they connect (`rememberConnected`), with `remembered`, `remember()`, `unremember()`, `setRemembered()` and `onRememberedChanged` so the game can save the list
* `onBatteryLow` once a connected controller goes under `batteryLowThreshold`, and `onBatteryChanged`
* `controllerByName()` and `batteryOf()` match a connected Bluetooth controller to the gamepad name reported by the input system
* `BluetoothDevice.batteryLow` and `BluetoothDevice.remembered`

1.0.0 (11/30/2026)
------------------

* First release with scanning, pairing, connecting, disconnecting and forgetting devices
* Native C++ backends for Windows (Win32 Bluetooth API), Linux (BlueZ) and macOS and iOS (IOBluetooth and GameController in Objective-C++), and a Java bridge for Android
* Device kinds from the Bluetooth class of device and controller types (Xbox, PlayStation, Nintendo, 8BitDo, Steam)
* Events for found, updated, connected, disconnected, paired and unpaired devices, controllers, scans, state and action results
* Automatic periodic scans with `startAutoScan()`
