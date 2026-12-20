#include "Backend.h"

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>
#include <vector>
#include <functional>
#include <sys/wait.h>
#include <unistd.h>

namespace hxbt
{
	namespace
	{
		std::string clean(const std::string &line)
		{
			std::string result;
			result.reserve(line.size());

			for (size_t i = 0; i < line.size(); i++)
			{
				char c = line[i];

				if (c == '\x1b')
				{
					i++;
					if (i < line.size() && line[i] == '[')
					{
						i++;
						while (i < line.size() && !((line[i] >= 'A' && line[i] <= 'Z') || (line[i] >= 'a' && line[i] <= 'z')))
							i++;
					}
					continue;
				}

				if (c == '\x01' || c == '\x02')
					continue;

				if (c == '\r')
				{
					result.clear();
					continue;
				}

				result += c;
			}

			size_t start = result.find_first_not_of(" \t");
			if (start == std::string::npos)
				return "";
			size_t end = result.find_last_not_of(" \t\n");
			return result.substr(start, end - start + 1);
		}

		std::string run(const std::string &command, int *exitCode = nullptr)
		{
			std::string output;
			FILE *pipe = popen((command + " 2>&1").c_str(), "r");
			if (pipe == nullptr)
			{
				if (exitCode != nullptr)
					*exitCode = -1;
				return output;
			}

			char chunk[512];
			while (fgets(chunk, sizeof(chunk), pipe) != nullptr)
				output += chunk;

			int status = pclose(pipe);
			if (exitCode != nullptr)
				*exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
			return output;
		}

		std::string runStreaming(const std::string &command, const std::function<void(const std::string &)> &onLine)
		{
			std::string prefix = access("/usr/bin/stdbuf", X_OK) == 0 ? "/usr/bin/stdbuf -oL " : "";
			std::string output;
			FILE *pipe = popen((prefix + command + " 2>&1").c_str(), "r");
			if (pipe == nullptr)
				return output;

			char chunk[512];
			while (fgets(chunk, sizeof(chunk), pipe) != nullptr)
			{
				output += chunk;
				onLine(clean(chunk));
			}

			pclose(pipe);
			return output;
		}

		std::string digitsAfter(const std::string &line, const std::string &label)
		{
			size_t at = line.find(label);
			if (at == std::string::npos)
				return "";
			std::string digits;
			for (size_t i = at + label.size(); i < line.size(); i++)
			{
				char c = line[i];
				if (c >= '0' && c <= '9')
					digits += c;
				else if (!digits.empty())
					break;
			}
			return digits;
		}

		void readPairingLine(const std::string &address, const std::string &line)
		{
			std::string code = digitsAfter(line, "Passkey:");
			if (!code.empty())
			{
				while (code.size() < 6)
					code = "0" + code;
				reportPairingCode(address, code, "display");
				return;
			}
			code = digitsAfter(line, "PIN code:");
			if (!code.empty())
				reportPairingCode(address, code, "pin");
		}

		std::vector<std::string> lines(const std::string &text)
		{
			std::vector<std::string> result;
			std::istringstream stream(text);
			std::string line;
			while (std::getline(stream, line))
			{
				line = clean(line);
				if (!line.empty())
					result.push_back(line);
			}
			return result;
		}

		bool available()
		{
			static int cached = -1;
			if (cached == -1)
			{
				int code = 0;
				run("command -v bluetoothctl >/dev/null", &code);
				cached = code == 0 ? 1 : 0;
			}
			return cached == 1;
		}

		bool isAddress(const std::string &value)
		{
			if (value.size() != 17)
				return false;
			for (size_t i = 0; i < value.size(); i++)
			{
				char c = value[i];
				if (i % 3 == 2)
				{
					if (c != ':')
						return false;
				}
				else if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')))
				{
					return false;
				}
			}
			return true;
		}

		std::string valueOf(const std::string &line, const char *key)
		{
			size_t length = std::strlen(key);
			if (line.compare(0, length, key) != 0)
				return "";
			std::string value = line.substr(length);
			size_t start = value.find_first_not_of(" \t");
			return start == std::string::npos ? "" : value.substr(start);
		}

		int parseRssi(const std::string &value)
		{
			size_t open = value.find('(');
			if (open != std::string::npos)
				return std::atoi(value.c_str() + open + 1);
			if (value.compare(0, 2, "0x") == 0)
				return (int)(int32_t)std::strtoul(value.c_str(), nullptr, 16);
			return std::atoi(value.c_str());
		}

		bool info(const std::string &address, Device &device)
		{
			int code = 0;
			std::string output = run("bluetoothctl info " + address, &code);
			if (code != 0 || output.find("Device " + address) == std::string::npos)
				return false;

			device.address = address;

			for (const std::string &line : lines(output))
			{
				std::string value;
				if (!(value = valueOf(line, "Name:")).empty())
					device.name = value;
				else if (!(value = valueOf(line, "Alias:")).empty() && device.name.empty())
					device.name = value;
				else if (!(value = valueOf(line, "Class:")).empty())
					device.deviceClass = (unsigned int)std::strtoul(value.c_str(), nullptr, 16);
				else if (!(value = valueOf(line, "Icon:")).empty())
					device.icon = value;
				else if (!(value = valueOf(line, "Paired:")).empty())
					device.paired = value == "yes";
				else if (!(value = valueOf(line, "Connected:")).empty())
					device.connected = value == "yes";
				else if (!(value = valueOf(line, "RSSI:")).empty())
					device.rssi = parseRssi(value);
				else if (!(value = valueOf(line, "Battery Percentage:")).empty())
					device.battery = parseRssi(value);
				else if (!(value = valueOf(line, "Modalias:")).empty())
					device.vendor = value;
			}

			return true;
		}

		std::vector<std::string> addresses(const std::string &output)
		{
			std::vector<std::string> result;
			for (const std::string &line : lines(output))
			{
				size_t position = line.find("Device ");
				if (position == std::string::npos)
					continue;
				std::string address = line.substr(position + 7, 17);
				if (isAddress(address))
					result.push_back(address);
			}
			return result;
		}

		bool succeeded(const std::string &output, const char *success)
		{
			return output.find(success) != std::string::npos;
		}

		std::string lastLine(const std::string &output)
		{
			std::vector<std::string> list = lines(output);
			return list.empty() ? "" : list.back();
		}
	}

	namespace backend
	{
		const char *name()
		{
			return "bluez";
		}

		int state()
		{
			if (!available())
				return STATE_UNSUPPORTED;

			int code = 0;
			std::string output = run("bluetoothctl show", &code);
			if (code != 0 || output.find("Controller") == std::string::npos)
				return STATE_UNSUPPORTED;
			if (output.find("Powered: yes") != std::string::npos)
				return STATE_ON;
			return STATE_OFF;
		}

		bool requestEnable()
		{
			if (!available())
				return false;
			return succeeded(run("bluetoothctl power on"), "succeeded");
		}

		bool openSettings()
		{
			int code = 0;
			run("(gnome-control-center bluetooth || blueman-manager || systemsettings kcm_bluetooth || xdg-open settings://bluetooth) >/dev/null 2>&1 &", &code);
			return code == 0;
		}

		bool known(std::vector<Device> &out)
		{
			if (!available())
				return false;

			int code = 0;
			std::string output = run("bluetoothctl devices Paired", &code);
			std::vector<std::string> list = addresses(output);

			if (code != 0 || output.find("Invalid") != std::string::npos)
				list = addresses(run("bluetoothctl paired-devices"));

			for (const std::string &address : addresses(run("bluetoothctl devices Connected")))
			{
				bool exists = false;
				for (const std::string &item : list)
					if (item == address)
						exists = true;
				if (!exists)
					list.push_back(address);
			}

			for (const std::string &address : list)
			{
				Device device;
				if (info(address, device))
					out.push_back(device);
			}

			return true;
		}

		bool scan(int seconds, const std::function<void(const Device &)> &found, const std::atomic<bool> &cancel)
		{
			if (!available())
				return false;

			FILE *pipe = popen(("bluetoothctl --timeout " + std::to_string(seconds) + " scan on 2>&1").c_str(), "r");
			if (pipe == nullptr)
				return false;

			std::vector<std::string> reported;
			char chunk[512];
			std::string pending;

			while (fgets(chunk, sizeof(chunk), pipe) != nullptr)
			{
				pending += chunk;
				if (pending.empty() || pending.back() != '\n')
					continue;

				std::string line = clean(pending);
				pending.clear();

				if (cancel)
					continue;

				size_t position = line.find("Device ");
				if (position == std::string::npos || (line.find("[NEW]") == std::string::npos && line.find("[CHG]") == std::string::npos))
					continue;

				std::string address = line.substr(position + 7, 17);
				if (!isAddress(address))
					continue;

				bool fresh = true;
				for (const std::string &item : reported)
					if (item == address)
						fresh = false;

				if (!fresh && line.find("RSSI") == std::string::npos && line.find("Name") == std::string::npos && line.find("Connected") == std::string::npos)
					continue;

				Device device;
				if (!info(address, device))
				{
					device.address = address;
					std::string rest = line.substr(std::min(line.size(), position + 25));
					if (line.find("[NEW]") != std::string::npos)
						device.name = rest;
				}

				size_t rssi = line.find("RSSI:");
				if (rssi != std::string::npos)
					device.rssi = parseRssi(line.substr(rssi + 5));

				device.nearby = true;
				if (fresh)
					reported.push_back(address);
				found(device);
			}

			pclose(pipe);

			for (const std::string &address : addresses(run("bluetoothctl devices")))
			{
				bool fresh = true;
				for (const std::string &item : reported)
					if (item == address)
						fresh = false;
				if (!fresh || cancel)
					continue;

				Device device;
				if (info(address, device) && device.rssi != 0)
				{
					device.nearby = true;
					found(device);
				}
			}

			return true;
		}

		bool connect(const std::string &address, std::string &error)
		{
			if (!isAddress(address))
			{
				error = "invalid_address";
				return false;
			}

			if (!available())
			{
				error = "unsupported";
				return false;
			}

			Device device;
			info(address, device);

			if (!device.paired)
			{
				std::string output = runStreaming("bluetoothctl --agent DisplayOnly --timeout 40 pair " + address,
					[&address](const std::string &line) { readPairingLine(address, line); });
				if (!succeeded(output, "Pairing successful") && !succeeded(output, "AlreadyExists"))
				{
					error = lastLine(output);
					if (error.empty())
						error = "pair_failed";
					return false;
				}
			}

			run("bluetoothctl trust " + address);

			std::string output = run("bluetoothctl --timeout 20 connect " + address);
			if (succeeded(output, "Connection successful") || succeeded(output, "AlreadyConnected"))
				return true;

			Device after;
			if (info(address, after) && after.connected)
				return true;

			error = lastLine(output);
			if (error.empty())
				error = "connect_failed";
			return false;
		}

		bool disconnect(const std::string &address, std::string &error)
		{
			if (!isAddress(address))
			{
				error = "invalid_address";
				return false;
			}

			if (!available())
			{
				error = "unsupported";
				return false;
			}

			std::string output = run("bluetoothctl disconnect " + address);
			if (succeeded(output, "Successful disconnected") || succeeded(output, "Successful"))
				return true;

			Device after;
			if (info(address, after) && !after.connected)
				return true;

			error = lastLine(output);
			return false;
		}

		bool forget(const std::string &address, std::string &error)
		{
			if (!isAddress(address))
			{
				error = "invalid_address";
				return false;
			}

			if (!available())
			{
				error = "unsupported";
				return false;
			}

			std::string output = run("bluetoothctl remove " + address);
			if (succeeded(output, "Device has been removed"))
				return true;

			error = lastLine(output);
			return false;
		}
	}
}
