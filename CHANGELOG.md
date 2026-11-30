1.0.0 (11/30/2026)
------------------

* First release with scanning, pairing, connecting, disconnecting and forgetting devices
* Native C++ backends for Windows (Win32 Bluetooth API), Linux (BlueZ) and macOS and iOS (IOBluetooth and GameController in Objective-C++), and a Java bridge for Android
* Device kinds from the Bluetooth class of device and controller types (Xbox, PlayStation, Nintendo, 8BitDo, Steam)
* Events for found, updated, connected, disconnected, paired and unpaired devices, controllers, scans, state and action results
* Automatic periodic scans with `startAutoScan()`
