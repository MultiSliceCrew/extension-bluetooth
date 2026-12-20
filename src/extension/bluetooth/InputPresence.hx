package extension.bluetooth;

typedef InputDeviceInfo = {
	var id:String;
	var name:String;
	var keyboard:Bool;
	var mouse:Bool;
	var external:Bool;
	var bluetooth:Bool;
}

/**
 * Tells whether a physical keyboard or mouse is connected, so the game can hide its touch controls,
 * show a cursor or switch its button prompts. On Android it follows the system input devices, which
 * covers USB and Bluetooth; on every platform it also counts connected Bluetooth keyboards and mice,
 * and other sources can be added with `addSystem`.
 */
class InputPresence {
	public static final onKeyboardChange:Signal<Bool> = new Signal();
	public static final onMouseChange:Signal<Bool> = new Signal();
	public static final onAdded:Signal<InputDeviceInfo> = new Signal();
	public static final onRemoved:Signal<InputDeviceInfo> = new Signal();

	public static var keyboard(default, null):Bool = false;
	public static var mouse(default, null):Bool = false;

	/**
	 * Seconds a keyboard or mouse must stay connected before it counts.
	 */
	public static var connectDelay:Float = 0;

	/**
	 * Seconds to wait after the last one leaves before it stops counting, so short drops don't flicker.
	 */
	public static var disconnectGrace:Float = 1;

	public static var includeBluetooth:Bool = true;

	/**
	 * Only count keyboards and mice the system marks as external, leaving out built in ones like a laptop keyboard.
	 */
	public static var externalOnly:Bool = true;

	public static final ignoredNames:Array<String> = [
		"virtual", "gpio-keys", "gpio_keys", "qpnp_pon", "power button", "pwrkey", "sec_touchkey", "touchkey", "volume", "headset", "hall sensor",
		"hall_sensor", "fingerprint", "uinput-", "lid switch", "sensorhub", "pmic", "mtk-kpd", "ir remote", "hdmi", "stylus", "touchscreen", "touch_dev"
	];

	public static var listening(default, null):Bool = false;

	static final system:Map<String, InputDeviceInfo> = [];
	static final keyboardTimer:PresenceTimer = new PresenceTimer();
	static final mouseTimer:PresenceTimer = new PresenceTimer();

	/**
	 * Starts following keyboards and mice. `Bluetooth.start()` keeps it updated afterwards.
	 */
	public static function start():Void {
		if (!listening) {
			listening = true;
			Bluetooth.onKeyboardConnected.add(_ -> update());
			Bluetooth.onKeyboardDisconnected.add(_ -> update());
			Bluetooth.onMouseConnected.add(_ -> update());
			Bluetooth.onMouseDisconnected.add(_ -> update());
		}
		setSystem(Bluetooth.systemInputDevices());
	}

	public static function isRealDevice(name:Null<String>):Bool {
		if (name == null)
			return true;
		final lower:String = StringTools.trim(name).toLowerCase();
		for (part in ignoredNames)
			if (lower.indexOf(part) >= 0)
				return false;
		return true;
	}

	/**
	 * Adds or updates a keyboard or mouse from another source, like the game's own input events.
	 */
	public static function addSystem(info:InputDeviceInfo):Bool {
		if (info == null || info.id == null || (!info.keyboard && !info.mouse) || !isRealDevice(info.name) || (externalOnly && !info.external)) {
			if (info != null && info.id != null)
				removeSystem(info.id);
			return false;
		}
		final existing:Null<InputDeviceInfo> = system.get(info.id);
		if (existing != null && existing.name == info.name && existing.keyboard == info.keyboard && existing.mouse == info.mouse)
			return true;
		system.set(info.id, info);
		onAdded.dispatch(info);
		update();
		return true;
	}

	public static function removeSystem(id:String):Void {
		final existing:Null<InputDeviceInfo> = system.get(id);
		if (existing == null)
			return;
		system.remove(id);
		onRemoved.dispatch(existing);
		update();
	}

	/**
	 * Replaces every system keyboard and mouse with the given list.
	 */
	public static function setSystem(list:Array<InputDeviceInfo>):Void {
		final seen:Array<String> = [];
		for (info in list)
			if (addSystem(info))
				seen.push(info.id);
		for (id in [for (key in system.keys()) key])
			if (!seen.contains(id))
				removeSystem(id);
		update();
	}

	public static function clear():Void {
		for (id in [for (key in system.keys()) key])
			removeSystem(id);
		keyboardTimer.reset();
		mouseTimer.reset();
		setKeyboard(false);
		setMouse(false);
	}

	/**
	 * Every keyboard and mouse that counts right now. Bluetooth devices also seen by the system are listed once.
	 */
	public static function devices():Array<InputDeviceInfo> {
		final result:Array<InputDeviceInfo> = [for (info in system) info];
		result.sort((a, b) -> Reflect.compare(a.id, b.id));
		if (!includeBluetooth)
			return result;
		for (device in Bluetooth.connectedInputDevices()) {
			if ((!device.isKeyboard && !device.isMouse) || !isRealDevice(device.name))
				continue;
			var duplicate:Bool = false;
			for (info in result)
				if (namesMatch(info.name, device.name)) {
					info.bluetooth = true;
					duplicate = true;
				}
			if (!duplicate)
				result.push({
					id: device.address,
					name: device.displayName,
					keyboard: device.isKeyboard,
					mouse: device.isMouse,
					external: true,
					bluetooth: true
				});
		}
		return result;
	}

	public static function keyboards():Array<InputDeviceInfo>
		return [for (info in devices()) if (info.keyboard) info];

	public static function mice():Array<InputDeviceInfo>
		return [for (info in devices()) if (info.mouse) info];

	/**
	 * Checks the devices again and applies `connectDelay` and `disconnectGrace`.
	 */
	public static function update():Void {
		final time:Float = Bluetooth.now();
		var hasKeyboard:Bool = false;
		var hasMouse:Bool = false;
		for (info in devices()) {
			if (info.keyboard)
				hasKeyboard = true;
			if (info.mouse)
				hasMouse = true;
		}
		switch (keyboardTimer.step(hasKeyboard, keyboard, time, connectDelay, disconnectGrace)) {
			case 1: setKeyboard(true);
			case -1: setKeyboard(false);
			default:
		}
		switch (mouseTimer.step(hasMouse, mouse, time, connectDelay, disconnectGrace)) {
			case 1: setMouse(true);
			case -1: setMouse(false);
			default:
		}
	}

	@:allow(extension.bluetooth.Bluetooth)
	static function parseInfo(data:Dynamic):InputDeviceInfo {
		return {
			id: Std.string(data.id),
			name: data.name != null ? Std.string(data.name) : "",
			keyboard: data.keyboard == true,
			mouse: data.mouse == true,
			external: data.external != false,
			bluetooth: data.bluetooth == true
		};
	}

	static function setKeyboard(value:Bool):Void {
		if (keyboard == value)
			return;
		keyboard = value;
		onKeyboardChange.dispatch(value);
	}

	static function setMouse(value:Bool):Void {
		if (mouse == value)
			return;
		mouse = value;
		onMouseChange.dispatch(value);
	}

	static function namesMatch(a:String, b:String):Bool {
		final x:String = simplify(a);
		final y:String = simplify(b);
		return x.length > 0 && y.length > 0 && (x.indexOf(y) >= 0 || y.indexOf(x) >= 0);
	}

	static function simplify(name:String):String {
		if (name == null)
			return "";
		final lower:String = name.toLowerCase();
		final buffer:StringBuf = new StringBuf();
		for (i in 0...lower.length) {
			final c:Int = StringTools.fastCodeAt(lower, i);
			if ((c >= "a".code && c <= "z".code) || (c >= "0".code && c <= "9".code))
				buffer.addChar(c);
		}
		return buffer.toString();
	}
}

private class PresenceTimer {
	var pendingSince:Float = -1;
	var emptySince:Float = -1;

	public function new() {}

	public function reset():Void {
		pendingSince = -1;
		emptySince = -1;
	}

	public function step(present:Bool, active:Bool, time:Float, delay:Float, grace:Float):Int {
		if (present) {
			emptySince = -1;
			if (active)
				return 0;
			if (pendingSince < 0)
				pendingSince = time;
			if (time - pendingSince >= delay) {
				pendingSince = -1;
				return 1;
			}
			return 0;
		}
		pendingSince = -1;
		if (!active)
			return 0;
		if (emptySince < 0)
			emptySince = time;
		if (time - emptySince >= grace) {
			emptySince = -1;
			return -1;
		}
		return 0;
	}
}
