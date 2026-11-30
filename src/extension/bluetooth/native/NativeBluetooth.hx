package extension.bluetooth.native;

#if (cpp && !android)
@:buildXml('<include name="${haxelib:extension-bluetooth}/project/Build.xml" />')
@:include("hxbt/Bluetooth.h")
extern class NativeBluetooth {
	@:native("hxbt::state")
	static function state():Int;

	@:native("hxbt::requestEnable")
	static function requestEnable():Bool;

	@:native("hxbt::openSettings")
	static function openSettings():Bool;

	@:native("hxbt::startScan")
	static function startScan(seconds:Int):Bool;

	@:native("hxbt::stopScan")
	static function stopScan():Void;

	@:native("hxbt::isScanning")
	static function isScanning():Bool;

	@:native("hxbt::startWatching")
	static function startWatching(intervalMs:Int):Bool;

	@:native("hxbt::stopWatching")
	static function stopWatching():Void;

	@:native("hxbt::refresh")
	static function refresh():Void;

	@:native("hxbt::devices")
	static function devices():cpp.ConstCharStar;

	@:native("hxbt::pollEvents")
	static function pollEvents():cpp.ConstCharStar;

	@:native("hxbt::connect")
	static function connect(address:cpp.ConstCharStar):Bool;

	@:native("hxbt::disconnect")
	static function disconnect(address:cpp.ConstCharStar):Bool;

	@:native("hxbt::forget")
	static function forget(address:cpp.ConstCharStar):Bool;

	@:native("hxbt::isBusy")
	static function isBusy(address:cpp.ConstCharStar):Bool;

	@:native("hxbt::backendName")
	static function backendName():cpp.ConstCharStar;
}
#end
