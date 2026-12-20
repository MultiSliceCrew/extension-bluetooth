package extension.bluetooth;

enum abstract PairingMethod(String) from String to String {
	/**
	 * Type `code` on the keyboard and press Enter.
	 */
	var DISPLAY = "display";

	/**
	 * Check that the device shows the same `code`.
	 */
	var CONFIRM = "confirm";

	/**
	 * Type the PIN `code` on the keyboard and press Enter. Older keyboards ask for this.
	 */
	var PIN = "pin";
}

typedef PairingCode = {
	var address:String;
	var code:String;
	var method:PairingMethod;
	var device:Null<BluetoothDevice>;
}
