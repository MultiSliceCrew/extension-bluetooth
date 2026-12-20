package extension.bluetooth;

import extension.bluetooth.native.Backend;
import haxe.Json;
import haxe.Timer;
import extension.bluetooth.InputPresence.InputDeviceInfo;

using StringTools;

class Bluetooth {
	public static final onDeviceFound:Signal<BluetoothDevice> = new Signal();
	public static final onDeviceUpdated:Signal<BluetoothDevice> = new Signal();
	public static final onConnected:Signal<BluetoothDevice> = new Signal();
	public static final onDisconnected:Signal<BluetoothDevice> = new Signal();
	public static final onPaired:Signal<BluetoothDevice> = new Signal();
	public static final onUnpaired:Signal<BluetoothDevice> = new Signal();
	public static final onControllerFound:Signal<BluetoothDevice> = new Signal();
	public static final onControllerConnected:Signal<BluetoothDevice> = new Signal();
	public static final onControllerDisconnected:Signal<BluetoothDevice> = new Signal();
	public static final onScanStarted:Signal<Bool> = new Signal();
	public static final onScanFinished:Signal<Bool> = new Signal();
	public static final onStateChange:Signal<BluetoothState> = new Signal();
	public static final onActionResult:Signal<ActionResult> = new Signal();
	public static final onBatteryLow:Signal<BluetoothDevice> = new Signal();
	public static final onBatteryChanged:Signal<BluetoothDevice> = new Signal();
	public static final onRememberedChanged:Signal<Array<String>> = new Signal();
	public static final onUnstable:Signal<BluetoothDevice> = new Signal();
	public static final onAudioConnected:Signal<BluetoothDevice> = new Signal();
	public static final onAudioDisconnected:Signal<BluetoothDevice> = new Signal();
	public static final onAudioRouteChanged:Signal<AudioRoute> = new Signal();
	public static final onCalibrationChanged:Signal<Map<String, Int>> = new Signal();
	public static final onKeyboardFound:Signal<BluetoothDevice> = new Signal();
	public static final onKeyboardConnected:Signal<BluetoothDevice> = new Signal();
	public static final onKeyboardDisconnected:Signal<BluetoothDevice> = new Signal();
	public static final onMouseFound:Signal<BluetoothDevice> = new Signal();
	public static final onMouseConnected:Signal<BluetoothDevice> = new Signal();
	public static final onMouseDisconnected:Signal<BluetoothDevice> = new Signal();

	/**
	 * Dispatched while pairing when the device asks for a code, usually a keyboard that needs a number typed on it.
	 * Show `code` to the player; `method` says what they should do with it.
	 */
	public static final onPairingCode:Signal<PairingCode> = new Signal();

	/**
	 * Dispatched when the keyboards and mice reported by the system input change, on Android.
	 */
	public static final onInputDevicesChanged:Signal<Array<InputDeviceInfo>> = new Signal();

	/**
	 * Where the game sound is playing right now. `bluetooth` is false when it plays on the device's own speakers or a cable.
	 */
	public static var audioRoute(default, null):AudioRoute = emptyRoute();

	static var nativeRoute:Bool = false;
	static var calibrated:Map<String, Int> = new Map();

	public static var unstableDisconnects:Int = 3;
	public static var unstableWindow:Float = 60;
	public static var now:Void->Float = Timer.stamp;

	static var stats:Map<String, DeviceStats> = new Map();
	static var waiting:Array<{callback:Null<BluetoothDevice>->Void, timer:Null<Timer>}> = [];

	public static var state(get, never):BluetoothState;
	public static var supported(get, never):Bool;
	public static var enabled(get, never):Bool;
	public static var scanning(get, never):Bool;
	public static var backend(get, never):String;
	public static var hasPermission(get, never):Bool;
	public static var listening(default, null):Bool = false;
	public static var lastState(default, null):BluetoothState = UNSUPPORTED;

	public static var pollInterval:Int = 100;

	/**
	 * Battery level, in percent, at which `onBatteryLow` is sent for a connected controller.
	 */
	public static var batteryLowThreshold:Int = 20;

	/**
	 * Connects remembered controllers again when they are found nearby.
	 */
	public static var autoReconnect:Bool = false;

	/**
	 * Remembers every controller that connects, so `autoReconnect` can bring it back.
	 */
	public static var rememberConnected:Bool = true;

	/**
	 * Addresses of the remembered controllers, most recent first. Save it and give it back with `setRemembered()`.
	 */
	public static var remembered(default, null):Array<String> = [];

	static var lastBattery:Map<String, Int> = new Map();
	static var batteryWarned:Map<String, Bool> = new Map();
	static var reconnecting:Map<String, Float> = new Map();

	static var known:Map<String, BluetoothDevice> = new Map();
	static var timer:Null<Timer> = null;
	static var autoScanTimer:Null<Timer> = null;

	public static function start(watchIntervalMs:Int = 3000):Bool {
		lastState = state;

		if (!listening) {
			listening = true;
			Backend.startWatching(watchIntervalMs);
			readNativeRoute();
			timer = new Timer(pollInterval);
			timer.run = poll;
		}

		return supported;
	}

	public static function stop():Void {
		if (!listening)
			return;

		listening = false;
		stopAutoScan();
		Backend.stopScan();
		Backend.stopWatching();

		if (timer != null) {
			timer.stop();
			timer = null;
		}
	}

	public static function startScan(seconds:Int = 12):Bool {
		if (!listening)
			start();
		return Backend.startScan(seconds);
	}

	public static function stopScan():Void
		Backend.stopScan();

	public static function startAutoScan(everySeconds:Int = 60, scanSeconds:Int = 10):Void {
		stopAutoScan();
		if (!listening)
			start();

		startScan(scanSeconds);
		autoScanTimer = new Timer(Std.int(Math.max(everySeconds, scanSeconds + 1) * 1000));
		autoScanTimer.run = function():Void {
			if (enabled && !scanning)
				startScan(scanSeconds);
		};
	}

	public static function stopAutoScan():Void {
		if (autoScanTimer != null) {
			autoScanTimer.stop();
			autoScanTimer = null;
		}
	}

	public static function refresh():Void
		Backend.refresh();

	public static function devices():Array<BluetoothDevice> {
		sync();
		final result:Array<BluetoothDevice> = [for (device in known) device];
		result.sort(compare);
		return result;
	}

	public static function controllers():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isController) device];

	public static function connectedControllers():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isController && device.connected) device];

	public static function nearbyControllers():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isController && device.nearby && !device.connected) device];

	public static function keyboards():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isKeyboard) device];

	public static function connectedKeyboards():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isKeyboard && device.connected) device];

	public static function nearbyKeyboards():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isKeyboard && device.nearby && !device.connected) device];

	public static function mice():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isMouse) device];

	public static function connectedMice():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isMouse && device.connected) device];

	public static function nearbyMice():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isMouse && device.nearby && !device.connected) device];

	/**
	 * Controllers, keyboards and mice.
	 */
	public static function inputDevices():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isInput) device];

	public static function connectedInputDevices():Array<BluetoothDevice>
		return [for (device in devices()) if (device.isInput && device.connected) device];

	/**
	 * Keyboards and mice the system input reports, Bluetooth or not. Only Android reports them; elsewhere it is empty.
	 */
	public static function systemInputDevices():Array<InputDeviceInfo> {
		var list:Array<Dynamic> = [];
		try {
			list = Json.parse(Backend.inputDevices());
		} catch (e:Dynamic) {
			return [];
		}
		return list == null ? [] : [for (data in list) InputPresence.parseInfo(data)];
	}

	public static function get(address:String):Null<BluetoothDevice>
		return known.get(address);

	/**
	 * Finds the connected controller whose name is closest to a gamepad name, such as the one reported by the input system.
	 */
	public static function controllerByName(name:String):Null<BluetoothDevice> {
		final connected:Array<BluetoothDevice> = connectedControllers();
		if (connected.length == 0)
			return null;
		if (name == null || name.length == 0)
			return connected.length == 1 ? connected[0] : null;
		final wanted:String = simplify(name);
		var best:Null<BluetoothDevice> = null;
		var bestScore:Int = 0;
		for (device in connected) {
			final score:Int = matchScore(wanted, simplify(device.displayName));
			if (score > bestScore) {
				best = device;
				bestScore = score;
			}
		}
		if (best == null && connected.length == 1)
			return connected[0];
		return best;
	}

	/**
	 * The battery of the connected controller matching a gamepad name, or `-1` when it is unknown.
	 */
	public static function batteryOf(name:String):Int {
		final device:Null<BluetoothDevice> = controllerByName(name);
		return device != null ? device.battery : -1;
	}

	public static function remember(address:String):Void {
		if (address == null || address.length == 0)
			return;
		remembered.remove(address);
		remembered.unshift(address);
		while (remembered.length > 8)
			remembered.pop();
		onRememberedChanged.dispatch(remembered.copy());
	}

	public static function unremember(address:String):Void {
		if (remembered.remove(address))
			onRememberedChanged.dispatch(remembered.copy());
	}

	public static function setRemembered(addresses:Array<String>):Void {
		remembered = addresses == null ? [] : [for (address in addresses) if (address != null && address.length > 0) address];
	}

	public static function isRemembered(address:String):Bool
		return remembered.contains(address);

	static function simplify(value:String):String
		return ~/[^a-z0-9]+/g.replace(value.toLowerCase(), " ").trim();

	static function matchScore(a:String, b:String):Int {
		if (a == b)
			return 1000;
		if (a.indexOf(b) != -1 || b.indexOf(a) != -1)
			return 500;
		var score:Int = 0;
		final words:Array<String> = b.split(" ");
		for (word in a.split(" "))
			if (word.length > 1 && words.contains(word))
				score += word.length;
		return score;
	}

	static function checkBattery(device:BluetoothDevice):Void {
		if (device.battery >= 0 && device.connected)
			statsOf(device.address).battery(now(), device.battery);
		if (!device.isInput || device.battery < 0)
			return;
		final previous:Null<Int> = lastBattery.get(device.address);
		if (previous != device.battery) {
			lastBattery.set(device.address, device.battery);
			onBatteryChanged.dispatch(device);
		}
		if (!device.connected)
			return;
		if (device.battery <= batteryLowThreshold) {
			if (!batteryWarned.exists(device.address)) {
				batteryWarned.set(device.address, true);
				onBatteryLow.dispatch(device);
			}
		} else if (device.battery > batteryLowThreshold + 5) {
			batteryWarned.remove(device.address);
		}
	}

	static function tryReconnect(device:BluetoothDevice):Void {
		if (!autoReconnect || !device.isInput || device.connected || device.busy || !remembered.contains(device.address))
			return;
		final now:Float = Timer.stamp();
		final last:Null<Float> = reconnecting.get(device.address);
		if (last != null && now - last < 20)
			return;
		reconnecting.set(device.address, now);
		connect(device.address);
	}

	public static function statsOf(address:String):DeviceStats {
		var result:Null<DeviceStats> = stats.get(address);
		if (result == null) {
			result = new DeviceStats(address);
			stats.set(address, result);
		}
		return result;
	}

	public static function batteryMinutesLeft(address:String):Float {
		final result:Null<DeviceStats> = stats.get(address);
		return result == null ? -1 : result.batteryMinutesLeft();
	}

	public static function nearest(?controllersOnly:Bool = false):Null<BluetoothDevice> {
		var best:Null<BluetoothDevice> = null;
		for (device in known) {
			if (!device.nearby || device.rssi == 0 || (controllersOnly && !device.isController))
				continue;
			if (best == null || device.rssi > best.rssi)
				best = device;
		}
		return best;
	}

	public static function devicesOfKind(kind:DeviceKind):Array<BluetoothDevice>
		return [for (device in devices()) if (device.kind == kind) device];

	public static function waitForController(timeoutSeconds:Float, callback:Null<BluetoothDevice>->Void):Void {
		if (callback == null)
			return;
		final connected:Array<BluetoothDevice> = connectedControllers();
		if (connected.length > 0) {
			callback(connected[0]);
			return;
		}
		final entry:{callback:Null<BluetoothDevice>->Void, timer:Null<Timer>} = {callback: callback, timer: null};
		waiting.push(entry);
		if (timeoutSeconds > 0) {
			entry.timer = Timer.delay(() -> {
				if (waiting.remove(entry))
					entry.callback(null);
			}, Std.int(timeoutSeconds * 1000));
		}
	}

	public static function simulate(event:Dynamic):Void
		handle(event);

	static function resolveWaiting(device:BluetoothDevice):Void {
		if (waiting.length == 0)
			return;
		final entries = waiting.copy();
		waiting = [];
		for (entry in entries) {
			if (entry.timer != null)
				entry.timer.stop();
			entry.callback(device);
		}
	}

	public static function connect(address:String):Bool
		return address != null && Backend.connect(address);

	public static function disconnect(address:String):Bool
		return address != null && Backend.disconnect(address);

	public static function forget(address:String):Bool
		return address != null && Backend.forget(address);

	public static function isBusy(address:String):Bool
		return address != null && Backend.isBusy(address);

	public static function openSettings():Bool
		return Backend.openSettings();

	public static function requestEnable():Bool
		return Backend.requestEnable();

	public static function requestPermission():Bool
		return Backend.requestPermission();

	public static function poll():Void {
		if (InputPresence.listening)
			InputPresence.update();
		final content:String = Backend.pollEvents();
		if (content == null || content.length == 0)
			return;

		var events:Array<Dynamic> = [];
		try {
			events = Json.parse(content);
		} catch (e:Dynamic) {
			return;
		}

		for (event in events)
			handle(event);
	}

	static function handle(event:Dynamic):Void {
		final type:String = Std.string(event.type);

		switch (type) {
			case "scanStarted":
				for (device in known)
					device.setNearby(false);
				onScanStarted.dispatch(true);
			case "scanFinished":
				onScanFinished.dispatch(true);
			case "state":
				lastState = Std.int(event.state);
				onStateChange.dispatch(lastState);
			case "audioRoute":
				nativeRoute = true;
				applyRoute(event.route);
			case "pairingCode":
				final address:String = Std.string(event.address);
				onPairingCode.dispatch({
					address: address,
					code: Std.string(event.code),
					method: Std.string(event.method),
					device: known.get(address)
				});
			case "inputDevices":
				final list:Array<Dynamic> = event.devices != null ? event.devices : [];
				final infos:Array<InputDeviceInfo> = [for (data in list) InputPresence.parseInfo(data)];
				InputPresence.setSystem(infos);
				onInputDevicesChanged.dispatch(infos);
			case "connect", "disconnect", "forget":
				final address:String = Std.string(event.address);
				onActionResult.dispatch({
					action: type,
					address: address,
					ok: event.ok == true,
					error: event.error != null ? Std.string(event.error) : "",
					device: known.get(address)
				});
			default:
				if (event.device == null)
					return;

				final device:BluetoothDevice = store(event.device);

				switch (type) {
					case "found":
						onDeviceFound.dispatch(device);
						if (device.isController && !device.connected && device.nearby) {
							onControllerFound.dispatch(device);
						}
						if (device.isKeyboard && !device.connected && device.nearby)
							onKeyboardFound.dispatch(device);
						if (device.isMouse && !device.connected && device.nearby)
							onMouseFound.dispatch(device);
						if (device.isInput && !device.connected && device.nearby)
							tryReconnect(device);
					case "updated":
						onDeviceUpdated.dispatch(device);
					case "connected":
						statsOf(device.address).connected(now());
						onConnected.dispatch(device);
						if (device.isAudio) {
							onAudioConnected.dispatch(device);
							deriveRoute();
						}
						if (device.isInput) {
							reconnecting.remove(device.address);
							if (rememberConnected)
								remember(device.address);
						}
						if (device.isController) {
							onControllerConnected.dispatch(device);
							resolveWaiting(device);
						}
						if (device.isKeyboard)
							onKeyboardConnected.dispatch(device);
						if (device.isMouse)
							onMouseConnected.dispatch(device);
					case "disconnected":
						final deviceStats:DeviceStats = statsOf(device.address);
						final wasUnstable:Bool = deviceStats.unstable;
						deviceStats.disconnected(now());
						onDisconnected.dispatch(device);
						if (device.isAudio) {
							onAudioDisconnected.dispatch(device);
							deriveRoute();
						}
						if (!wasUnstable && deviceStats.unstable)
							onUnstable.dispatch(device);
						if (device.isInput)
							batteryWarned.remove(device.address);
						if (device.isController)
							onControllerDisconnected.dispatch(device);
						if (device.isKeyboard)
							onKeyboardDisconnected.dispatch(device);
						if (device.isMouse)
							onMouseDisconnected.dispatch(device);
					case "paired":
						onPaired.dispatch(device);
					case "unpaired":
						onUnpaired.dispatch(device);
						unremember(device.address);
				}
				checkBattery(device);
		}
	}

	public static function audioDevices():Array<BluetoothDevice>
		return devices().filter(device -> device.isAudio);

	public static function connectedAudio():Array<BluetoothDevice>
		return devices().filter(device -> device.isAudio && device.connected);

	/**
	 * The Bluetooth audio device the game sound goes to, or null when it doesn't use Bluetooth.
	 */
	public static function activeAudio():Null<BluetoothDevice>
		return audioRoute.bluetooth ? audioRoute.device : null;

	/**
	 * How late the sound is heard on a device, in milliseconds: the calibrated value if there is one, else the measured or estimated one.
	 */
	public static function latencyOf(device:BluetoothDevice):Int {
		if (device == null)
			return 0;
		if (calibrated.exists(device.address))
			return calibrated.get(device.address);
		if (audioRoute.bluetooth && audioRoute.address == device.address)
			return routeLatency(audioRoute);
		return AudioLatency.estimateDevice(device);
	}

	/**
	 * Audio offset, in milliseconds, to suggest for the current route. It is 0 when the sound doesn't go through Bluetooth.
	 */
	public static function suggestedOffset():Int {
		if (!audioRoute.bluetooth)
			return 0;
		if (audioRoute.address != "" && calibrated.exists(audioRoute.address))
			return calibrated.get(audioRoute.address);
		return routeLatency(audioRoute);
	}

	/**
	 * Saves the offset the player calibrated for a Bluetooth audio device, so it comes back every time that device plays the sound.
	 */
	public static function setCalibration(address:String, ms:Int):Void {
		if (address == null || address == "")
			return;
		calibrated.set(address, ms);
		onCalibrationChanged.dispatch(calibrations());
	}

	public static function clearCalibration(address:String):Void {
		if (calibrated.remove(address))
			onCalibrationChanged.dispatch(calibrations());
	}

	/**
	 * Calibrated offsets by device address. Save it and give it back with `setCalibrations()`.
	 */
	public static function calibrations():Map<String, Int>
		return calibrated.copy();

	public static function setCalibrations(values:Map<String, Int>):Void
		calibrated = values != null ? values.copy() : new Map();

	public static function calibrationOf(address:String):Null<Int>
		return calibrated.get(address);

	static function routeLatency(route:AudioRoute):Int {
		if (!route.bluetooth)
			return 0;
		return route.measuredMs > 0 ? route.measuredMs : route.estimatedMs;
	}

	static function emptyRoute():AudioRoute
		return {
			bluetooth: false,
			address: "",
			name: "",
			codec: UNKNOWN,
			leAudio: false,
			measuredMs: -1,
			estimatedMs: 0,
			device: null
		};

	static function readNativeRoute():Void {
		final content:String = Backend.audioRoute();
		if (content == null || content.length == 0)
			return;
		try {
			nativeRoute = true;
			applyRoute(Json.parse(content));
		} catch (e:Dynamic) {}
	}

	static function applyRoute(data:Dynamic):Void {
		if (data == null) {
			setRoute(emptyRoute());
			return;
		}
		final route:AudioRoute = emptyRoute();
		route.bluetooth = data.bluetooth == true;
		if (route.bluetooth) {
			route.address = data.address != null ? Std.string(data.address) : "";
			route.name = data.name != null ? Std.string(data.name) : "";
			route.leAudio = data.leAudio == true;
			route.measuredMs = data.measuredMs != null ? Std.int(data.measuredMs) : -1;
			route.device = route.address != "" ? known.get(route.address) : null;
			if (route.device == null && route.name != "")
				route.device = audioByName(route.name);
			if (route.device != null && route.address == "")
				route.address = route.device.address;
			var codec:AudioCodec = data.codec != null ? AudioLatency.codecFromString(Std.string(data.codec)) : UNKNOWN;
			if (codec == UNKNOWN && route.leAudio)
				codec = LC3;
			if (codec == UNKNOWN)
				codec = AudioLatency.codecFromName(route.name);
			route.codec = codec;
			route.estimatedMs = AudioLatency.estimate(codec, route.device != null ? route.device.kind : null);
		}
		setRoute(route);
	}

	static function audioByName(name:String):Null<BluetoothDevice> {
		final wanted:String = simplify(name);
		for (device in known)
			if (device.isAudio && device.connected && simplify(device.name) == wanted)
				return device;
		return null;
	}

	static function deriveRoute():Void {
		if (nativeRoute) {
			readNativeRoute();
			return;
		}
		var best:Null<BluetoothDevice> = null;
		for (device in known)
			if (device.isAudio && device.connected && (best == null || (best.kind == SPEAKER && device.kind != SPEAKER)))
				best = device;
		if (best == null) {
			setRoute(emptyRoute());
			return;
		}
		final codec:AudioCodec = AudioLatency.codecFromName(best.name);
		setRoute({
			bluetooth: true,
			address: best.address,
			name: best.displayName,
			codec: codec,
			leAudio: false,
			measuredMs: -1,
			estimatedMs: AudioLatency.estimate(codec, best.kind),
			device: best
		});
	}

	static function setRoute(route:AudioRoute):Void {
		final previous:AudioRoute = audioRoute;
		audioRoute = route;
		if (previous.bluetooth != route.bluetooth
			|| previous.address != route.address
			|| previous.name != route.name
			|| previous.codec != route.codec
			|| previous.measuredMs != route.measuredMs)
			onAudioRouteChanged.dispatch(route);
	}

	static function store(data:Dynamic):BluetoothDevice {
		final address:String = Std.string(data.address);
		var device:Null<BluetoothDevice> = known.get(address);
		if (device == null) {
			device = new BluetoothDevice(address);
			known.set(address, device);
		}
		device.update(data);
		return device;
	}

	static function sync():Void {
		var list:Array<Dynamic> = [];
		try {
			list = Json.parse(Backend.devices());
		} catch (e:Dynamic) {
			return;
		}

		if (list == null)
			return;

		for (data in list)
			store(data);
	}

	static function compare(a:BluetoothDevice, b:BluetoothDevice):Int {
		if (a.connected != b.connected)
			return a.connected ? -1 : 1;
		if (a.isController != b.isController)
			return a.isController ? -1 : 1;
		if (a.isInput != b.isInput)
			return a.isInput ? -1 : 1;
		if (a.paired != b.paired)
			return a.paired ? -1 : 1;
		if (a.rssi != b.rssi)
			return b.rssi - a.rssi;
		return Reflect.compare(a.displayName.toLowerCase(), b.displayName.toLowerCase());
	}

	static function get_state():BluetoothState
		return Backend.state();

	static function get_supported():Bool
		return state != UNSUPPORTED;

	static function get_enabled():Bool
		return state == ON;

	static function get_scanning():Bool
		return Backend.isScanning();

	static function get_backend():String
		return Backend.name();

	static function get_hasPermission():Bool
		return Backend.hasPermission();
}
