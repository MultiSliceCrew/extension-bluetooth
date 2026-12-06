package extension.bluetooth;

typedef SlotChange = {
	var slot:Int;
	var address:Null<String>;
	var previous:Null<String>;
	var device:Null<BluetoothDevice>;
}
