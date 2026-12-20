package extension.bluetooth.native;

#if android
import lime.system.JNI;
#end

class Backend {
	#if android
	static inline final CLASS:String = "extension/bluetooth/BluetoothBridge";
	static var methods:Map<String, Dynamic> = new Map();

	static function call(name:String, signature:String, args:Array<Dynamic>, fallback:Dynamic):Dynamic {
		final key:String = name + signature;
		var method:Dynamic = methods.get(key);
		if (method == null) {
			try {
				method = JNI.createStaticMethod(CLASS, name, signature);
			} catch (e:Dynamic) {
				method = null;
			}
			if (method == null)
				return fallback;
			methods.set(key, method);
		}

		try {
			final result:Dynamic = Reflect.callMethod(null, method, args);
			return result != null ? result : fallback;
		} catch (e:Dynamic) {
			return fallback;
		}
	}
	#end

	public static function state():Int {
		#if android
		return call("state", "()I", [], 0);
		#elseif cpp
		return NativeBluetooth.state();
		#else
		return 0;
		#end
	}

	public static function requestEnable():Bool {
		#if android
		return call("requestEnable", "()Z", [], false);
		#elseif cpp
		return NativeBluetooth.requestEnable();
		#else
		return false;
		#end
	}

	public static function openSettings():Bool {
		#if android
		return call("openSettings", "()Z", [], false);
		#elseif cpp
		return NativeBluetooth.openSettings();
		#else
		return false;
		#end
	}

	public static function hasPermission():Bool {
		#if android
		return call("hasPermission", "()Z", [], false);
		#else
		return true;
		#end
	}

	public static function requestPermission():Bool {
		#if android
		return call("requestPermission", "()Z", [], false);
		#else
		return true;
		#end
	}

	public static function startScan(seconds:Int):Bool {
		#if android
		return call("startScan", "(I)Z", [seconds], false);
		#elseif cpp
		return NativeBluetooth.startScan(seconds);
		#else
		return false;
		#end
	}

	public static function stopScan():Void {
		#if android
		call("stopScan", "()V", [], null);
		#elseif cpp
		NativeBluetooth.stopScan();
		#end
	}

	public static function isScanning():Bool {
		#if android
		return call("isScanning", "()Z", [], false);
		#elseif cpp
		return NativeBluetooth.isScanning();
		#else
		return false;
		#end
	}

	public static function startWatching(intervalMs:Int):Bool {
		#if android
		return call("startWatching", "(I)Z", [intervalMs], false);
		#elseif cpp
		return NativeBluetooth.startWatching(intervalMs);
		#else
		return false;
		#end
	}

	public static function stopWatching():Void {
		#if android
		call("stopWatching", "()V", [], null);
		#elseif cpp
		NativeBluetooth.stopWatching();
		#end
	}

	public static function refresh():Void {
		#if android
		call("refresh", "()V", [], null);
		#elseif cpp
		NativeBluetooth.refresh();
		#end
	}

	public static function inputDevices():String {
		#if android
		return call("inputDevices", "()Ljava/lang/String;", [], "[]");
		#else
		return "[]";
		#end
	}

	public static function devices():String {
		#if android
		return call("devices", "()Ljava/lang/String;", [], "[]");
		#elseif cpp
		return NativeBluetooth.devices().toString();
		#else
		return "[]";
		#end
	}

	public static function pollEvents():String {
		#if android
		return call("pollEvents", "()Ljava/lang/String;", [], "");
		#elseif cpp
		return NativeBluetooth.pollEvents().toString();
		#else
		return "";
		#end
	}

	public static function connect(address:String):Bool {
		#if android
		return call("connect", "(Ljava/lang/String;)Z", [address], false);
		#elseif cpp
		return NativeBluetooth.connect(address);
		#else
		return false;
		#end
	}

	public static function disconnect(address:String):Bool {
		#if android
		return call("disconnect", "(Ljava/lang/String;)Z", [address], false);
		#elseif cpp
		return NativeBluetooth.disconnect(address);
		#else
		return false;
		#end
	}

	public static function forget(address:String):Bool {
		#if android
		return call("forget", "(Ljava/lang/String;)Z", [address], false);
		#elseif cpp
		return NativeBluetooth.forget(address);
		#else
		return false;
		#end
	}

	public static function isBusy(address:String):Bool {
		#if android
		return call("isBusy", "(Ljava/lang/String;)Z", [address], false);
		#elseif cpp
		return NativeBluetooth.isBusy(address);
		#else
		return false;
		#end
	}

	public static function audioRoute():String {
		#if android
		return call("audioRoute", "()Ljava/lang/String;", [], "");
		#else
		return "";
		#end
	}

	public static function name():String {
		#if android
		return "android";
		#elseif cpp
		return NativeBluetooth.backendName().toString();
		#else
		return "none";
		#end
	}
}
