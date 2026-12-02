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
