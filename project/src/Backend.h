#pragma once

#include <atomic>
#include <functional>
#include <string>
#include <vector>

namespace hxbt
{
	struct Device
	{
		std::string address;
		std::string name;
		std::string icon;
		std::string vendor;
		unsigned int deviceClass = 0;
		int rssi = 0;
		int battery = -1;
		bool paired = false;
		bool connected = false;
		bool nearby = false;
	};

	enum State
	{
		STATE_UNSUPPORTED = 0,
		STATE_OFF = 1,
		STATE_ON = 2,
		STATE_UNAUTHORIZED = 3
	};

	void reportPairingCode(const std::string &address, const std::string &code, const char *method);

	std::string randomPin(int digits);

	namespace backend
	{
		const char *name();
		int state();
		bool requestEnable();
		bool openSettings();
		bool known(std::vector<Device> &out);
		bool scan(int seconds, const std::function<void(const Device &)> &found, const std::atomic<bool> &cancel);
		bool connect(const std::string &address, std::string &error);
		bool disconnect(const std::string &address, std::string &error);
		bool forget(const std::string &address, std::string &error);
	}
}
