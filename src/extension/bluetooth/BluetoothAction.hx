package extension.bluetooth;

enum abstract BluetoothAction(String) from String to String {
	var CONNECT = "connect";
	var DISCONNECT = "disconnect";
	var FORGET = "forget";
}
