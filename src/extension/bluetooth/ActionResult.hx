package extension.bluetooth;

typedef ActionResult = {
	var action:BluetoothAction;
	var address:String;
	var ok:Bool;
	var error:String;
	var device:Null<BluetoothDevice>;
}
