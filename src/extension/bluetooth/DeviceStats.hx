package extension.bluetooth;

class DeviceStats {
	public var address(default, null):String;
	public var connects(default, null):Int = 0;
	public var disconnects(default, null):Int = 0;
	public var lastConnected(default, null):Float = -1;
	public var lastDisconnected(default, null):Float = -1;
	public var connectedSeconds(get, never):Float;
	public var unstable(get, never):Bool;
	public var recentDisconnects(get, never):Int;

	var totalSeconds:Float = 0;
	var drops:Array<Float> = [];
	var batterySamples:Array<{time:Float, level:Int}> = [];

	public function new(address:String) {
		this.address = address;
	}

	public function batteryMinutesLeft():Float {
		if (batterySamples.length < 2)
			return -1;
		final first = batterySamples[0];
		final last = batterySamples[batterySamples.length - 1];
		final used:Float = first.level - last.level;
		final minutes:Float = (last.time - first.time) / 60;
		if (used <= 0 || minutes <= 0)
			return -1;
		return last.level / (used / minutes);
	}

	public function toString():String
		return 'DeviceStats($address, connects=$connects, disconnects=$disconnects, connected=${Math.round(connectedSeconds)}s)';

	@:allow(extension.bluetooth.Bluetooth)
	function connected(now:Float):Void {
		if (lastConnected >= 0 && lastDisconnected < lastConnected)
			return;
		connects++;
		lastConnected = now;
	}

	@:allow(extension.bluetooth.Bluetooth)
	function disconnected(now:Float):Void {
		if (lastConnected < 0 || lastDisconnected >= lastConnected)
			return;
		disconnects++;
		totalSeconds += now - lastConnected;
		lastDisconnected = now;
		drops.push(now);
		prune(now);
		batterySamples = [];
	}

	@:allow(extension.bluetooth.Bluetooth)
	function battery(now:Float, level:Int):Void {
		if (level < 0)
			return;
		final last = batterySamples.length > 0 ? batterySamples[batterySamples.length - 1] : null;
		if (last != null && level > last.level)
			batterySamples = [];
		if (last == null || last.level != level)
			batterySamples.push({time: now, level: level});
		if (batterySamples.length > 32)
			batterySamples.shift();
	}

	function prune(now:Float):Void {
		while (drops.length > 0 && now - drops[0] > Bluetooth.unstableWindow)
			drops.shift();
	}

	function get_connectedSeconds():Float {
		if (lastConnected >= 0 && lastDisconnected < lastConnected)
			return totalSeconds + (Bluetooth.now() - lastConnected);
		return totalSeconds;
	}

	function get_recentDisconnects():Int {
		prune(Bluetooth.now());
		return drops.length;
	}

	function get_unstable():Bool
		return recentDisconnects >= Bluetooth.unstableDisconnects;
}
