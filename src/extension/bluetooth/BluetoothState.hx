package extension.bluetooth;

enum abstract BluetoothState(Int) from Int to Int {
	var UNSUPPORTED = 0;
	var OFF = 1;
	var ON = 2;
	var UNAUTHORIZED = 3;

	public function toString():String {
		return switch (this) {
			case OFF: "off";
			case ON: "on";
			case UNAUTHORIZED: "unauthorized";
			default: "unsupported";
		}
	}
}
