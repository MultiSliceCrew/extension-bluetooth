#include <hxbt/Bluetooth.h>
#include "Backend.h"

#include <chrono>
#include <cstdio>
#include <map>
#include <mutex>
#include <random>
#include <set>
#include <string>
#include <thread>
#include <vector>

namespace hxbt
{
	namespace
	{
		const size_t MAX_EVENTS = 256;

		std::mutex mutex;
		std::vector<std::string> events;
		std::map<std::string, Device> cache;
		std::set<std::string> busy;
		std::atomic<bool> scanning(false);
		std::atomic<bool> cancelScan(false);
		std::atomic<int> scanGeneration(0);
		std::atomic<bool> watching(false);
		std::atomic<int> watchGeneration(0);
		std::atomic<int> watchInterval(3000);
		std::atomic<bool> refreshRequested(false);
		int lastState = -1;

		thread_local std::string buffer;

		std::string escape(const std::string &value)
		{
			std::string result;
			result.reserve(value.size() + 8);

			for (unsigned char c : value)
			{
				switch (c)
				{
					case '"': result += "\\\""; break;
					case '\\': result += "\\\\"; break;
					case '\n': result += "\\n"; break;
					case '\r': result += "\\r"; break;
					case '\t': result += "\\t"; break;
					default:
						if (c < 0x20)
						{
							char code[8];
							std::snprintf(code, sizeof(code), "\\u%04x", c);
							result += code;
						}
						else
						{
							result += (char)c;
						}
				}
			}

			return result;
		}

		std::string toJson(const Device &device)
		{
			std::string json = "{\"address\":\"" + escape(device.address) + "\"";
			json += ",\"name\":\"" + escape(device.name) + "\"";
			json += ",\"icon\":\"" + escape(device.icon) + "\"";
			json += ",\"vendor\":\"" + escape(device.vendor) + "\"";
			json += ",\"deviceClass\":" + std::to_string(device.deviceClass);
			json += ",\"rssi\":" + std::to_string(device.rssi);
			json += ",\"battery\":" + std::to_string(device.battery);
			json += std::string(",\"paired\":") + (device.paired ? "true" : "false");
			json += std::string(",\"connected\":") + (device.connected ? "true" : "false");
			json += std::string(",\"nearby\":") + (device.nearby ? "true" : "false");
			json += "}";
			return json;
		}

		void push(const std::string &json)
		{
			if (events.size() < MAX_EVENTS)
				events.push_back(json);
		}

		void pushDevice(const char *type, const Device &device)
		{
			push(std::string("{\"type\":\"") + type + "\",\"device\":" + toJson(device) + "}");
		}

		void pushResult(const char *type, const std::string &address, bool ok, const std::string &error)
		{
			push(std::string("{\"type\":\"") + type + "\",\"address\":\"" + escape(address) + "\",\"ok\":" + (ok ? "true" : "false") + ",\"error\":\"" + escape(error) + "\"}");
		}

		void pushSimple(const char *type)
		{
			push(std::string("{\"type\":\"") + type + "\"}");
		}

		void merge(const Device &incoming, bool fromScan)
		{
			auto found = cache.find(incoming.address);

			if (found == cache.end())
			{
				Device device = incoming;
				if (fromScan)
					device.nearby = true;
				cache[device.address] = device;
				pushDevice("found", device);
				if (device.connected)
					pushDevice("connected", device);
				return;
			}

			Device &current = found->second;
			Device previous = current;

			if (!incoming.name.empty())
				current.name = incoming.name;
			if (!incoming.icon.empty())
				current.icon = incoming.icon;
			if (!incoming.vendor.empty())
				current.vendor = incoming.vendor;
			if (incoming.deviceClass != 0)
				current.deviceClass = incoming.deviceClass;
			if (incoming.rssi != 0)
				current.rssi = incoming.rssi;
			if (incoming.battery >= 0)
				current.battery = incoming.battery;
			current.paired = incoming.paired;
			current.connected = incoming.connected;
			if (fromScan)
				current.nearby = true;

			if (!previous.paired && current.paired)
				pushDevice("paired", current);
			if (previous.paired && !current.paired)
				pushDevice("unpaired", current);
			if (!previous.connected && current.connected)
				pushDevice("connected", current);
			if (previous.connected && !current.connected)
				pushDevice("disconnected", current);

			if (fromScan && !previous.nearby)
			{
				pushDevice("found", current);
			}
			else if (previous.name != current.name || previous.rssi != current.rssi || previous.battery != current.battery || previous.icon != current.icon)
			{
				pushDevice("updated", current);
			}
		}

		void mergeKnown(const std::vector<Device> &list)
		{
			std::set<std::string> seen;

			for (const Device &device : list)
			{
				seen.insert(device.address);
				merge(device, false);
			}

			for (auto &entry : cache)
			{
				if (seen.count(entry.first) > 0)
					continue;

				Device &device = entry.second;
				if (device.connected)
				{
					device.connected = false;
					pushDevice("disconnected", device);
				}
				if (device.paired)
				{
					device.paired = false;
					pushDevice("unpaired", device);
				}
			}
		}

		void checkState()
		{
			int current = backend::state();
			std::lock_guard<std::mutex> guard(mutex);
			if (current != lastState)
			{
				lastState = current;
				push("{\"type\":\"state\",\"state\":" + std::to_string(current) + "}");
			}
		}

		void refreshNow()
		{
			checkState();

			std::vector<Device> list;
			if (!backend::known(list))
				return;

			std::lock_guard<std::mutex> guard(mutex);
			mergeKnown(list);
		}

		bool validAddress(const char *address)
		{
			if (address == nullptr || address[0] == 0)
				return false;

			for (const char *c = address; *c; c++)
			{
				char v = *c;
				bool ok = (v >= '0' && v <= '9') || (v >= 'a' && v <= 'z') || (v >= 'A' && v <= 'Z') || v == ':' || v == '-' || v == '_' || v == '.';
				if (!ok)
					return false;
			}

			return true;
		}

		void runAction(const char *type, const std::string &address, bool (*action)(const std::string &, std::string &))
		{
			{
				std::lock_guard<std::mutex> guard(mutex);
				if (busy.count(address) > 0)
				{
					pushResult(type, address, false, "busy");
					return;
				}
				busy.insert(address);
			}

			std::thread([type, address, action]() {
				std::string error;
				bool ok = false;

				try
				{
					ok = action(address, error);
				}
				catch (...)
				{
					error = "exception";
				}

				refreshNow();

				std::lock_guard<std::mutex> guard(mutex);
				busy.erase(address);
				pushResult(type, address, ok, error);
			}).detach();
		}
	}

	void reportPairingCode(const std::string &address, const std::string &code, const char *method)
	{
		std::lock_guard<std::mutex> guard(mutex);
		push("{\"type\":\"pairingCode\",\"address\":\"" + escape(address) + "\",\"code\":\"" + escape(code) + "\",\"method\":\"" + method + "\"}");
	}

	std::string randomPin(int digits)
	{
		static std::mutex pinMutex;
		static std::mt19937 engine(std::random_device{}());
		std::lock_guard<std::mutex> guard(pinMutex);
		std::uniform_int_distribution<int> digit(0, 9);
		std::string result;
		for (int i = 0; i < digits; i++)
			result += static_cast<char>('0' + digit(engine));
		return result;
	}

	int state()
	{
		return backend::state();
	}

	bool requestEnable()
	{
		return backend::requestEnable();
	}

	bool openSettings()
	{
		return backend::openSettings();
	}

	const char *backendName()
	{
		return backend::name();
	}

	bool startScan(int seconds)
	{
		if (backend::state() != STATE_ON)
			return false;

		if (seconds < 1)
			seconds = 1;
		if (seconds > 60)
			seconds = 60;

		if (scanning.exchange(true))
			return true;

		cancelScan = false;
		int generation = ++scanGeneration;

		{
			std::lock_guard<std::mutex> guard(mutex);
			for (auto &entry : cache)
				entry.second.nearby = false;
			pushSimple("scanStarted");
		}

		std::thread([seconds, generation]() {
			try
			{
				backend::scan(seconds, [](const Device &device) {
					std::lock_guard<std::mutex> guard(mutex);
					merge(device, true);
				}, cancelScan);
			}
			catch (...)
			{
			}

			refreshNow();

			if (scanGeneration == generation)
			{
				scanning = false;
				std::lock_guard<std::mutex> guard(mutex);
				pushSimple("scanFinished");
			}
		}).detach();

		return true;
	}

	void stopScan()
	{
		if (!scanning)
			return;

		cancelScan = true;
		scanning = false;
		++scanGeneration;

		std::lock_guard<std::mutex> guard(mutex);
		pushSimple("scanFinished");
	}

	bool isScanning()
	{
		return scanning;
	}

	bool startWatching(int intervalMs)
	{
		watchInterval = intervalMs < 500 ? 500 : intervalMs;

		if (watching.exchange(true))
			return true;

		int generation = ++watchGeneration;

		std::thread([generation]() {
			while (watching && watchGeneration == generation)
			{
				try
				{
					refreshNow();
				}
				catch (...)
				{
				}

				int waited = 0;
				while (waited < watchInterval && watching && watchGeneration == generation && !refreshRequested)
				{
					std::this_thread::sleep_for(std::chrono::milliseconds(50));
					waited += 50;
				}
				refreshRequested = false;
			}
		}).detach();

		return true;
	}

	void stopWatching()
	{
		watching = false;
		++watchGeneration;
	}

	void refresh()
	{
		if (watching)
		{
			refreshRequested = true;
			return;
		}

		std::thread([]() {
			try
			{
				refreshNow();
			}
			catch (...)
			{
			}
		}).detach();
	}

	const char *devices()
	{
		std::lock_guard<std::mutex> guard(mutex);
		buffer = "[";
		bool first = true;

		for (auto &entry : cache)
		{
			if (!first)
				buffer += ",";
			buffer += toJson(entry.second);
			first = false;
		}

		buffer += "]";
		return buffer.c_str();
	}

	const char *pollEvents()
	{
		std::lock_guard<std::mutex> guard(mutex);

		if (events.empty())
		{
			buffer.clear();
			return buffer.c_str();
		}

		buffer = "[";
		for (size_t i = 0; i < events.size(); i++)
		{
			if (i > 0)
				buffer += ",";
			buffer += events[i];
		}
		buffer += "]";
		events.clear();
		return buffer.c_str();
	}

	bool connect(const char *address)
	{
		if (!validAddress(address))
			return false;
		runAction("connect", address, backend::connect);
		return true;
	}

	bool disconnect(const char *address)
	{
		if (!validAddress(address))
			return false;
		runAction("disconnect", address, backend::disconnect);
		return true;
	}

	bool forget(const char *address)
	{
		if (!validAddress(address))
			return false;
		runAction("forget", address, backend::forget);
		return true;
	}

	bool isBusy(const char *address)
	{
		if (address == nullptr)
			return false;
		std::lock_guard<std::mutex> guard(mutex);
		return busy.count(address) > 0;
	}
}
