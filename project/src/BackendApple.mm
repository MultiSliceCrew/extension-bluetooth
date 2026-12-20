#include "Backend.h"

#include <TargetConditionals.h>
#import <Foundation/Foundation.h>

#include <chrono>
#include <cstring>
#include <string>
#include <thread>

#if TARGET_OS_IPHONE
#import <GameController/GameController.h>
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#import <IOBluetooth/IOBluetooth.h>
#endif

namespace hxbt
{
	namespace
	{
		std::string text(NSString *value)
		{
			return value != nil ? std::string([value UTF8String]) : std::string();
		}

		void onMain(void (^block)(void))
		{
			if ([NSThread isMainThread])
				block();
			else
				dispatch_sync(dispatch_get_main_queue(), block);
		}

#if TARGET_OS_IPHONE
		std::string controllerAddress(GCController *controller, NSUInteger index)
		{
			NSString *vendor = controller.vendorName != nil ? controller.vendorName : @"controller";
			NSString *raw = [NSString stringWithFormat:@"gc-%lu-%@", (unsigned long)index, vendor];
			NSMutableString *safe = [NSMutableString string];
			for (NSUInteger i = 0; i < raw.length; i++)
			{
				unichar c = [raw characterAtIndex:i];
				BOOL ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '-';
				[safe appendFormat:@"%C", ok ? c : (unichar)'_'];
			}
			return text(safe);
		}

		Device controllerDevice(GCController *controller, NSUInteger index)
		{
			Device device;
			device.address = controllerAddress(controller, index);
			device.name = text(controller.vendorName);
			device.icon = "input-gaming";
			device.deviceClass = 0x000508;
			device.paired = true;
			device.connected = true;
			if (@available(iOS 14.0, *))
			{
				device.vendor = text(controller.productCategory);
				if (controller.battery != nil)
					device.battery = (int)(controller.battery.batteryLevel * 100.0f);
			}
			return device;
		}
#else
		Device toDevice(IOBluetoothDevice *item)
		{
			Device device;
			device.address = text([[item addressString] uppercaseString]);
			for (char &c : device.address)
				if (c == '-')
					c = ':';
			device.name = text([item name]);
			device.deviceClass = (unsigned int)[item classOfDevice];
			device.paired = [item isPaired];
			device.connected = [item isConnected];
			device.rssi = (int)[item rawRSSI];
			if (device.rssi == 127)
				device.rssi = 0;
			return device;
		}

		IOBluetoothDevice *find(const std::string &address)
		{
			NSString *value = [NSString stringWithUTF8String:address.c_str()];
			value = [value stringByReplacingOccurrencesOfString:@":" withString:@"-"];
			return [IOBluetoothDevice deviceWithAddressString:value];
		}
#endif
	}
}

#if !TARGET_OS_IPHONE
@interface HxbtInquiryDelegate : NSObject <IOBluetoothDeviceInquiryDelegate>
@property(nonatomic, assign) const std::function<void(const hxbt::Device &)> *callback;
@property(nonatomic, assign) const std::atomic<bool> *cancel;
@property(nonatomic, assign) BOOL finished;
@end

@implementation HxbtInquiryDelegate
- (void)deviceInquiryDeviceFound:(IOBluetoothDeviceInquiry *)sender device:(IOBluetoothDevice *)device
{
	if (self.callback == nullptr || (self.cancel != nullptr && self.cancel->load()))
		return;
	hxbt::Device value = hxbt::toDevice(device);
	value.nearby = true;
	(*self.callback)(value);
}

- (void)deviceInquiryDeviceNameUpdated:(IOBluetoothDeviceInquiry *)sender device:(IOBluetoothDevice *)device devicesRemaining:(uint32_t)devicesRemaining
{
	[self deviceInquiryDeviceFound:sender device:device];
}

- (void)deviceInquiryComplete:(IOBluetoothDeviceInquiry *)sender error:(IOReturn)error aborted:(BOOL)aborted
{
	self.finished = YES;
}
@end

@interface HxbtPairDelegate : NSObject <IOBluetoothDevicePairDelegate>
@property(nonatomic, assign) BOOL finished;
@property(nonatomic, assign) IOReturn result;
@property(nonatomic, copy) NSString *address;
@property(nonatomic, assign) BOOL keyboard;
@end

@implementation HxbtPairDelegate
- (void)devicePairingFinished:(id)sender error:(IOReturn)error
{
	self.result = error;
	self.finished = YES;
}

- (void)devicePairingPasskeyNotification:(id)sender passkey:(BluetoothPasskey)passkey
{
	char code[8];
	snprintf(code, sizeof(code), "%06u", (unsigned int)passkey);
	hxbt::reportPairingCode(std::string(self.address != nil ? [self.address UTF8String] : ""), code, "display");
}

- (void)devicePairingUserConfirmationRequest:(id)sender numericValue:(BluetoothNumericValue)numericValue
{
	char code[8];
	snprintf(code, sizeof(code), "%06u", (unsigned int)numericValue);
	hxbt::reportPairingCode(std::string(self.address != nil ? [self.address UTF8String] : ""), code, "confirm");
	[sender replyUserConfirmation:YES];
}

- (void)devicePairingPINCodeRequest:(id)sender
{
	std::string pin = self.keyboard ? hxbt::randomPin(6) : std::string("0000");
	if (self.keyboard)
		hxbt::reportPairingCode(std::string(self.address != nil ? [self.address UTF8String] : ""), pin, "pin");
	BluetoothPINCode code;
	memset(&code, 0, sizeof(code));
	for (size_t i = 0; i < pin.size() && i < sizeof(code.data); i++)
		code.data[i] = (UInt8)pin[i];
	[sender replyPINCode:(ByteCount)pin.size() PINCode:&code];
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
	[_address release];
	[super dealloc];
}
#endif
@end
#endif

namespace hxbt
{
	namespace backend
	{
		const char *name()
		{
#if TARGET_OS_IPHONE
			return "gamecontroller";
#else
			return "iobluetooth";
#endif
		}

		int state()
		{
#if TARGET_OS_IPHONE
			return STATE_ON;
#else
			IOBluetoothHostController *controller = [IOBluetoothHostController defaultController];
			if (controller == nil || [controller addressAsString] == nil)
				return STATE_UNSUPPORTED;
			return [controller powerState] == kBluetoothHCIPowerStateON ? STATE_ON : STATE_OFF;
#endif
		}

		bool requestEnable()
		{
			return openSettings();
		}

		bool openSettings()
		{
			__block bool ok = false;
			onMain(^{
#if TARGET_OS_IPHONE
				NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
				[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
				ok = true;
#else
				NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.BluetoothSettings"];
				ok = [[NSWorkspace sharedWorkspace] openURL:url];
#endif
			});
			return ok;
		}

		bool known(std::vector<Device> &out)
		{
#if TARGET_OS_IPHONE
			__block std::vector<Device> list;
			onMain(^{
				NSArray<GCController *> *controllers = [GCController controllers];
				for (NSUInteger i = 0; i < controllers.count; i++)
					list.push_back(controllerDevice(controllers[i], i));
			});
			out.insert(out.end(), list.begin(), list.end());
			return true;
#else
			@autoreleasepool
			{
				NSArray *paired = [IOBluetoothDevice pairedDevices];
				for (IOBluetoothDevice *item in paired)
					out.push_back(toDevice(item));
			}
			return true;
#endif
		}

		bool scan(int seconds, const std::function<void(const Device &)> &found, const std::atomic<bool> &cancel)
		{
#if TARGET_OS_IPHONE
			onMain(^{
				[GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
			});

			auto end = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
			while (std::chrono::steady_clock::now() < end && !cancel)
			{
				std::vector<Device> list;
				known(list);
				for (Device &device : list)
				{
					device.nearby = true;
					found(device);
				}
				std::this_thread::sleep_for(std::chrono::milliseconds(500));
			}

			onMain(^{
				[GCController stopWirelessControllerDiscovery];
			});
			return true;
#else
			@autoreleasepool
			{
				HxbtInquiryDelegate *delegate = [[HxbtInquiryDelegate alloc] init];
				delegate.callback = &found;
				delegate.cancel = &cancel;

				IOBluetoothDeviceInquiry *inquiry = [IOBluetoothDeviceInquiry inquiryWithDelegate:delegate];
				inquiry.inquiryLength = (uint8_t)(seconds > 60 ? 60 : seconds);
				inquiry.updateNewDeviceNames = YES;

				if ([inquiry start] != kIOReturnSuccess)
					return false;

				auto end = std::chrono::steady_clock::now() + std::chrono::seconds(seconds + 2);
				while (!delegate.finished && !cancel && std::chrono::steady_clock::now() < end)
					CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);

				[inquiry stop];
				delegate.callback = nullptr;
				inquiry.delegate = nil;
#if !__has_feature(objc_arc)
				[delegate release];
#endif
			}
			return true;
#endif
		}

		bool connect(const std::string &address, std::string &error)
		{
#if TARGET_OS_IPHONE
			error = "use_system_settings";
			openSettings();
			return false;
#else
			@autoreleasepool
			{
				IOBluetoothDevice *device = find(address);
				if (device == nil)
				{
					error = "not_found";
					return false;
				}

				if (![device isPaired])
				{
					HxbtPairDelegate *delegate = [[HxbtPairDelegate alloc] init];
					delegate.address = [NSString stringWithUTF8String:address.c_str()];
					const BluetoothClassOfDevice cod = [device classOfDevice];
					delegate.keyboard = ((cod >> 8) & 0x1F) == 0x05 && (cod & 0x40) != 0;
					IOBluetoothDevicePair *pair = [IOBluetoothDevicePair pairWithDevice:device];
					pair.delegate = delegate;

					if ([pair start] != kIOReturnSuccess)
					{
						error = "pair_failed";
						return false;
					}

					auto end = std::chrono::steady_clock::now() + std::chrono::seconds(30);
					while (!delegate.finished && std::chrono::steady_clock::now() < end)
						CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);

					pair.delegate = nil;
					BOOL finished = delegate.finished;
					IOReturn pairResult = delegate.result;
#if !__has_feature(objc_arc)
					[delegate release];
#endif

					if (!finished || pairResult != kIOReturnSuccess)
					{
						[pair stop];
						error = finished ? "pair_failed" : "timeout";
						return false;
					}
				}

				if ([device isConnected])
					return true;

				IOReturn result = [device openConnection];
				if (result != kIOReturnSuccess)
				{
					error = "connect_failed";
					return false;
				}
				return true;
			}
#endif
		}

		bool disconnect(const std::string &address, std::string &error)
		{
#if TARGET_OS_IPHONE
			error = "use_system_settings";
			openSettings();
			return false;
#else
			@autoreleasepool
			{
				IOBluetoothDevice *device = find(address);
				if (device == nil)
				{
					error = "not_found";
					return false;
				}
				if (![device isConnected])
					return true;
				if ([device closeConnection] != kIOReturnSuccess)
				{
					error = "disconnect_failed";
					return false;
				}
				return true;
			}
#endif
		}

		bool forget(const std::string &address, std::string &error)
		{
#if TARGET_OS_IPHONE
			error = "use_system_settings";
			openSettings();
			return false;
#else
			@autoreleasepool
			{
				IOBluetoothDevice *device = find(address);
				SEL remove = NSSelectorFromString(@"remove");
				if (device == nil || ![device respondsToSelector:remove])
				{
					error = "unsupported";
					return false;
				}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
				[device performSelector:remove];
#pragma clang diagnostic pop
				return true;
			}
#endif
		}
	}
}
