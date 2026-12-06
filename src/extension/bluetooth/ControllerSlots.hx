package extension.bluetooth;

class ControllerSlots {
	public static final onSlotChanged:Signal<SlotChange> = new Signal();
	public static final onFull:Signal<BluetoothDevice> = new Signal();

	public static var size(default, null):Int = 4;
	public static var enabled(default, null):Bool = false;
	public static var keepReserved:Bool = true;
	public static var slots(default, null):Array<Null<String>> = [null, null, null, null];

	static var reserved:Map<String, Int> = new Map();

	public static function enable(slotCount:Int = 4):Void {
		resize(slotCount);
		if (enabled)
			return;
		enabled = true;
		Bluetooth.onControllerConnected.add(onConnected);
		Bluetooth.onControllerDisconnected.add(onDisconnected);
		Bluetooth.onUnpaired.add(onUnpaired);
		for (device in Bluetooth.connectedControllers())
			onConnected(device);
	}

	public static function disable():Void {
		if (!enabled)
			return;
		enabled = false;
		Bluetooth.onControllerConnected.remove(onConnected);
		Bluetooth.onControllerDisconnected.remove(onDisconnected);
		Bluetooth.onUnpaired.remove(onUnpaired);
	}

	public static function resize(slotCount:Int):Void {
		slotCount = slotCount < 1 ? 1 : slotCount;
		while (slots.length > slotCount) {
			final index:Int = slots.length - 1;
			if (slots[index] != null)
				set(index, null);
			slots.pop();
		}
		while (slots.length < slotCount)
			slots.push(null);
		size = slotCount;
		for (address => slot in reserved.copy())
			if (slot >= slotCount)
				reserved.remove(address);
	}

	public static function slotOf(address:String):Int
		return address == null ? -1 : slots.indexOf(address);

	public static function addressAt(slot:Int):Null<String>
		return slot >= 0 && slot < slots.length ? slots[slot] : null;

	public static function deviceAt(slot:Int):Null<BluetoothDevice> {
		final address:Null<String> = addressAt(slot);
		return address == null ? null : Bluetooth.get(address);
	}

	public static function freeSlot():Int {
		for (i in 0...slots.length)
			if (slots[i] == null && !isReservedSlot(i))
				return i;
		for (i in 0...slots.length)
			if (slots[i] == null)
				return i;
		return -1;
	}

	public static function count():Int {
		var total:Int = 0;
		for (address in slots)
			if (address != null)
				total++;
		return total;
	}

	public static function assign(address:String, slot:Int):Bool {
		if (address == null || slot < 0 || slot >= slots.length)
			return false;
		final current:Int = slotOf(address);
		if (current == slot)
			return true;
		final other:Null<String> = slots[slot];
		if (current >= 0)
			set(current, other);
		else if (other != null)
			reserved.remove(other);
		set(slot, address);
		return true;
	}

	public static function swap(a:Int, b:Int):Bool {
		if (a < 0 || b < 0 || a >= slots.length || b >= slots.length || a == b)
			return false;
		final first:Null<String> = slots[a];
		final second:Null<String> = slots[b];
		set(a, second);
		set(b, first);
		return true;
	}

	public static function release(slot:Int):Bool {
		if (slot < 0 || slot >= slots.length || slots[slot] == null)
			return false;
		final address:Null<String> = slots[slot];
		reserved.remove(address);
		set(slot, null);
		return true;
	}

	public static function clear():Void {
		for (i in 0...slots.length)
			if (slots[i] != null)
				set(i, null);
		reserved.clear();
	}

	public static function reservedSlotOf(address:String):Int {
		final slot:Null<Int> = reserved.get(address);
		return slot == null ? -1 : slot;
	}

	static function isReservedSlot(slot:Int):Bool {
		for (value in reserved)
			if (value == slot)
				return true;
		return false;
	}

	static function set(slot:Int, address:Null<String>):Void {
		final previous:Null<String> = slots[slot];
		if (previous == address)
			return;
		slots[slot] = address;
		if (address != null)
			reserved.set(address, slot);
		onSlotChanged.dispatch({
			slot: slot,
			address: address,
			previous: previous,
			device: address == null ? null : Bluetooth.get(address)
		});
	}

	static function onConnected(device:BluetoothDevice):Void {
		if (slotOf(device.address) >= 0)
			return;
		final wanted:Int = keepReserved ? reservedSlotOf(device.address) : -1;
		final slot:Int = wanted >= 0 && wanted < slots.length && slots[wanted] == null ? wanted : freeSlot();
		if (slot < 0) {
			onFull.dispatch(device);
			return;
		}
		set(slot, device.address);
	}

	static function onDisconnected(device:BluetoothDevice):Void {
		final slot:Int = slotOf(device.address);
		if (slot < 0)
			return;
		set(slot, null);
		if (keepReserved)
			reserved.set(device.address, slot);
		else
			reserved.remove(device.address);
	}

	static function onUnpaired(device:BluetoothDevice):Void {
		final slot:Int = slotOf(device.address);
		reserved.remove(device.address);
		if (slot >= 0)
			set(slot, null);
	}
}
