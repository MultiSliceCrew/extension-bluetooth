package extension.bluetooth;

class BluetoothDevice {
	public var address(default, null):String;
	public var name(default, null):String = "";
	public var icon(default, null):String = "";
	public var vendor(default, null):String = "";
	public var deviceClass(default, null):Int = 0;
	public var rssi(default, null):Int = 0;
	public var battery(default, null):Int = -1;
	public var paired(default, null):Bool = false;
	public var connected(default, null):Bool = false;
	public var nearby(default, null):Bool = false;
	public var kind(default, null):DeviceKind = OTHER;
	public var controller(default, null):ControllerType = NONE;

	public var isController(get, never):Bool;

	/**
	 * A keyboard, including keyboards with a touchpad.
	 */
	public var isKeyboard(get, never):Bool;

	/**
	 * A mouse, trackpad or trackball, or a keyboard with one built in.
	 */
	public var isMouse(get, never):Bool;

	/**
	 * A controller, keyboard or mouse.
	 */
	public var isInput(get, never):Bool;

	/**
	 * Whether a keyboard also moves a pointer, like keyboards with a touchpad.
	 */
	public var hasPointer(default, null):Bool = false;
	public var busy(get, never):Bool;
	public var displayName(get, never):String;
	public var signal(get, never):Float;
	public var batteryLow(get, never):Bool;
	public var remembered(get, never):Bool;
	public var isAudio(get, never):Bool;
	public var latency(get, never):Int;

	public function new(address:String) {
		this.address = address;
	}

	public function connect():Bool
		return Bluetooth.connect(address);

	public function disconnect():Bool
		return Bluetooth.disconnect(address);

	public function forget():Bool
		return Bluetooth.forget(address);

	@:allow(extension.bluetooth.Bluetooth)
	function update(data:Dynamic):Void {
		if (data.name != null && data.name != "")
			name = data.name;
		if (data.icon != null && data.icon != "")
			icon = data.icon;
		if (data.vendor != null && data.vendor != "")
			vendor = data.vendor;
		if (data.deviceClass != null && data.deviceClass != 0)
			deviceClass = Std.int(data.deviceClass);
		if (data.rssi != null && data.rssi != 0)
			rssi = Std.int(data.rssi);
		if (data.battery != null)
			battery = Std.int(data.battery);
		paired = data.paired == true;
		connected = data.connected == true;
		if (data.nearby == true)
			nearby = true;

		kind = DeviceClassifier.kindOf(deviceClass, icon, name);
		controller = kind == GAMEPAD ? DeviceClassifier.controllerOf(name, vendor) : NONE;
		hasPointer = kind == KEYBOARD && DeviceClassifier.hasPointer(deviceClass, name);
	}

	@:allow(extension.bluetooth.Bluetooth)
	function setNearby(value:Bool):Void
		nearby = value;

	public function toString():String
		return 'BluetoothDevice($displayName, $address, $kind, paired=$paired, connected=$connected)';

	private function get_isController():Bool
		return kind == GAMEPAD;

	function get_isKeyboard():Bool
		return kind == KEYBOARD;

	function get_isMouse():Bool
		return kind == MOUSE || hasPointer;

	function get_isInput():Bool
		return kind == GAMEPAD || kind == KEYBOARD || kind == MOUSE;

	private function get_busy():Bool
		return Bluetooth.isBusy(address);

	private function get_displayName():String
		return name != null && name.length > 0 ? name : address;

	private function get_signal():Float {
		if (rssi == 0)
			return 0;
		return Math.max(0, Math.min(1, (rssi + 100) / 60));
	}

	function get_batteryLow():Bool
		return battery >= 0 && battery <= Bluetooth.batteryLowThreshold;

	function get_remembered():Bool
		return Bluetooth.isRemembered(address);

	function get_isAudio():Bool
		return kind == HEADPHONES || kind == HEADSET || kind == SPEAKER;

	function get_latency():Int
		return Bluetooth.latencyOf(this);
}
