package extension.bluetooth;

typedef PresentController = {
	var id:String;
	var name:String;
	var type:ControllerType;
	var bluetooth:Bool;
}

/**
 * Tells whether the player has a real controller connected, from the gamepads the input system reports
 * and the connected Bluetooth controllers. Sensors and buttons that some phones report as gamepads are ignored,
 * and short drops wait `disconnectGrace` seconds, so touch controls do not flicker in and out.
 */
class ControllerPresence {
	public static final onChange:Signal<Bool> = new Signal();
	public static final onAdded:Signal<PresentController> = new Signal();
	public static final onRemoved:Signal<PresentController> = new Signal();

	/**
	 * Whether a controller is connected right now, after the grace periods.
	 */
	public static var active(default, null):Bool = false;

	/**
	 * Seconds a controller must stay connected before `active` turns on.
	 */
	public static var connectDelay:Float = 0;

	/**
	 * Seconds to wait after the last controller leaves before `active` turns off.
	 */
	public static var disconnectGrace:Float = 1.5;

	/**
	 * Count connected Bluetooth controllers too, even before the input system reports them.
	 */
	public static var includeBluetooth:Bool = true;

	/**
	 * Lower-case parts of device names that are never controllers.
	 */
	public static final ignoredNames:Array<String> = [
		"uinput-fpc", "uinput-goodix", "uinput-silead", "fingerprint", "gpio-keys", "gpio_keys", "touchscreen", "touch_dev", "sec_touch",
		"accelerometer", "gyroscope", "sensorhub", "headset button", "hdmi", "power button", "pwrkey", "qpnp_pon", "volume key", "lid switch",
		"stylus", "ir remote", "mtk-kpd", "hall sensor", "hall_sensor", "uinput-nav"
	];

	static final system:Map<String, PresentController> = [];
	static var pendingSince:Float = -1;
	static var emptySince:Float = -1;
	static var listening:Bool = false;

	/**
	 * Whether a name looks like a real controller and not a phone sensor or button.
	 */
	public static function isRealController(name:Null<String>):Bool {
		if (name == null)
			return true;
		final lower:String = StringTools.trim(name).toLowerCase();
		if (lower.length == 0)
			return true;
		for (part in ignoredNames)
			if (lower.indexOf(part) >= 0)
				return false;
		return true;
	}

	/**
	 * Adds a gamepad reported by the input system. Returns false when it was ignored.
	 */
	public static function addSystem(id:String, name:String):Bool {
		if (!isRealController(name)) {
			removeSystem(id);
			return false;
		}
		final existing:Null<PresentController> = system.get(id);
		if (existing != null && existing.name == name)
			return true;
		final entry:PresentController = {
			id: id,
			name: name,
			type: typeOf(name),
			bluetooth: false
		};
		system.set(id, entry);
		onAdded.dispatch(entry);
		update();
		return true;
	}

	public static function removeSystem(id:String):Void {
		final existing:Null<PresentController> = system.get(id);
		if (existing == null)
			return;
		system.remove(id);
		onRemoved.dispatch(existing);
		update();
	}

	/**
	 * Replaces the system gamepads with `gamepads`, as id and name pairs.
	 */
	public static function setSystem(gamepads:Array<{id:String, name:String}>):Void {
		final seen:Array<String> = [];
		for (pad in gamepads) {
			if (addSystem(pad.id, pad.name))
				seen.push(pad.id);
		}
		for (id in [for (key in system.keys()) key])
			if (!seen.contains(id))
				removeSystem(id);
		update();
	}

	public static function clear():Void {
		for (id in [for (key in system.keys()) key])
			removeSystem(id);
		pendingSince = -1;
		emptySince = -1;
		setActive(false);
	}

	/**
	 * Every connected controller, system gamepads first.
	 */
	public static function controllers():Array<PresentController> {
		final result:Array<PresentController> = [for (entry in system) entry];
		result.sort((a, b) -> Reflect.compare(a.id, b.id));
		if (includeBluetooth) {
			for (device in Bluetooth.connectedControllers()) {
				if (!isRealController(device.name))
					continue;
				var duplicate:Bool = false;
				for (entry in result)
					if (namesMatch(entry.name, device.name)) {
						entry.bluetooth = true;
						duplicate = true;
					}
				if (!duplicate)
					result.push({
						id: device.address,
						name: device.displayName,
						type: device.controller,
						bluetooth: true
					});
			}
		}
		return result;
	}

	public static function count():Int
		return controllers().length;

	/**
	 * The controller type of the first connected controller, for button prompts. `NONE` when there is none.
	 */
	public static function primaryType():ControllerType {
		final list = controllers();
		return list.length == 0 ? NONE : list[0].type;
	}

	public static function typeOf(name:String):ControllerType {
		final type:ControllerType = DeviceClassifier.controllerOf(name);
		return type == NONE ? GENERIC : type;
	}

	/**
	 * Checks the controllers and applies the grace periods. Call it once a frame, or after a change.
	 */
	public static function update():Void {
		listen();
		final time:Float = Bluetooth.now();
		final present:Bool = count() > 0;
		if (present) {
			emptySince = -1;
			if (!active) {
				if (pendingSince < 0)
					pendingSince = time;
				if (time - pendingSince >= connectDelay)
					setActive(true);
			}
		} else {
			pendingSince = -1;
			if (active) {
				if (emptySince < 0)
					emptySince = time;
				if (time - emptySince >= disconnectGrace)
					setActive(false);
			}
		}
	}

	static function setActive(value:Bool):Void {
		if (active == value)
			return;
		active = value;
		if (!value)
			emptySince = -1;
		onChange.dispatch(value);
	}

	static function listen():Void {
		if (listening)
			return;
		listening = true;
		Bluetooth.onControllerConnected.add(_ -> update());
		Bluetooth.onControllerDisconnected.add(_ -> update());
	}

	static function namesMatch(a:String, b:String):Bool {
		final x:String = simplify(a);
		final y:String = simplify(b);
		return x.length > 0 && y.length > 0 && (x.indexOf(y) >= 0 || y.indexOf(x) >= 0);
	}

	static function simplify(name:String):String {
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
