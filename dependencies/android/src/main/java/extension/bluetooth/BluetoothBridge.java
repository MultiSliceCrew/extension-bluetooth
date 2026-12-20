package extension.bluetooth;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothClass;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.media.AudioDeviceCallback;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.hardware.input.InputManager;
import android.provider.Settings;
import android.view.InputDevice;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.haxe.extension.Extension;
import org.json.JSONArray;
import org.json.JSONObject;

public class BluetoothBridge {

    private static final int PERMISSION_CODE = 0x4254;
    private static final int HID_HOST = 4;
    private static final int PAIRING_VARIANT_DISPLAY_PASSKEY = 4;
    private static final int PAIRING_VARIANT_DISPLAY_PIN = 5;
    private static final int MAX_EVENTS = 256;

    private static final class Device {
        String address = "";
        String name = "";
        int deviceClass = 0;
        int rssi = 0;
        boolean paired = false;
        boolean connected = false;
        boolean nearby = false;

        JSONObject json() {
            JSONObject json = new JSONObject();
            try {
                json.put("address", address);
                json.put("name", name);
                json.put("icon", "");
                json.put("vendor", "");
                json.put("deviceClass", deviceClass);
                json.put("rssi", rssi);
                json.put("battery", -1);
                json.put("paired", paired);
                json.put("connected", connected);
                json.put("nearby", nearby);
            } catch (Exception e) {
            }
            return json;
        }
    }

    private static final Object lock = new Object();
    private static final Handler handler = new Handler(Looper.getMainLooper());
    private static final Map<String, Device> cache = new LinkedHashMap<String, Device>();
    private static final Set<String> acl = new HashSet<String>();
    private static final Map<String, String> pending = new HashMap<String, String>();
    private static JSONArray events = new JSONArray();

    private static BroadcastReceiver receiver = null;
    private static Object audioCallback = null;
    private static String routeKey = null;
    private static String measuredKey = null;
    private static int measuredLatency = -1;
    private static final int TYPE_BLUETOOTH_A2DP = 8;
    private static final int TYPE_HEARING_AID = 23;
    private static final int TYPE_BLE_HEADSET = 26;
    private static final int TYPE_BLE_SPEAKER = 27;
    private static final int TYPE_BLE_BROADCAST = 30;
    private static final Runnable routeTask = new Runnable() {
        @Override
        public void run() {
            pushRouteIfChanged();
        }
    };
    private static BluetoothProfile hidProxy = null;
    private static boolean scanning = false;
    private static boolean watching = false;
    private static int watchInterval = 3000;
    private static int lastState = -1;
    private static int scanGeneration = 0;

    private static final Runnable watchTask = new Runnable() {
        @Override
        public void run() {
            if (!watching)
                return;
            refreshNow();
            handler.postDelayed(this, watchInterval);
        }
    };

    private static Context context() {
        if (Extension.mainContext != null)
            return Extension.mainContext;
        return Extension.mainActivity;
    }

    private static BluetoothAdapter adapter() {
        Context ctx = context();
        if (ctx == null)
            return null;
        try {
            BluetoothManager manager = (BluetoothManager) ctx.getSystemService(Context.BLUETOOTH_SERVICE);
            return manager != null ? manager.getAdapter() : BluetoothAdapter.getDefaultAdapter();
        } catch (Exception e) {
            return null;
        }
    }

    private static boolean granted(String permission) {
        Context ctx = context();
        if (ctx == null)
            return false;
        if (Build.VERSION.SDK_INT < 23)
            return true;
        return ctx.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private static boolean canConnect() {
        return Build.VERSION.SDK_INT < 31 || granted("android.permission.BLUETOOTH_CONNECT");
    }

    private static boolean canScan() {
        if (Build.VERSION.SDK_INT >= 31)
            return granted("android.permission.BLUETOOTH_SCAN");
        return granted(Manifest.permission.ACCESS_FINE_LOCATION);
    }

    public static boolean hasPermission() {
        return canConnect() && canScan();
    }

    public static boolean requestPermission() {
        Activity activity = Extension.mainActivity;
        if (activity == null || Build.VERSION.SDK_INT < 23)
            return false;
        if (hasPermission())
            return true;

        final String[] permissions = Build.VERSION.SDK_INT >= 31
            ? new String[] {"android.permission.BLUETOOTH_SCAN", "android.permission.BLUETOOTH_CONNECT"}
            : new String[] {Manifest.permission.ACCESS_FINE_LOCATION};

        try {
            activity.requestPermissions(permissions, PERMISSION_CODE);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    public static int state() {
        BluetoothAdapter adapter = adapter();
        if (adapter == null)
            return 0;
        if (!canConnect())
            return 3;
        try {
            return adapter.isEnabled() ? 2 : 1;
        } catch (Exception e) {
            return 3;
        }
    }

    public static boolean requestEnable() {
        Activity activity = Extension.mainActivity;
        if (activity == null || !canConnect())
            return false;
        try {
            activity.startActivity(new Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE));
            return true;
        } catch (Exception e) {
            return openSettings();
        }
    }

    public static boolean openSettings() {
        Activity activity = Extension.mainActivity;
        if (activity == null)
            return false;
        try {
            activity.startActivity(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS));
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private static void push(JSONObject json) {
        synchronized (lock) {
            if (events.length() < MAX_EVENTS)
                events.put(json);
        }
    }

    private static void pushSimple(String type) {
        try {
            JSONObject json = new JSONObject();
            json.put("type", type);
            push(json);
        } catch (Exception e) {
        }
    }

    private static void pushDevice(String type, Device device) {
        try {
            JSONObject json = new JSONObject();
            json.put("type", type);
            json.put("device", device.json());
            push(json);
        } catch (Exception e) {
        }
    }

    private static void pushResult(String type, String address, boolean ok, String error) {
        try {
            JSONObject json = new JSONObject();
            json.put("type", type);
            json.put("address", address);
            json.put("ok", ok);
            json.put("error", error != null ? error : "");
            push(json);
        } catch (Exception e) {
        }
    }

    public static String pollEvents() {
        synchronized (lock) {
            if (events.length() == 0)
                return "";
            String content = events.toString();
            events = new JSONArray();
            return content;
        }
    }

    public static String devices() {
        JSONArray result = new JSONArray();
        synchronized (lock) {
            for (Device device : cache.values())
                result.put(device.json());
        }
        return result.toString();
    }

    private static Set<String> connectedInputNames() {
        Set<String> names = new HashSet<String>();
        try {
            for (int id : InputDevice.getDeviceIds()) {
                InputDevice input = InputDevice.getDevice(id);
                if (input == null || input.isVirtual())
                    continue;
                int sources = input.getSources();
                if ((sources & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD || (sources & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
                        || isKeyboard(input) || isMouse(input))
                    names.add(input.getName().toLowerCase());
            }
        } catch (Exception e) {
        }
        return names;
    }

    private static boolean isGamepad(InputDevice input) {
        int sources = input.getSources();
        if ((sources & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD || (sources & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK)
            return true;
        String name = input.getName() != null ? input.getName().toLowerCase() : "";
        return name.contains("controller") || name.contains("gamepad") || name.contains("dualsense") || name.contains("dualshock") || name.contains("joy-con");
    }

    private static boolean isKeyboard(InputDevice input) {
        return (input.getSources() & InputDevice.SOURCE_KEYBOARD) == InputDevice.SOURCE_KEYBOARD
                && input.getKeyboardType() == InputDevice.KEYBOARD_TYPE_ALPHABETIC && !isGamepad(input);
    }

    private static boolean isMouse(InputDevice input) {
        int sources = input.getSources();
        boolean pointer = (sources & InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE;
        if (Build.VERSION.SDK_INT >= 26)
            pointer = pointer || (sources & InputDevice.SOURCE_MOUSE_RELATIVE) == InputDevice.SOURCE_MOUSE_RELATIVE;
        return pointer && !isGamepad(input);
    }

    private static boolean isExternal(InputDevice input) {
        if (Build.VERSION.SDK_INT >= 29)
            return input.isExternal();
        try {
            Method method = InputDevice.class.getMethod("isExternal");
            Object value = method.invoke(input);
            if (value instanceof Boolean)
                return (Boolean) value;
        } catch (Throwable e) {
        }
        return true;
    }

    private static JSONArray inputDeviceList() {
        JSONArray result = new JSONArray();
        Set<String> bluetoothNames = new HashSet<String>();
        synchronized (lock) {
            for (Device device : cache.values())
                if (device.connected && device.name != null)
                    bluetoothNames.add(device.name.toLowerCase());
        }
        try {
            for (int id : InputDevice.getDeviceIds()) {
                InputDevice input = InputDevice.getDevice(id);
                if (input == null || input.isVirtual())
                    continue;
                boolean keyboard = isKeyboard(input);
                boolean mouse = isMouse(input);
                if (!keyboard && !mouse)
                    continue;
                String name = input.getName() != null ? input.getName() : "";
                JSONObject json = new JSONObject();
                json.put("id", input.getDescriptor() != null ? input.getDescriptor() : String.valueOf(id));
                json.put("name", name);
                json.put("keyboard", keyboard);
                json.put("mouse", mouse);
                json.put("external", isExternal(input));
                json.put("bluetooth", bluetoothNames.contains(name.toLowerCase()));
                result.put(json);
            }
        } catch (Exception e) {
        }
        return result;
    }

    public static String inputDevices() {
        return inputDeviceList().toString();
    }

    private static InputManager.InputDeviceListener inputListener = null;

    private static final Runnable inputTask = new Runnable() {
        @Override
        public void run() {
            try {
                JSONObject json = new JSONObject();
                json.put("type", "inputDevices");
                json.put("devices", inputDeviceList());
                push(json);
            } catch (Exception e) {
            }
        }
    };

    private static void scheduleInputDevices() {
        handler.removeCallbacks(inputTask);
        handler.postDelayed(inputTask, 250);
    }

    private static void registerInputListener(Context ctx) {
        if (inputListener != null)
            return;
        try {
            InputManager manager = (InputManager) ctx.getSystemService(Context.INPUT_SERVICE);
            if (manager == null)
                return;
            inputListener = new InputManager.InputDeviceListener() {
                @Override
                public void onInputDeviceAdded(int deviceId) {
                    scheduleInputDevices();
                }

                @Override
                public void onInputDeviceRemoved(int deviceId) {
                    scheduleInputDevices();
                }

                @Override
                public void onInputDeviceChanged(int deviceId) {
                    scheduleInputDevices();
                }
            };
            manager.registerInputDeviceListener(inputListener, handler);
            scheduleInputDevices();
        } catch (Exception e) {
            inputListener = null;
        }
    }

    private static void pushPairingCode(String address, String code, String method) {
        try {
            JSONObject json = new JSONObject();
            json.put("type", "pairingCode");
            json.put("address", address);
            json.put("code", code);
            json.put("method", method);
            push(json);
        } catch (Exception e) {
        }
    }

    private static String padCode(int value, int digits) {
        String text = String.valueOf(Math.abs(value));
        while (text.length() < digits)
            text = "0" + text;
        return text;
    }

    private static boolean isConnected(BluetoothDevice device, Set<String> inputNames, String name) {
        synchronized (lock) {
            if (acl.contains(device.getAddress()))
                return true;
        }

        try {
            Method method = BluetoothDevice.class.getMethod("isConnected");
            Object value = method.invoke(device);
            if (value instanceof Boolean && (Boolean) value)
                return true;
        } catch (Throwable e) {
        }

        if (hidProxy != null) {
            try {
                if (hidProxy.getConnectionState(device) == BluetoothProfile.STATE_CONNECTED)
                    return true;
            } catch (Throwable e) {
            }
        }

        return name.length() > 0 && inputNames.contains(name.toLowerCase());
    }

    private static Device read(BluetoothDevice device, Set<String> inputNames) {
        Device result = new Device();
        result.address = device.getAddress();
        try {
            String name = device.getName();
            result.name = name != null ? name : "";
        } catch (SecurityException e) {
        }
        try {
            BluetoothClass type = device.getBluetoothClass();
            if (type != null)
                result.deviceClass = type.getDeviceClass();
        } catch (SecurityException e) {
        }
        try {
            result.paired = device.getBondState() == BluetoothDevice.BOND_BONDED;
        } catch (SecurityException e) {
        }
        result.connected = result.paired && isConnected(device, inputNames, result.name);
        return result;
    }

    private static void merge(Device incoming, boolean fromScan) {
        Device current = cache.get(incoming.address);

        if (current == null) {
            if (fromScan)
                incoming.nearby = true;
            cache.put(incoming.address, incoming);
            pushDevice("found", incoming);
            if (incoming.connected)
                pushDevice("connected", incoming);
            return;
        }

        boolean wasPaired = current.paired;
        boolean wasConnected = current.connected;
        boolean wasNearby = current.nearby;
        String oldName = current.name;
        int oldRssi = current.rssi;

        if (incoming.name.length() > 0)
            current.name = incoming.name;
        if (incoming.deviceClass != 0)
            current.deviceClass = incoming.deviceClass;
        if (incoming.rssi != 0)
            current.rssi = incoming.rssi;
        current.paired = incoming.paired;
        current.connected = incoming.connected;
        if (fromScan)
            current.nearby = true;

        if (!wasPaired && current.paired)
            pushDevice("paired", current);
        if (wasPaired && !current.paired)
            pushDevice("unpaired", current);
        if (!wasConnected && current.connected)
            pushDevice("connected", current);
        if (wasConnected && !current.connected)
            pushDevice("disconnected", current);

        if (fromScan && !wasNearby)
            pushDevice("found", current);
        else if (!oldName.equals(current.name) || oldRssi != current.rssi)
            pushDevice("updated", current);
    }

    private static void checkState() {
        int current = state();
        synchronized (lock) {
            if (current == lastState)
                return;
            lastState = current;
        }
        try {
            JSONObject json = new JSONObject();
            json.put("type", "state");
            json.put("state", current);
            push(json);
        } catch (Exception e) {
        }
    }

    private static void refreshNow() {
        checkState();

        BluetoothAdapter adapter = adapter();
        if (adapter == null || !canConnect())
            return;

        Set<String> inputNames = connectedInputNames();
        List<Device> list = new ArrayList<Device>();
        try {
            for (BluetoothDevice device : adapter.getBondedDevices())
                list.add(read(device, inputNames));
        } catch (Exception e) {
            return;
        }

        synchronized (lock) {
            Set<String> seen = new HashSet<String>();
            for (Device device : list) {
                seen.add(device.address);
                merge(device, false);
            }

            for (Device device : cache.values()) {
                if (seen.contains(device.address))
                    continue;
                if (device.connected && !acl.contains(device.address)) {
                    device.connected = false;
                    pushDevice("disconnected", device);
                }
                if (device.paired) {
                    device.paired = false;
                    pushDevice("unpaired", device);
                }
            }
        }
    }

    public static void refresh() {
        handler.post(new Runnable() {
            @Override
            public void run() {
                refreshNow();
            }
        });
    }

    private static void ensureReceiver() {
        Context ctx = context();
        if (receiver != null || ctx == null)
            return;

        receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                handleIntent(intent);
            }
        };

        IntentFilter filter = new IntentFilter();
        filter.addAction(BluetoothDevice.ACTION_FOUND);
        filter.addAction(BluetoothDevice.ACTION_NAME_CHANGED);
        filter.addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED);
        filter.addAction(BluetoothDevice.ACTION_ACL_CONNECTED);
        filter.addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED);
        filter.addAction(BluetoothAdapter.ACTION_STATE_CHANGED);
        filter.addAction(BluetoothAdapter.ACTION_DISCOVERY_STARTED);
        filter.addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED);
        filter.addAction(BluetoothDevice.ACTION_PAIRING_REQUEST);

        try {
            if (Build.VERSION.SDK_INT >= 33)
                ctx.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED);
            else
                ctx.registerReceiver(receiver, filter);
        } catch (Exception e) {
            receiver = null;
        }

        registerAudioCallback();
        registerInputListener(ctx);

        BluetoothAdapter adapter = adapter();
        if (adapter != null && hidProxy == null && canConnect()) {
            try {
                adapter.getProfileProxy(ctx, new BluetoothProfile.ServiceListener() {
                    @Override
                    public void onServiceConnected(int profile, BluetoothProfile proxy) {
                        if (profile == HID_HOST)
                            hidProxy = proxy;
                    }

                    @Override
                    public void onServiceDisconnected(int profile) {
                        if (profile == HID_HOST)
                            hidProxy = null;
                    }
                }, HID_HOST);
            } catch (Exception e) {
            }
        }
    }

    private static void handleIntent(Intent intent) {
        if (intent == null)
            return;

        String action = intent.getAction();
        if (action == null)
            return;

        if (BluetoothAdapter.ACTION_STATE_CHANGED.equals(action)) {
            checkState();
            refreshNow();
            return;
        }

        if (BluetoothAdapter.ACTION_DISCOVERY_FINISHED.equals(action)) {
            synchronized (lock) {
                if (!scanning)
                    return;
                scanning = false;
            }
            refreshNow();
            pushSimple("scanFinished");
            return;
        }

        if (BluetoothAdapter.ACTION_DISCOVERY_STARTED.equals(action))
            return;

        BluetoothDevice device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE);
        if (device == null)
            return;

        String address = device.getAddress();

        if (BluetoothDevice.ACTION_PAIRING_REQUEST.equals(action)) {
            int variant = intent.getIntExtra(BluetoothDevice.EXTRA_PAIRING_VARIANT, -1);
            int key = intent.getIntExtra(BluetoothDevice.EXTRA_PAIRING_KEY, -1);
            if (key >= 0) {
                if (variant == BluetoothDevice.PAIRING_VARIANT_PASSKEY_CONFIRMATION)
                    pushPairingCode(address, padCode(key, 6), "confirm");
                else if (variant == PAIRING_VARIANT_DISPLAY_PASSKEY)
                    pushPairingCode(address, padCode(key, 6), "display");
                else if (variant == PAIRING_VARIANT_DISPLAY_PIN)
                    pushPairingCode(address, padCode(key, 4), "pin");
            }
            return;
        }

        if (BluetoothDevice.ACTION_ACL_CONNECTED.equals(action)) {
            synchronized (lock) {
                acl.add(address);
            }
        } else if (BluetoothDevice.ACTION_ACL_DISCONNECTED.equals(action)) {
            synchronized (lock) {
                acl.remove(address);
            }
        }

        Device value = read(device, connectedInputNames());
        if (BluetoothDevice.ACTION_ACL_DISCONNECTED.equals(action))
            value.connected = false;
        if (BluetoothDevice.ACTION_ACL_CONNECTED.equals(action))
            value.connected = true;

        boolean fromScan = BluetoothDevice.ACTION_FOUND.equals(action);
        if (fromScan) {
            short rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE);
            if (rssi != Short.MIN_VALUE)
                value.rssi = rssi;
            BluetoothClass type = intent.getParcelableExtra(BluetoothDevice.EXTRA_CLASS);
            if (type != null)
                value.deviceClass = type.getDeviceClass();
        }

        synchronized (lock) {
            merge(value, fromScan);
        }

        settle(action, device, value);
    }

    private static void settle(String action, BluetoothDevice device, Device value) {
        String address = value.address;
        String type;
        synchronized (lock) {
            type = pending.get(address);
        }
        if (type == null)
            return;

        if (type.equals("connect")) {
            if (value.connected) {
                finish(address, true, "");
            } else if (BluetoothDevice.ACTION_BOND_STATE_CHANGED.equals(action)) {
                int bond = bondState(device);
                if (bond == BluetoothDevice.BOND_BONDED)
                    hidCall(device, "connect");
                else if (bond == BluetoothDevice.BOND_NONE)
                    finish(address, false, "pair_failed");
            }
        } else if (type.equals("disconnect")) {
            if (!value.connected && BluetoothDevice.ACTION_ACL_DISCONNECTED.equals(action))
                finish(address, true, "");
        } else if (type.equals("forget")) {
            if (!value.paired && BluetoothDevice.ACTION_BOND_STATE_CHANGED.equals(action))
                finish(address, true, "");
        }
    }

    private static int bondState(BluetoothDevice device) {
        try {
            return device.getBondState();
        } catch (SecurityException e) {
            return BluetoothDevice.BOND_NONE;
        }
    }

    private static void finish(String address, boolean ok, String error) {
        String type;
        synchronized (lock) {
            type = pending.remove(address);
        }
        if (type != null)
            pushResult(type, address, ok, error);
    }

    private static AudioManager audioManager() {
        Context ctx = context();
        return ctx != null ? (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE) : null;
    }

    private static boolean isBluetoothOutput(int type) {
        return type == TYPE_BLUETOOTH_A2DP || type == TYPE_HEARING_AID || type == TYPE_BLE_HEADSET || type == TYPE_BLE_SPEAKER || type == TYPE_BLE_BROADCAST;
    }

    private static boolean isLeAudio(int type) {
        return type == TYPE_BLE_HEADSET || type == TYPE_BLE_SPEAKER || type == TYPE_BLE_BROADCAST;
    }

    private static void registerAudioCallback() {
        if (audioCallback != null || Build.VERSION.SDK_INT < 23)
            return;
        AudioManager manager = audioManager();
        if (manager == null)
            return;
        try {
            AudioDeviceCallback callback = new AudioDeviceCallback() {
                @Override
                public void onAudioDevicesAdded(AudioDeviceInfo[] devices) {
                    scheduleRoute();
                }

                @Override
                public void onAudioDevicesRemoved(AudioDeviceInfo[] devices) {
                    scheduleRoute();
                }
            };
            manager.registerAudioDeviceCallback(callback, handler);
            audioCallback = callback;
        } catch (Exception e) {
            audioCallback = null;
        }
    }

    private static void scheduleRoute() {
        handler.removeCallbacks(routeTask);
        handler.postDelayed(routeTask, 400);
    }

    private static void pushRouteIfChanged() {
        JSONObject route = currentRoute();
        String key = route.optBoolean("bluetooth") + "|" + route.optString("address") + "|" + route.optString("name") + "|" + route.optInt("measuredMs", -1);
        if (key.equals(routeKey))
            return;
        routeKey = key;
        try {
            JSONObject json = new JSONObject();
            json.put("type", "audioRoute");
            json.put("route", route);
            push(json);
        } catch (Exception e) {
        }
    }

    private static int measureOutputLatency() {
        try {
            int rate = 48000;
            int channels = AudioFormat.CHANNEL_OUT_STEREO;
            int encoding = AudioFormat.ENCODING_PCM_16BIT;
            int size = AudioTrack.getMinBufferSize(rate, channels, encoding);
            if (size <= 0)
                return -1;
            AudioTrack track = new AudioTrack(AudioManager.STREAM_MUSIC, rate, channels, encoding, size, AudioTrack.MODE_STREAM);
            try {
                Method method = AudioTrack.class.getMethod("getLatency");
                Object value = method.invoke(track);
                if (value instanceof Integer) {
                    int buffer = (int) (size * 1000L / (rate * 4L));
                    int latency = (Integer) value - buffer;
                    return latency > 0 ? latency : -1;
                }
            } finally {
                track.release();
            }
        } catch (Throwable e) {
        }
        return -1;
    }

    private static JSONObject currentRoute() {
        JSONObject json = new JSONObject();
        try {
            json.put("bluetooth", false);
            if (Build.VERSION.SDK_INT < 23)
                return json;
            AudioManager manager = audioManager();
            if (manager == null)
                return json;

            AudioDeviceInfo active = null;
            for (AudioDeviceInfo device : manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                int type = device.getType();
                if (!isBluetoothOutput(type))
                    continue;
                if (type == TYPE_BLUETOOTH_A2DP && !isA2dpActive(manager))
                    continue;
                active = device;
                break;
            }
            if (active == null)
                return json;

            String name = active.getProductName() != null ? active.getProductName().toString() : "";
            String address = Build.VERSION.SDK_INT >= 28 && active.getAddress() != null ? active.getAddress() : "";
            boolean le = isLeAudio(active.getType());
            String key = address + "|" + name + "|" + active.getType();
            if (!key.equals(measuredKey)) {
                measuredKey = key;
                measuredLatency = measureOutputLatency();
            }

            json.put("bluetooth", true);
            json.put("name", name);
            json.put("address", address);
            json.put("leAudio", le);
            json.put("hearingAid", active.getType() == TYPE_HEARING_AID);
            json.put("codec", le ? "lc3" : "");
            json.put("measuredMs", measuredLatency);
        } catch (Exception e) {
        }
        return json;
    }

    @SuppressWarnings("deprecation")
    private static boolean isA2dpActive(AudioManager manager) {
        try {
            return manager.isBluetoothA2dpOn();
        } catch (Exception e) {
            return true;
        }
    }

    public static String audioRoute() {
        return currentRoute().toString();
    }

    public static boolean startWatching(int interval) {
        watchInterval = Math.max(500, interval);
        handler.post(new Runnable() {
            @Override
            public void run() {
                ensureReceiver();
                if (!watching) {
                    watching = true;
                    handler.post(watchTask);
                }
            }
        });
        return adapter() != null;
    }

    public static void stopWatching() {
        handler.post(new Runnable() {
            @Override
            public void run() {
                watching = false;
                handler.removeCallbacks(watchTask);
            }
        });
    }

    public static boolean startScan(final int seconds) {
        final BluetoothAdapter adapter = adapter();
        if (adapter == null || state() != 2 || !canScan())
            return false;

        synchronized (lock) {
            if (scanning)
                return true;
            scanning = true;
            for (Device device : cache.values())
                device.nearby = false;
        }

        final int generation = ++scanGeneration;
        pushSimple("scanStarted");

        handler.post(new Runnable() {
            @Override
            public void run() {
                ensureReceiver();
                boolean started = false;
                try {
                    if (adapter.isDiscovering())
                        adapter.cancelDiscovery();
                    started = adapter.startDiscovery();
                } catch (SecurityException e) {
                }

                if (!started) {
                    synchronized (lock) {
                        scanning = false;
                    }
                    pushSimple("scanFinished");
                    return;
                }

                handler.postDelayed(new Runnable() {
                    @Override
                    public void run() {
                        if (generation == scanGeneration)
                            stopScan();
                    }
                }, Math.max(1, Math.min(60, seconds)) * 1000L);
            }
        });
        return true;
    }

    public static void stopScan() {
        BluetoothAdapter adapter = adapter();
        boolean was;
        synchronized (lock) {
            was = scanning;
            scanning = false;
        }
        scanGeneration++;

        if (adapter != null) {
            try {
                adapter.cancelDiscovery();
            } catch (SecurityException e) {
            }
        }

        if (was)
            pushSimple("scanFinished");
    }

    public static boolean isScanning() {
        synchronized (lock) {
            return scanning;
        }
    }

    private static boolean hidCall(BluetoothDevice device, String method) {
        if (hidProxy == null)
            return false;
        try {
            Method call = hidProxy.getClass().getMethod(method, BluetoothDevice.class);
            Object result = call.invoke(hidProxy, device);
            return !(result instanceof Boolean) || (Boolean) result;
        } catch (Throwable e) {
            return false;
        }
    }

    private static boolean bondCall(BluetoothDevice device, String method) {
        try {
            Method call = BluetoothDevice.class.getMethod(method);
            Object result = call.invoke(device);
            return !(result instanceof Boolean) || (Boolean) result;
        } catch (Throwable e) {
            return false;
        }
    }

    private static boolean begin(final String type, final String address, int timeoutMs) {
        synchronized (lock) {
            if (pending.containsKey(address))
                return false;
            pending.put(address, type);
        }

        handler.postDelayed(new Runnable() {
            @Override
            public void run() {
                String current;
                synchronized (lock) {
                    current = pending.get(address);
                }
                if (type.equals(current)) {
                    refreshNow();
                    Device device;
                    synchronized (lock) {
                        device = cache.get(address);
                    }
                    boolean ok = device != null && (type.equals("connect") ? device.connected : type.equals("disconnect") ? !device.connected : !device.paired);
                    finish(address, ok, ok ? "" : "timeout");
                }
            }
        }, timeoutMs);
        return true;
    }

    private static BluetoothDevice remote(String address) {
        BluetoothAdapter adapter = adapter();
        if (adapter == null || address == null || !BluetoothAdapter.checkBluetoothAddress(address))
            return null;
        return adapter.getRemoteDevice(address);
    }

    public static boolean connect(final String address) {
        final BluetoothDevice device = remote(address);
        if (device == null || !canConnect())
            return false;
        if (!begin("connect", address, 30000)) {
            pushResult("connect", address, false, "busy");
            return true;
        }

        handler.post(new Runnable() {
            @Override
            public void run() {
                ensureReceiver();
                try {
                    BluetoothAdapter adapter = adapter();
                    if (adapter != null && adapter.isDiscovering())
                        adapter.cancelDiscovery();

                    if (device.getBondState() != BluetoothDevice.BOND_BONDED) {
                        if (!device.createBond())
                            finish(address, false, "pair_failed");
                        return;
                    }
                } catch (SecurityException e) {
                    finish(address, false, "permission");
                    return;
                }

                if (!hidCall(device, "connect")) {
                    finish(address, false, "use_system_settings");
                    openSettings();
                }
            }
        });
        return true;
    }

    public static boolean disconnect(final String address) {
        final BluetoothDevice device = remote(address);
        if (device == null || !canConnect())
            return false;
        if (!begin("disconnect", address, 10000)) {
            pushResult("disconnect", address, false, "busy");
            return true;
        }

        handler.post(new Runnable() {
            @Override
            public void run() {
                ensureReceiver();
                if (!hidCall(device, "disconnect")) {
                    finish(address, false, "use_system_settings");
                    openSettings();
                }
            }
        });
        return true;
    }

    public static boolean forget(final String address) {
        final BluetoothDevice device = remote(address);
        if (device == null || !canConnect())
            return false;
        if (!begin("forget", address, 10000)) {
            pushResult("forget", address, false, "busy");
            return true;
        }

        handler.post(new Runnable() {
            @Override
            public void run() {
                ensureReceiver();
                if (!bondCall(device, "removeBond")) {
                    finish(address, false, "use_system_settings");
                    openSettings();
                }
            }
        });
        return true;
    }

    public static boolean isBusy(String address) {
        synchronized (lock) {
            return pending.containsKey(address);
        }
    }
}
