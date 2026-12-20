package extension.bluetooth;

class DeviceClassifier {
	public static inline final MAJOR_COMPUTER:Int = 0x01;
	public static inline final MAJOR_PHONE:Int = 0x02;
	public static inline final MAJOR_AUDIO:Int = 0x04;
	public static inline final MAJOR_PERIPHERAL:Int = 0x05;
	public static inline final MAJOR_WEARABLE:Int = 0x07;
	public static inline final MAJOR_TOY:Int = 0x08;

	static final GAMEPAD_NAMES:Array<String> = [
		"controller", "gamepad", "joystick", "joy-con", "joycon", "dualsense", "dualshock", "xbox", "8bitdo", "pro controller", "stadia", "nimbus", "gamesir",
		"ipega", "moga", "razer kishi", "backbone", "shield controller", "luna controller", "hori", "powera", "flydigi", "snes", "nes controller", "n64",
		"sega", "steam deck", "wireless controller", "gamepad+", "game controller"
	];

	static final KEYBOARD_NAMES:Array<String> = ["keyboard", "keys", "k380", "k480", "k780", "k810", "mx keys", "magic keyboard", "keychron", "typeboard"];

	static final MOUSE_NAMES:Array<String> = ["mouse", "trackpad", "trackball", "touchpad", "mx master", "mx anywhere", "magic mouse", "pebble", "pointer"];

	/**
	 * Whether a keyboard also has a touchpad or a pointing stick, from its class or name.
	 */
	public static function hasPointer(deviceClass:Int, name:String):Bool {
		if (majorClass(deviceClass) == MAJOR_PERIPHERAL && ((minorClass(deviceClass) >> 4) & 0x03) == 0x03)
			return true;
		return looksLikeMouse(name != null ? name.toLowerCase() : "");
	}

	public static function looksLikeKeyboard(lowerName:String):Bool {
		if (lowerName == null || lowerName.length == 0)
			return false;
		for (part in KEYBOARD_NAMES)
			if (lowerName.indexOf(part) != -1)
				return true;
		return false;
	}

	public static function looksLikeMouse(lowerName:String):Bool {
		if (lowerName == null || lowerName.length == 0)
			return false;
		for (part in MOUSE_NAMES)
			if (lowerName.indexOf(part) != -1)
				return true;
		return false;
	}

	public static function majorClass(deviceClass:Int):Int
		return (deviceClass >> 8) & 0x1F;

	public static function minorClass(deviceClass:Int):Int
		return (deviceClass >> 2) & 0x3F;

	public static function kindOf(deviceClass:Int, icon:String, name:String):DeviceKind {
		final iconKind:Null<DeviceKind> = fromIcon(icon);
		if (iconKind != null)
			return iconKind;

		final lower:String = name != null ? name.toLowerCase() : "";
		final major:Int = majorClass(deviceClass);
		final minor:Int = minorClass(deviceClass);

		switch (major) {
			case MAJOR_PERIPHERAL:
				final low:Int = minor & 0x0F;
				final high:Int = (minor >> 4) & 0x03;
				if (low == 0x01 || low == 0x02)
					return GAMEPAD;
				if (high == 0x01 || high == 0x03)
					return looksLikeGamepad(lower) ? GAMEPAD : KEYBOARD;
				if (high == 0x02)
					return MOUSE;
				if (looksLikeGamepad(lower))
					return GAMEPAD;
				if (looksLikeKeyboard(lower))
					return KEYBOARD;
				if (looksLikeMouse(lower))
					return MOUSE;
				return OTHER;
			case MAJOR_AUDIO:
				return switch (minor) {
					case 0x01, 0x02: HEADSET;
					case 0x06: HEADPHONES;
					case 0x05, 0x07, 0x08: SPEAKER;
					case 0x0F, 0x10: TV;
					default: looksLikeHeadphones(lower) ? HEADPHONES : SPEAKER;
				}
			case MAJOR_COMPUTER:
				return COMPUTER;
			case MAJOR_PHONE:
				return PHONE;
			case MAJOR_WEARABLE:
				return WATCH;
			case MAJOR_TOY:
				return looksLikeGamepad(lower) ? GAMEPAD : OTHER;
			default:
		}

		if (looksLikeGamepad(lower))
			return GAMEPAD;
		if (looksLikeKeyboard(lower))
			return KEYBOARD;
		if (looksLikeMouse(lower))
			return MOUSE;
		if (looksLikeHeadphones(lower))
			return HEADPHONES;

		return OTHER;
	}

	public static function controllerOf(name:String, vendor:String = ""):ControllerType {
		final lower:String = ((name != null ? name : "") + " " + (vendor != null ? vendor : "")).toLowerCase();

		if (lower.indexOf("xbox") != -1 || lower.indexOf("microsoft") != -1 || lower.indexOf("v045e") != -1)
			return XBOX;
		if (lower.indexOf("dualsense") != -1 || lower.indexOf("dualshock") != -1 || lower.indexOf("playstation") != -1 || lower.indexOf("sony") != -1
			|| lower.indexOf("v054c") != -1 || StringTools.trim(lower) == "wireless controller")
			return PLAYSTATION;
		if (lower.indexOf("pro controller") != -1 || lower.indexOf("joy-con") != -1 || lower.indexOf("joycon") != -1 || lower.indexOf("nintendo") != -1
			|| lower.indexOf("v057e") != -1)
			return NINTENDO;
		if (lower.indexOf("8bitdo") != -1 || lower.indexOf("v2dc8") != -1)
			return EIGHT_BITDO;
		if (lower.indexOf("steam") != -1 || lower.indexOf("valve") != -1 || lower.indexOf("v28de") != -1)
			return STEAM;

		return GENERIC;
	}

	public static function looksLikeGamepad(lowerName:String):Bool {
		if (lowerName == null || lowerName.length == 0)
			return false;
		for (part in GAMEPAD_NAMES)
			if (lowerName.indexOf(part) != -1)
				return true;
		return false;
	}

	static function looksLikeHeadphones(lowerName:String):Bool {
		for (part in ["headphone", "headset", "earbud", "buds", "airpods", "wh-", "wf-"])
			if (lowerName.indexOf(part) != -1)
				return true;
		return false;
	}

	static function fromIcon(icon:String):Null<DeviceKind> {
		return switch (icon) {
			case "input-gaming": GAMEPAD;
			case "input-keyboard": KEYBOARD;
			case "input-mouse", "input-tablet": MOUSE;
			case "audio-headset": HEADSET;
			case "audio-headphones": HEADPHONES;
			case "audio-card", "audio-speakers": SPEAKER;
			case "phone": PHONE;
			case "computer": COMPUTER;
			case "video-display": TV;
			default: null;
		}
	}
}
