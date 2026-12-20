#include "Backend.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <bluetoothapis.h>
#include <shellapi.h>

#include <cstdio>
#include <string>

#pragma comment(lib, "Bthprops.lib")
#pragma comment(lib, "shell32.lib")

namespace hxbt
{
	namespace
	{
		const GUID HID_SERVICE = {0x00001124, 0x0000, 0x1000, {0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB}};
		const GUID AUDIO_SINK_SERVICE = {0x0000110B, 0x0000, 0x1000, {0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB}};
		const GUID HANDSFREE_SERVICE = {0x0000111E, 0x0000, 0x1000, {0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB}};

		std::string narrow(const wchar_t *text)
		{
			if (text == nullptr || text[0] == 0)
				return "";
			int size = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);
			if (size <= 1)
				return "";
			std::string result(size - 1, '\0');
			WideCharToMultiByte(CP_UTF8, 0, text, -1, &result[0], size, nullptr, nullptr);
			return result;
		}

		std::string formatAddress(const BLUETOOTH_ADDRESS &address)
		{
			char text[18];
			std::snprintf(text, sizeof(text), "%02X:%02X:%02X:%02X:%02X:%02X", address.rgBytes[5], address.rgBytes[4], address.rgBytes[3], address.rgBytes[2],
				address.rgBytes[1], address.rgBytes[0]);
			return text;
		}

		bool parseAddress(const std::string &text, BLUETOOTH_ADDRESS &address)
		{
			unsigned int bytes[6];
			if (std::sscanf(text.c_str(), "%02X:%02X:%02X:%02X:%02X:%02X", &bytes[5], &bytes[4], &bytes[3], &bytes[2], &bytes[1], &bytes[0]) != 6)
				return false;
			address.ullLong = 0;
			for (int i = 0; i < 6; i++)
				address.rgBytes[i] = (BYTE)bytes[i];
			return true;
		}

		struct PairingContext
		{
			HANDLE radio;
			std::string address;
		};

		std::string padded(ULONG value, size_t digits)
		{
			std::string text = std::to_string(value);
			while (text.size() < digits)
				text = "0" + text;
			return text;
		}

		BOOL CALLBACK onAuthenticate(LPVOID param, PBLUETOOTH_AUTHENTICATION_CALLBACK_PARAMS request)
		{
			PairingContext *context = static_cast<PairingContext *>(param);
			if (context == nullptr || request == nullptr)
				return FALSE;

			BLUETOOTH_AUTHENTICATE_RESPONSE response;
			ZeroMemory(&response, sizeof(response));
			response.bthAddressRemote = request->deviceInfo.Address;
			response.authMethod = request->authenticationMethod;

			switch (request->authenticationMethod)
			{
				case BLUETOOTH_AUTHENTICATION_METHOD_PASSKEY_NOTIFICATION:
					reportPairingCode(context->address, padded(request->Passkey, 6), "display");
					response.passkeyInfo.passkey = request->Passkey;
					break;
				case BLUETOOTH_AUTHENTICATION_METHOD_NUMERIC_COMPARISON:
					reportPairingCode(context->address, padded(request->Numeric_Value, 6), "confirm");
					response.numericCompInfo.NumericValue = request->Numeric_Value;
					break;
				case BLUETOOTH_AUTHENTICATION_METHOD_LEGACY:
				{
					const ULONG cod = request->deviceInfo.ulClassofDevice;
					const bool keyboard = ((cod >> 8) & 0x1F) == 0x05 && (cod & 0x40) != 0;
					const std::string pin = keyboard ? randomPin(6) : "0000";
					if (keyboard)
						reportPairingCode(context->address, pin, "pin");
					response.pinInfo.pinLength = (UCHAR)pin.size();
					for (size_t i = 0; i < pin.size() && i < BTH_MAX_PIN_SIZE; i++)
						response.pinInfo.pin[i] = (UCHAR)pin[i];
					break;
				}
				default:
					response.negativeResponse = TRUE;
					break;
			}

			BluetoothSendAuthenticationResponseEx(context->radio, &response);
			return TRUE;
		}

		HANDLE openRadio()
		{
			BLUETOOTH_FIND_RADIO_PARAMS params = {sizeof(BLUETOOTH_FIND_RADIO_PARAMS)};
			HANDLE radio = nullptr;
			HBLUETOOTH_RADIO_FIND find = BluetoothFindFirstRadio(&params, &radio);
			if (find == nullptr)
				return nullptr;
			BluetoothFindRadioClose(find);
			return radio;
		}

		Device toDevice(const BLUETOOTH_DEVICE_INFO &info)
		{
			Device device;
			device.address = formatAddress(info.Address);
			device.name = narrow(info.szName);
			device.deviceClass = info.ulClassofDevice;
			device.paired = info.fAuthenticated != FALSE;
			device.connected = info.fConnected != FALSE;
			return device;
		}

		template <typename Callback>
		bool enumerate(HANDLE radio, bool inquiry, int seconds, Callback callback)
		{
			BLUETOOTH_DEVICE_SEARCH_PARAMS search = {sizeof(BLUETOOTH_DEVICE_SEARCH_PARAMS)};
			search.fReturnAuthenticated = TRUE;
			search.fReturnRemembered = TRUE;
			search.fReturnConnected = TRUE;
			search.fReturnUnknown = inquiry ? TRUE : FALSE;
			search.fIssueInquiry = inquiry ? TRUE : FALSE;
			search.cTimeoutMultiplier = (UCHAR)(inquiry ? (seconds * 100 + 127) / 128 : 0);
			if (search.cTimeoutMultiplier > 48)
				search.cTimeoutMultiplier = 48;
			search.hRadio = radio;

			BLUETOOTH_DEVICE_INFO info = {sizeof(BLUETOOTH_DEVICE_INFO)};
			HBLUETOOTH_DEVICE_FIND find = BluetoothFindFirstDevice(&search, &info);
			if (find == nullptr)
				return GetLastError() == ERROR_NO_MORE_ITEMS;

			do
			{
				callback(info);
				info.dwSize = sizeof(BLUETOOTH_DEVICE_INFO);
			} while (BluetoothFindNextDevice(find, &info));

			BluetoothFindDeviceClose(find);
			return true;
		}

		bool lookup(HANDLE radio, const std::string &address, BLUETOOTH_DEVICE_INFO &info)
		{
			info = {sizeof(BLUETOOTH_DEVICE_INFO)};
			if (!parseAddress(address, info.Address))
				return false;
			return BluetoothGetDeviceInfo(radio, &info) == ERROR_SUCCESS;
		}

		unsigned int majorClass(unsigned int deviceClass)
		{
			return (deviceClass >> 8) & 0x1F;
		}

		bool setServices(HANDLE radio, BLUETOOTH_DEVICE_INFO &info, DWORD flags)
		{
			bool any = false;
			unsigned int major = majorClass(info.ulClassofDevice);

			if (major == 0x05 || major == 0x00 || major == 0x1F)
				any = BluetoothSetServiceState(radio, &info, &HID_SERVICE, flags) == ERROR_SUCCESS || any;

			if (major == 0x04)
			{
				any = BluetoothSetServiceState(radio, &info, &AUDIO_SINK_SERVICE, flags) == ERROR_SUCCESS || any;
				any = BluetoothSetServiceState(radio, &info, &HANDSFREE_SERVICE, flags) == ERROR_SUCCESS || any;
			}

			if (!any && major != 0x05)
				any = BluetoothSetServiceState(radio, &info, &HID_SERVICE, flags) == ERROR_SUCCESS;

			return any;
		}

		std::string errorText(DWORD code)
		{
			switch (code)
			{
				case ERROR_CANCELLED: return "cancelled";
				case ERROR_INVALID_PARAMETER: return "invalid_parameter";
				case ERROR_NOT_FOUND: return "not_found";
				case ERROR_NOT_AUTHENTICATED: return "not_authenticated";
				case ERROR_DEVICE_NOT_CONNECTED: return "not_connected";
				case ERROR_SERVICE_DOES_NOT_EXIST: return "service_missing";
				default: return "error_" + std::to_string((unsigned long)code);
			}
		}
	}

	namespace backend
	{
		const char *name()
		{
			return "windows";
		}

		int state()
		{
			HANDLE radio = openRadio();
			if (radio == nullptr)
				return STATE_OFF;

			BLUETOOTH_RADIO_INFO info = {sizeof(BLUETOOTH_RADIO_INFO)};
			DWORD result = BluetoothGetRadioInfo(radio, &info);
			CloseHandle(radio);
			return result == ERROR_SUCCESS ? STATE_ON : STATE_OFF;
		}

		bool requestEnable()
		{
			return openSettings();
		}

		bool openSettings()
		{
			return (INT_PTR)ShellExecuteA(nullptr, "open", "ms-settings:bluetooth", nullptr, nullptr, SW_SHOWNORMAL) > 32;
		}

		bool known(std::vector<Device> &out)
		{
			HANDLE radio = openRadio();
			if (radio == nullptr)
				return true;

			bool ok = enumerate(radio, false, 0, [&out](const BLUETOOTH_DEVICE_INFO &info) {
				if (info.fAuthenticated || info.fConnected)
					out.push_back(toDevice(info));
			});

			CloseHandle(radio);
			return ok;
		}

		bool scan(int seconds, const std::function<void(const Device &)> &found, const std::atomic<bool> &cancel)
		{
			HANDLE radio = openRadio();
			if (radio == nullptr)
				return false;

			bool ok = enumerate(radio, true, seconds, [&found, &cancel](const BLUETOOTH_DEVICE_INFO &info) {
				if (cancel)
					return;
				Device device = toDevice(info);
				if (!info.fRemembered || info.fConnected)
				{
					device.nearby = true;
					found(device);
				}
			});

			CloseHandle(radio);
			return ok;
		}

		bool connect(const std::string &address, std::string &error)
		{
			HANDLE radio = openRadio();
			if (radio == nullptr)
			{
				error = "no_radio";
				return false;
			}

			BLUETOOTH_DEVICE_INFO info;
			if (!lookup(radio, address, info))
			{
				CloseHandle(radio);
				error = "not_found";
				return false;
			}

			if (!info.fAuthenticated)
			{
				PairingContext context = {radio, address};
				HBLUETOOTH_AUTHENTICATION_REGISTRATION registration = nullptr;
				BluetoothRegisterForAuthenticationEx(&info, &registration, (PFN_AUTHENTICATION_CALLBACK_EX)&onAuthenticate, &context);
				DWORD result = BluetoothAuthenticateDeviceEx(nullptr, radio, &info, nullptr, MITMProtectionNotRequired);
				if (registration != nullptr)
					BluetoothUnregisterAuthentication(registration);
				if (result != ERROR_SUCCESS && result != ERROR_NO_MORE_ITEMS)
				{
					CloseHandle(radio);
					error = errorText(result);
					return false;
				}
			}

			bool ok = setServices(radio, info, BLUETOOTH_SERVICE_ENABLE);

			for (int i = 0; i < 40 && ok; i++)
			{
				BLUETOOTH_DEVICE_INFO current;
				if (lookup(radio, address, current) && current.fConnected)
					break;
				Sleep(250);
			}

			CloseHandle(radio);
			if (!ok)
				error = "service_failed";
			return ok;
		}

		bool disconnect(const std::string &address, std::string &error)
		{
			HANDLE radio = openRadio();
			if (radio == nullptr)
			{
				error = "no_radio";
				return false;
			}

			BLUETOOTH_DEVICE_INFO info;
			if (!lookup(radio, address, info))
			{
				CloseHandle(radio);
				error = "not_found";
				return false;
			}

			bool ok = setServices(radio, info, BLUETOOTH_SERVICE_DISABLE);

			CloseHandle(radio);
			if (!ok)
				error = "service_failed";
			return ok;
		}

		bool forget(const std::string &address, std::string &error)
		{
			BLUETOOTH_ADDRESS value;
			if (!parseAddress(address, value))
			{
				error = "invalid_address";
				return false;
			}

			DWORD result = BluetoothRemoveDevice(&value);
			if (result != ERROR_SUCCESS)
				error = errorText(result);
			return result == ERROR_SUCCESS;
		}
	}
}
