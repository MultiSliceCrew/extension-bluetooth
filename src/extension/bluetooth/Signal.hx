package extension.bluetooth;

class Signal<T> {
	private var listeners:Array<T->Void> = [];
	private var once:Array<T->Void> = [];

	public var count(get, never):Int;

	public function new() {}

	public function add(listener:T->Void):Void {
		if (listener != null && !has(listener))
			listeners.push(listener);
	}

	public function addOnce(listener:T->Void):Void {
		add(listener);
		if (listener != null)
			once.push(listener);
	}

	public function remove(listener:T->Void):Void {
		for (item in listeners.copy())
			if (Reflect.compareMethods(item, listener))
				listeners.remove(item);
		for (item in once.copy())
			if (Reflect.compareMethods(item, listener))
				once.remove(item);
	}

	public function has(listener:T->Void):Bool {
		for (item in listeners)
			if (Reflect.compareMethods(item, listener))
				return true;
		return false;
	}

	public function removeAll():Void {
		listeners = [];
		once = [];
	}

	public function dispatch(value:T):Void {
		for (listener in listeners.copy()) {
			if (once.indexOf(listener) != -1) {
				listeners.remove(listener);
				once.remove(listener);
			}
			listener(value);
		}
	}

	private function get_count():Int
		return listeners.length;
}
