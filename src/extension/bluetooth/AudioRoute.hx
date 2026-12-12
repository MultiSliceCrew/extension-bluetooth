package extension.bluetooth;

typedef AudioRoute = {
	var bluetooth:Bool;
	var address:String;
	var name:String;
	var codec:AudioCodec;
	var leAudio:Bool;
	var measuredMs:Int;
	var estimatedMs:Int;
	var device:Null<BluetoothDevice>;
}
