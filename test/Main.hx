import extension.bluetooth.Bluetooth;
import extension.bluetooth.BluetoothDevice;

class Main {
	static var log:Array<String> = [];

	static function pump(seconds:Float) {
		final end = haxe.Timer.stamp() + seconds;
		while (haxe.Timer.stamp() < end) {
			Bluetooth.poll();
			Sys.sleep(0.05);
		}
	}

	static function main() {
		Sys.println("backend " + Bluetooth.backend + " state " + Bluetooth.state);
		Bluetooth.onDeviceFound.add(d -> log.push("found " + d.displayName));
		Bluetooth.onControllerFound.add(d -> log.push("controller " + d.displayName + " " + d.controller + " nearby=" + d.nearby));
		Bluetooth.onControllerConnected.add(d -> log.push("connected " + d.displayName + " " + d.controller));
		Bluetooth.onControllerDisconnected.add(d -> log.push("disconnected " + d.displayName));
		Bluetooth.onPaired.add(d -> log.push("paired " + d.displayName));
		Bluetooth.onUnpaired.add(d -> log.push("unpaired " + d.displayName));
		Bluetooth.onScanFinished.add(_ -> log.push("scanFinished"));
		Bluetooth.onActionResult.add(r -> log.push(r.action + " " + r.ok + " " + r.error));
		Bluetooth.start(500);
		pump(1);
		Bluetooth.startScan(2);
		pump(4);
		for (d in Bluetooth.devices())
			log.push("list " + d.toString());
		Bluetooth.nearbyControllers()[0].connect();
		pump(2);
		Bluetooth.get("11:22:33:44:55:AA").disconnect();
		pump(1.5);
		Bluetooth.forget("11:22:33:44:55:BB");
		pump(1.5);
		Sys.println(log.join("\n"));
		Bluetooth.stop();
	}
}
