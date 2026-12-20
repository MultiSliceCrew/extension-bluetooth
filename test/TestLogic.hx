import extension.bluetooth.Bluetooth;
import extension.bluetooth.ControllerSlots;
import extension.bluetooth.AudioCodec;
import extension.bluetooth.ControllerPresence;
import extension.bluetooth.InputPresence;
import extension.bluetooth.DeviceClassifier;

class TestLogic {
	static var checks:Int = 0;
	static var failures:Int = 0;
	static var clock:Float = 1000;

	static function check(value:Bool, label:String):Void {
		checks++;
		if (!value) {
			failures++;
			Sys.println("FAIL " + label);
		}
	}

	static function pad(address:String, name:String, connected:Bool, ?battery:Int = -1, ?rssi:Int = -60):Dynamic
		return {
			address: address,
			name: name,
			icon: "input-gaming",
			deviceClass: 0x0508,
			paired: true,
			connected: connected,
			nearby: true,
			battery: battery,
			rssi: rssi
		};

	static function event(type:String, device:Dynamic):Void
		Bluetooth.simulate({type: type, device: device});

	static function main():Void {
		Bluetooth.now = () -> clock;

		var waited:Dynamic = "none";
		Bluetooth.waitForController(0, device -> waited = device == null ? null : device.address);

		final changes:Array<String> = [];
		ControllerSlots.onSlotChanged.add(change -> changes.push('${change.slot}:${change.previous}>${change.address}'));
		ControllerSlots.enable(2);

		event("connected", pad("A", "Xbox Wireless Controller", true, 80));
		check(waited == "A", "waitForController resolves on connect");
		check(Bluetooth.get("A").isController, "simulated device is a controller");
		check(ControllerSlots.slotOf("A") == 0, "first controller gets slot 0");

		event("connected", pad("B", "DualSense Wireless Controller", true));
		check(ControllerSlots.slotOf("B") == 1, "second controller gets slot 1");

		var full:String = "";
		ControllerSlots.onFull.add(device -> full = device.address);
		event("connected", pad("C", "Pro Controller", true));
		check(full == "C" && ControllerSlots.slotOf("C") == -1, "full slots");

		event("disconnected", pad("A", "Xbox Wireless Controller", false));
		check(ControllerSlots.slotOf("A") == -1 && ControllerSlots.reservedSlotOf("A") == 0, "disconnect keeps the slot reserved");
		event("connected", pad("A", "Xbox Wireless Controller", true));
		check(ControllerSlots.slotOf("A") == 0, "reconnect returns to the same slot");

		check(ControllerSlots.swap(0, 1) && ControllerSlots.slotOf("A") == 1 && ControllerSlots.slotOf("B") == 0, "swap");
		check(ControllerSlots.assign("A", 0) && ControllerSlots.slotOf("A") == 0 && ControllerSlots.slotOf("B") == 1, "assign moves the other one");
		check(ControllerSlots.release(1) && ControllerSlots.count() == 1, "release");
		ControllerSlots.resize(3);
		check(ControllerSlots.slots.length == 3, "resize");
		check(changes.length > 0 && changes[0] == "0:null>A", "slot change events " + changes.join(","));

		var unstable:String = "";
		Bluetooth.onUnstable.add(device -> unstable = device.address);
		for (i in 0...3) {
			clock += 5;
			event("connected", pad("B", "DualSense Wireless Controller", true));
			clock += 5;
			event("disconnected", pad("B", "DualSense Wireless Controller", false));
		}
		check(unstable == "B", "unstable after many disconnects");
		final stats = Bluetooth.statsOf("B");
		check(stats.connects == 3 && stats.disconnects == 3, "stats count " + stats);
		clock += 120;
		check(!stats.unstable, "unstable clears after the window");

		event("updated", pad("A", "Xbox Wireless Controller", true, 80));
		clock += 600;
		event("updated", pad("A", "Xbox Wireless Controller", true, 70));
		final left:Float = Bluetooth.batteryMinutesLeft("A");
		check(Math.abs(left - 70) < 0.01, "battery minutes left " + left);

		event("found", pad("D", "8BitDo Controller", false, -1, -40));
		check(Bluetooth.nearest(true).address == "D", "nearest controller");

		event("unpaired", pad("A", "Xbox Wireless Controller", false));
		check(ControllerSlots.slotOf("A") == -1 && ControllerSlots.reservedSlotOf("A") == -1, "unpair frees the slot");

		final routes:Array<String> = [];
		Bluetooth.onAudioRouteChanged.add(route -> routes.push(route.bluetooth ? route.name : "local"));
		var audioConnected:String = "";
		Bluetooth.onAudioConnected.add(device -> audioConnected = device.address);
		event("connected", {
			address: "H",
			name: "AirPods Pro",
			icon: "audio-headphones",
			deviceClass: 0x240418,
			paired: true,
			connected: true
		});
		check(audioConnected == "H" && Bluetooth.get("H").isAudio, "audio device connects");
		check(Bluetooth.audioRoute.bluetooth && Bluetooth.audioRoute.codec == AAC, "route goes to the headphones with AAC");
		check(Bluetooth.suggestedOffset() == 200, "estimated offset " + Bluetooth.suggestedOffset());
		Bluetooth.setCalibration("H", 172);
		check(Bluetooth.suggestedOffset() == 172 && Bluetooth.get("H").latency == 172, "calibration wins");
		Bluetooth.simulate({
			type: "audioRoute",
			route: {bluetooth: true, address: "H", name: "AirPods Pro", measuredMs: 160}
		});
		check(Bluetooth.audioRoute.measuredMs == 160 && Bluetooth.suggestedOffset() == 172, "measured route keeps calibration");
		Bluetooth.clearCalibration("H");
		check(Bluetooth.suggestedOffset() == 160, "measured latency " + Bluetooth.suggestedOffset());
		Bluetooth.simulate({type: "audioRoute", route: {bluetooth: true, name: "Galaxy Buds3", leAudio: true}});
		check(Bluetooth.audioRoute.codec == LC3 && Bluetooth.suggestedOffset() == 90, "LE Audio uses LC3");
		Bluetooth.simulate({type: "audioRoute", route: {bluetooth: false}});
		check(!Bluetooth.audioRoute.bluetooth && Bluetooth.suggestedOffset() == 0 && Bluetooth.activeAudio() == null, "local speakers");
		check(routes.join(",") == "AirPods Pro,AirPods Pro,Galaxy Buds3,local", "route events " + routes.join(","));
		check(extension.bluetooth.AudioLatency.codecFromString("aptX_LL") == APTX_LL, "codec parsing");

		final presence:Array<Bool> = [];
		ControllerPresence.onChange.add(value -> presence.push(value));
		ControllerPresence.includeBluetooth = false;
		ControllerPresence.update();
		check(!ControllerPresence.active, "no controller at start");
		check(!ControllerPresence.addSystem("0", "uinput-fpc"), "fingerprint sensor is ignored");
		check(!ControllerPresence.addSystem("1", "gpio-keys"), "phone buttons are ignored");
		check(!ControllerPresence.active && ControllerPresence.count() == 0, "ignored devices do not count");
		check(ControllerPresence.addSystem("2", "PowerA Xbox Series X Controller"), "PowerA is a controller");
		check(ControllerPresence.active && presence.join(",") == "true", "controller turns presence on");
		check(ControllerPresence.primaryType() == XBOX, "primary type is xbox");
		ControllerPresence.removeSystem("2");
		check(ControllerPresence.active, "grace keeps presence on right after a drop");
		clock += 0.5;
		ControllerPresence.addSystem("2", "PowerA Xbox Series X Controller");
		clock += 2;
		ControllerPresence.update();
		check(ControllerPresence.active && presence.length == 1, "quick reconnect does not flicker");
		ControllerPresence.setSystem([]);
		clock += 2;
		ControllerPresence.update();
		check(!ControllerPresence.active && presence.join(",") == "true,false", "presence turns off after the grace");
		ControllerPresence.includeBluetooth = true;
		event("connected", pad("P", "DualSense Wireless Controller", true));
		ControllerPresence.update();
		check(ControllerPresence.active && ControllerPresence.primaryType() == PLAYSTATION, "bluetooth controller counts");
		final before:Int = ControllerPresence.count();
		ControllerPresence.addSystem("7", "DualSense Wireless Controller");
		check(ControllerPresence.count() == before && ControllerPresence.controllers()[0].bluetooth, "same controller is not counted twice");
		ControllerPresence.setSystem([{id: "8", name: "Steam Virtual Gamepad"}]);
		check(ControllerPresence.count() == before + 1, "virtual Steam gamepad counts");

		check(DeviceClassifier.kindOf(0x0540, "", "Logitech K380") == KEYBOARD, "keyboard from class");
		check(DeviceClassifier.kindOf(0x0580, "", "MX Master 3") == MOUSE, "mouse from class");
		check(DeviceClassifier.kindOf(0x05C0, "", "Keyboard with touchpad") == KEYBOARD, "combo is a keyboard");
		check(DeviceClassifier.kindOf(0, "", "Magic Mouse") == MOUSE, "mouse from name");
		check(DeviceClassifier.kindOf(0, "", "Keychron K2") == KEYBOARD, "keyboard from name");

		final keyboardsConnected:Array<String> = [];
		final miceConnected:Array<String> = [];
		final miceGone:Array<String> = [];
		Bluetooth.onKeyboardConnected.add(device -> keyboardsConnected.push(device.address));
		Bluetooth.onMouseConnected.add(device -> miceConnected.push(device.address));
		Bluetooth.onMouseDisconnected.add(device -> miceGone.push(device.address));

		final keyboardData:Dynamic = {address: "K", name: "Logitech K380", icon: "", deviceClass: 0x0540, paired: true, connected: true, nearby: true};
		final comboData:Dynamic = {address: "T", name: "Touch Keyboard", icon: "", deviceClass: 0x05C0, paired: true, connected: true, nearby: true};
		final mouseData:Dynamic = {address: "M", name: "MX Anywhere", icon: "input-mouse", deviceClass: 0x0580, paired: true, connected: true, nearby: true};
		event("connected", keyboardData);
		event("connected", comboData);
		event("connected", mouseData);
		check(keyboardsConnected.join(",") == "K,T", "keyboard connect events " + keyboardsConnected.join(","));
		check(miceConnected.join(",") == "T,M", "mouse connect events include the combo " + miceConnected.join(","));
		check(Bluetooth.get("T").hasPointer && Bluetooth.get("T").isKeyboard && Bluetooth.get("T").isMouse, "combo has a pointer");
		check(Bluetooth.get("K").isInput && !Bluetooth.get("K").isController, "keyboard is input, not a controller");
		check(Bluetooth.isRemembered("K") && Bluetooth.isRemembered("M"), "keyboards and mice are remembered");

		var code:Dynamic = null;
		Bluetooth.onPairingCode.add(value -> code = value);
		Bluetooth.simulate({type: "pairingCode", address: "K", code: "012345", method: "display"});
		check(code != null && code.code == "012345" && code.method == extension.bluetooth.PairingCode.PairingMethod.DISPLAY && code.device == Bluetooth.get("K"), "pairing code event");

		final keyboardChanges:Array<Bool> = [];
		final mouseChanges:Array<Bool> = [];
		InputPresence.onKeyboardChange.add(value -> keyboardChanges.push(value));
		InputPresence.onMouseChange.add(value -> mouseChanges.push(value));
		InputPresence.start();
		check(InputPresence.keyboard && InputPresence.mouse, "bluetooth keyboard and mouse count");
		check(InputPresence.keyboards().length == 2 && InputPresence.mice().length == 2, "presence lists");

		event("disconnected", {address: "K", name: "Logitech K380", icon: "", deviceClass: 0x0540, paired: true, connected: false, nearby: true});
		event("disconnected", {address: "T", name: "Touch Keyboard", icon: "", deviceClass: 0x05C0, paired: true, connected: false, nearby: true});
		event("disconnected", {address: "M", name: "MX Anywhere", icon: "input-mouse", deviceClass: 0x0580, paired: true, connected: false, nearby: true});
		check(miceGone.join(",") == "T,M", "mouse disconnect events");
		check(InputPresence.keyboard, "keyboard stays during the grace time");
		clock += 2;
		InputPresence.update();
		check(!InputPresence.keyboard && !InputPresence.mouse, "keyboard and mouse leave after the grace time");

		Bluetooth.simulate({
			type: "inputDevices",
			devices: [
				{id: "usb", name: "USB Keyboard", keyboard: true, mouse: false, external: true},
				{id: "builtin", name: "Laptop Keyboard", keyboard: true, mouse: false, external: false},
				{id: "virt", name: "Virtual", keyboard: true, mouse: false, external: true},
				{id: "pad", name: "USB Optical Mouse", keyboard: false, mouse: true, external: true}
			]
		});
		check(InputPresence.keyboards().length == 1 && InputPresence.keyboards()[0].id == "usb", "system keyboards skip built in and virtual ones");
		check(InputPresence.keyboard && InputPresence.mouse, "system keyboard and mouse count");
		Bluetooth.simulate({type: "inputDevices", devices: []});
		clock += 2;
		InputPresence.update();
		check(!InputPresence.keyboard && !InputPresence.mouse, "system devices removed");
		check(keyboardChanges.join(",") == "true,false,true,false", "keyboard changes " + keyboardChanges.join(","));

		Sys.println('$checks checks, $failures failures');
		if (failures > 0)
			Sys.exit(1);
	}
}
