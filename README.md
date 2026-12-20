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

## Controller presence

`ControllerPresence` tells whether the player has a controller, so the game can hide its touch controls.

```haxe
import extension.bluetooth.ControllerPresence;

ControllerPresence.onChange.add(active -> touchControls.visible = !active);

FlxG.gamepads.deviceConnected.add(pad -> ControllerPresence.addSystem(Std.string(pad.id), pad.name));
FlxG.gamepads.deviceDisconnected.add(pad -> ControllerPresence.removeSystem(Std.string(pad.id)));
FlxG.signals.preUpdate.add(ControllerPresence.update);
```

Connected Bluetooth controllers count too (`includeBluetooth`), and a controller seen by both is counted once. Names in `ignoredNames`, like fingerprint readers and `gpio-keys` that some phones report as gamepads, never count. `disconnectGrace` (1.5 seconds) and `connectDelay` (0) stop the controls from flickering when a controller drops for a moment. `controllers()`, `count()` and `primaryType()` give the list and the type for button prompts.

## Keyboards and mice

Keyboards and mice are found, paired and connected like controllers, with their own events and lists.

```haxe
Bluetooth.onKeyboardFound.add(device -> showPopup(device.displayName));
Bluetooth.onKeyboardConnected.add(device -> showConnected(device));
Bluetooth.onMouseConnected.add(device -> FlxG.mouse.visible = true);
Bluetooth.onMouseDisconnected.add(device -> FlxG.mouse.visible = false);

for (device in Bluetooth.nearbyKeyboards())
	device.connect();
```

`keyboards()`, `connectedKeyboards()`, `nearbyKeyboards()`, `mice()`, `connectedMice()`, `nearbyMice()`, `inputDevices()` and `connectedInputDevices()` list them. `BluetoothDevice.isKeyboard`, `isMouse` and `isInput` tell them apart; a keyboard with a touchpad has `hasPointer` and counts as both.

### Pairing codes

Most keyboards ask for a code typed on them while pairing. `onPairingCode` gives it so the game can show it:

```haxe
Bluetooth.onPairingCode.add(pairing -> switch (pairing.method) {
	case DISPLAY, PIN: showMessage('Type ${pairing.code} on the keyboard and press Enter');
	case CONFIRM: showMessage('Pairing code: ${pairing.code}');
});
```

| Platform | Codes |
| --- | --- |
| Android | from the pairing request; the system dialog also shows |
| Windows | passkey, number comparison and PIN, through an authentication callback |
| macOS | passkey, number comparison and PIN, from the pairing delegate |
| Linux | passkey and PIN from `bluetoothctl` |
| iOS | system settings only |

Older keyboards that ask for a PIN get a random 6 digit one; other legacy devices get `0000`. Number comparison is accepted automatically, as pairing already was.

### Keyboard and mouse presence

`InputPresence` tells whether a physical keyboard or mouse is connected, to hide touch controls, show a cursor or switch button prompts.

```haxe
import extension.bluetooth.InputPresence;

InputPresence.start();
InputPresence.onKeyboardChange.add(present -> touchControls.visible = !present);
InputPresence.onMouseChange.add(present -> FlxG.mouse.visible = present);
```

On Android it follows the system input devices, which covers USB and Bluetooth keyboards and mice, and updates when one is plugged in or removed. On every platform connected Bluetooth keyboards and mice count too (`includeBluetooth`), and a device seen by both is counted once. Built in keyboards are left out (`externalOnly`), and so are virtual keyboards and phone buttons in `ignoredNames`. Other platforms can add devices with `addSystem()`, `removeSystem()` and `setSystem()`. `disconnectGrace` (1 second) and `connectDelay` (0) stop flickering. `keyboards()`, `mice()` and `devices()` list them, and `Bluetooth.systemInputDevices()` reads the Android list directly.

## Reconnecting and battery

```haxe
Bluetooth.setRemembered(savedAddresses);
Bluetooth.onRememberedChanged.add(addresses -> save(addresses));
Bluetooth.autoReconnect = true;

Bluetooth.batteryLowThreshold = 15;
Bluetooth.onBatteryLow.add(device -> showWarning(device.displayName, device.battery));

var battery:Int = Bluetooth.batteryOf(FlxG.gamepads.lastActive.name);
```

Controllers, keyboards and mice are remembered when they connect. With `autoReconnect`, a remembered one that shows up in a scan is connected again (at most once every 20 seconds). `controllerByName()` finds the connected Bluetooth controller that best matches a gamepad name, or the only connected one.

## Player slots

```haxe
ControllerSlots.enable(4);
ControllerSlots.onSlotChanged.add(change -> trace('player ${change.slot + 1}: ${change.address}'));
ControllerSlots.onFull.add(device -> showMessage(device.displayName + " has no free slot"));

var player1 = ControllerSlots.deviceAt(0);
ControllerSlots.swap(0, 1);
ControllerSlots.assign(address, 2);
```

Connected controllers take the first free slot. With `keepReserved` (on by default), a controller that disconnects keeps its slot, and gets it back when it reconnects. Unpairing a controller frees its slot.

## Connection stats

```haxe
Bluetooth.onUnstable.add(device -> showWarning(device.displayName + " keeps disconnecting"));
var stats = Bluetooth.statsOf(address);
trace(stats.connects, stats.disconnects, stats.connectedSeconds, stats.unstable);
var minutes = Bluetooth.batteryMinutesLeft(address);

Bluetooth.waitForController(30, device -> device != null ? startGame(device) : showHelp());
var closest = Bluetooth.nearest(true);
var headphones = Bluetooth.devicesOfKind(HEADPHONES);
```

A device is unstable after `unstableDisconnects` disconnects inside `unstableWindow` seconds (3 in 60 by default). `batteryMinutesLeft` estimates from the battery levels seen since the controller connected, and returns -1 until it has enough data.

`Bluetooth.simulate(event)` feeds a backend event by hand, which helps when testing menus without real devices.

## Bluetooth audio and latency

Bluetooth headphones and speakers play the sound late, which throws off rhythm games. The extension tracks where the game sound goes and how late it is:

```haxe
Bluetooth.onAudioRouteChanged.add(route -> {
	if (route.bluetooth)
		Options.audioOffset = Bluetooth.suggestedOffset();
});
Bluetooth.start();
```

- `audioRoute` has the device name and address, the codec when known, `measuredMs` (Android measures the real output latency) and `estimatedMs` (from the codec: SBC, AAC, aptX, aptX LL, aptX Adaptive, LDAC, LC3 for LE Audio).
- `suggestedOffset()` is 0 on the device's own speakers, and the calibrated, measured or estimated latency on Bluetooth.
- `setCalibration(address, ms)` keeps the offset the player calibrated for each device. Save `calibrations()` and give it back with `setCalibrations()`.
- `onAudioConnected`, `onAudioDisconnected`, `audioDevices()`, `connectedAudio()`, `activeAudio()`, `BluetoothDevice.isAudio` and `BluetoothDevice.latency`.

On desktop the route is the connected Bluetooth audio device and the latency is an estimate.

## Permissions

- Android: the manifest asks for `BLUETOOTH_SCAN` (marked `neverForLocation`) and `BLUETOOTH_CONNECT` on Android 12+, and `BLUETOOTH`, `BLUETOOTH_ADMIN` and `ACCESS_FINE_LOCATION` before that. Call `Bluetooth.requestPermission()` before scanning.
- macOS and iOS: add `NSBluetoothAlwaysUsageDescription` to the app's Info.plist.
- Linux: needs BlueZ with `bluetoothctl`.

## License

MIT
