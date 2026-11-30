#include "Backend.h"

namespace hxbt
{
	namespace backend
	{
		const char *name()
		{
			return "none";
		}

		int state()
		{
			return STATE_UNSUPPORTED;
		}

		bool requestEnable()
		{
			return false;
		}

		bool openSettings()
		{
			return false;
		}

		bool known(std::vector<Device> &out)
		{
			return false;
		}

		bool scan(int seconds, const std::function<void(const Device &)> &found, const std::atomic<bool> &cancel)
		{
			return false;
		}

		bool connect(const std::string &address, std::string &error)
		{
			error = "unsupported";
			return false;
		}

		bool disconnect(const std::string &address, std::string &error)
		{
			error = "unsupported";
			return false;
		}

		bool forget(const std::string &address, std::string &error)
		{
			error = "unsupported";
			return false;
		}
	}
}
