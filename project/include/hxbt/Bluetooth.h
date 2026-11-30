#pragma once

namespace hxbt
{
	int state();
	bool requestEnable();
	bool openSettings();

	bool startScan(int seconds);
	void stopScan();
	bool isScanning();

	bool startWatching(int intervalMs);
	void stopWatching();
	void refresh();

	const char *devices();
	const char *pollEvents();

	bool connect(const char *address);
	bool disconnect(const char *address);
	bool forget(const char *address);
	bool isBusy(const char *address);

	const char *backendName();
}
