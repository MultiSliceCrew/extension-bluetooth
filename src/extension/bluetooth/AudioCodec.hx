package extension.bluetooth;

enum abstract AudioCodec(String) from String to String {
	var SBC = "sbc";
	var AAC = "aac";
	var APTX = "aptx";
	var APTX_HD = "aptx-hd";
	var APTX_LL = "aptx-ll";
	var APTX_ADAPTIVE = "aptx-adaptive";
	var LDAC = "ldac";
	var LC3 = "lc3";
	var UNKNOWN = "unknown";
}
