package extension.bluetooth;

using StringTools;

class AudioLatency {
	public static var codecLatency:Map<String, Int> = [
		AudioCodec.SBC => 220,
		AudioCodec.AAC => 200,
		AudioCodec.APTX => 150,
		AudioCodec.APTX_HD => 180,
		AudioCodec.APTX_LL => 45,
		AudioCodec.APTX_ADAPTIVE => 90,
		AudioCodec.LDAC => 230,
		AudioCodec.LC3 => 90,
		AudioCodec.UNKNOWN => 200
	];

	public static var speakerExtra:Int = 30;

	public static function codecFromName(name:String):AudioCodec {
		final lower:String = name != null ? name.toLowerCase() : "";
		if (lower.contains("airpods") || lower.contains("beats"))
			return AAC;
		if (lower.contains("aptx ll") || lower.contains("aptx-ll"))
			return APTX_LL;
		if (lower.contains("aptx"))
			return APTX;
		if (lower.contains("ldac"))
			return LDAC;
		return UNKNOWN;
	}

	public static function codecFromString(value:String):AudioCodec {
		final lower:String = value != null ? value.toLowerCase().replace("_", "-").replace(" ", "-") : "";
		return switch (lower) {
			case "sbc": SBC;
			case "aac": AAC;
			case "aptx": APTX;
			case "aptx-hd": APTX_HD;
			case "aptx-ll", "aptx-low-latency": APTX_LL;
			case "aptx-adaptive": APTX_ADAPTIVE;
			case "ldac": LDAC;
			case "lc3", "le-audio": LC3;
			default: UNKNOWN;
		}
	}

	public static function estimate(codec:AudioCodec, ?kind:DeviceKind):Int {
		var value:Int = codecLatency.exists(codec) ? codecLatency.get(codec) : codecLatency.exists(AudioCodec.UNKNOWN) ? codecLatency.get(AudioCodec.UNKNOWN) : 200;
		if (kind == SPEAKER)
			value += speakerExtra;
		return value;
	}

	public static function estimateDevice(device:BluetoothDevice):Int
		return device == null ? 0 : estimate(codecFromName(device.name), device.kind);
}
