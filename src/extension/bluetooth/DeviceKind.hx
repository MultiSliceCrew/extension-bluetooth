package extension.bluetooth;

enum abstract DeviceKind(String) from String to String {
	var GAMEPAD = "gamepad";
	var KEYBOARD = "keyboard";
	var MOUSE = "mouse";
	var HEADPHONES = "headphones";
	var HEADSET = "headset";
	var SPEAKER = "speaker";
	var PHONE = "phone";
	var COMPUTER = "computer";
	var WATCH = "watch";
	var TV = "tv";
	var OTHER = "other";
}
