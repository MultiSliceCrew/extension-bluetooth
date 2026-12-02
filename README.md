# extension-bluetooth

Find, pair, connect and disconnect Bluetooth devices and game controllers from Haxe.

| Platform | Backend | Scan | Pair and connect | Disconnect | Forget |
| --- | --- | --- | --- | --- | --- |
| Windows | C++, Win32 Bluetooth API | yes | yes (HID and audio services) | yes | yes |
| Linux | C++, BlueZ through `bluetoothctl` | yes | yes | yes | yes |
| macOS | Objective-C++, IOBluetooth | yes | yes | yes | yes |
| iOS | Objective-C++, GameController | controllers in pairing mode | system settings | system settings | system settings |
| Android | Java bridge called through JNI | yes | yes (pairing, HID connect) | HID devices | yes |

Android falls back to the Bluetooth settings screen when the system blocks a step.

## Installation

```
haxelib git extension-bluetooth https://github.com/MultiSliceCrew/extension-bluetooth
```

```xml
<haxelib name="extension-bluetooth" />
```

## Usage

```haxe
import extension.bluetooth.Bluetooth;

Bluetooth.start();

Bluetooth.onControllerFound.add(device -> showPopup(device.displayName, device.controller));
Bluetooth.onControllerConnected.add(device -> showConnected(device));
Bluetooth.onControllerDisconnected.add(device -> pauseGame());
Bluetooth.onActionResult.add(result -> if (!result.ok) showError(result.error));

Bluetooth.startScan(12);
Bluetooth.startAutoScan(60, 10);

for (device in Bluetooth.nearbyControllers())
	device.connect();

for (device in Bluetooth.connectedControllers())
	device.disconnect();
```

Each `BluetoothDevice` has `address`, `name`, `kind` (gamepad, keyboard, mouse, headphones, headset, speaker, phone, computer, watch, tv), `controller` (xbox, playstation, nintendo, 8bitdo, steam, generic), `paired`, `connected`, `nearby`, `rssi`, `signal` (0 to 1), `battery` and `busy`.

Events: `onDeviceFound`, `onDeviceUpdated`, `onConnected`, `onDisconnected`, `onPaired`, `onUnpaired`, `onControllerFound`, `onControllerConnected`, `onControllerDisconnected`, `onScanStarted`, `onScanFinished`, `onStateChange` and `onActionResult`.

`Bluetooth.state` is `UNSUPPORTED`, `OFF`, `ON` or `UNAUTHORIZED`. `requestPermission()` asks for the Android permissions, `requestEnable()` asks to turn Bluetooth on and `openSettings()` opens the system Bluetooth settings.

Scans, pairing and connections run on background threads. Results are queued and delivered on the main thread by `Bluetooth.poll()`, which `start()` runs on a timer.

## Reconnecting and battery

```haxe
Bluetooth.setRemembered(savedAddresses);
Bluetooth.onRememberedChanged.add(addresses -> save(addresses));
Bluetooth.autoReconnect = true;

Bluetooth.batteryLowThreshold = 15;
Bluetooth.onBatteryLow.add(device -> showWarning(device.displayName, device.battery));

var battery:Int = Bluetooth.batteryOf(FlxG.gamepads.lastActive.name);
```

Controllers are remembered when they connect. With `autoReconnect`, a remembered controller that shows up in a scan is connected again (at most once every 20 seconds). `controllerByName()` finds the connected Bluetooth controller that best matches a gamepad name, or the only connected one.

## Permissions

- Android: the manifest asks for `BLUETOOTH_SCAN` (marked `neverForLocation`) and `BLUETOOTH_CONNECT` on Android 12+, and `BLUETOOTH`, `BLUETOOTH_ADMIN` and `ACCESS_FINE_LOCATION` before that. Call `Bluetooth.requestPermission()` before scanning.
- macOS and iOS: add `NSBluetoothAlwaysUsageDescription` to the app's Info.plist.
- Linux: needs BlueZ with `bluetoothctl`.

## License

MIT
