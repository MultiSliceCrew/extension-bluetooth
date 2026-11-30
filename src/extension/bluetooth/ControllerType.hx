package extension.bluetooth;

enum abstract ControllerType(String) from String to String {
	var NONE = "none";
	var XBOX = "xbox";
	var PLAYSTATION = "playstation";
	var NINTENDO = "nintendo";
	var EIGHT_BITDO = "8bitdo";
	var STEAM = "steam";
	var GENERIC = "generic";
}
