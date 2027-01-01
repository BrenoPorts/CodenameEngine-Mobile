package funkin.mobile.input;

import flixel.FlxG;
import flixel.FlxState;
import flixel.input.keyboard.FlxKey;
import funkin.backend.scripting.ModState;
import funkin.backend.scripting.ModSubState;
import funkin.backend.scripting.ScriptPack;
import funkin.editors.ui.UIState;
import funkin.menus.TitleState;
import funkin.mobile.ui.KeyHint;
import funkin.mobile.ui.KeyWheel;

enum abstract SwipeDirection(Int)
{
	var NONE = 0;
	var UP = 1;
	var DOWN = 2;
	var LEFT = 3;
	var RIGHT = 4;
}

typedef TouchGesture =
{
	var direction:SwipeDirection;
	var keys:Array<FlxKey>;
}

private typedef WheelItem =
{
	var name:String;
	var key:FlxKey;
}

private typedef FingerStart =
{
	var x:Float;
	var y:Float;
}

class PCInput
{
	public static inline var MAX_ZONES:Int = 8;
	public static inline var MAX_QUEUED_TAPS:Int = 6;
	public static inline var JOYSTICK_DEADZONE:Float = 40;
	public static inline var JOYSTICK_RADIUS:Float = 90;
	public static inline var JOYSTICK_AXIS_RATIO:Float = 0.4;
	public static inline var GESTURE_HOLD_TIME:Float = 0.15;
	public static inline var GESTURE_SWIPE_RATIO:Float = 0.8;
	public static inline var WHEEL_OPEN_TIME:Float = 0.3;
	public static inline var WHEEL_HOLD_TIME:Float = 0.3;
	public static inline var WHEEL_DEADZONE:Float = 50;

	public static var enabled:Bool = true;
	public static var active(get, never):Bool;

	static final LANE_ARROWS:Array<FlxKey> = [FlxKey.LEFT, FlxKey.DOWN, FlxKey.UP, FlxKey.RIGHT];

	static var initialized:Bool = false;
	static var held:Array<FlxKey> = [];
	static var queue:Array<Array<FlxKey>> = [];
	static var rightHeld:Bool = false;
	static var joystickActive:Bool = false;
	static var joystickX:Float = 0;
	static var joystickY:Float = 0;

	static var owner:FlxState = null;
	static var info:ScriptInputInfo = null;
	static var scannedScripts:Int = -1;
	static var gestures:Array<TouchGesture> = [];
	static var zones:Array<FlxKey> = [];
	static var shownHints:Array<String> = [];

	static var fingers:Map<Int, FingerStart> = [];
	static var zoneTouches:Map<Int, FlxKey> = [];
	static var gesturing:Bool = false;
	static var gestureDone:Bool = false;
	static var gestureMoving:Bool = false;
	static var gestureFingers:Int = 0;
	static var gestureTime:Float = 0;
	static var gestureKeys:Array<FlxKey> = null;

	static var extraKeys:Array<FlxKey> = [];
	static var wheelItems:Array<WheelItem> = [];
	static var wheel:KeyWheel = null;
	static var wheelTouch:Int = -1;
	static var wheelX:Float = 0;
	static var wheelY:Float = 0;
	static var wheelIndex:Int = -1;
	static var wheelTime:Float = 0;
	static var rightPulse:Bool = false;

	inline static function get_active():Bool
		return held.length > 0;

	public static function init()
	{
		if (initialized)
			return;
		initialized = true;
		FlxG.signals.preUpdate.add(onPreUpdate);
		FlxG.signals.preStateSwitch.add(onStateSwitch);
		FlxG.signals.focusLost.add(releaseAll);
	}

	public static function tapKey(key:FlxKey)
		queueTap([key]);

	public static function setKey(key:FlxKey, down:Bool, repress:Bool = false)
	{
		#if FLX_KEYBOARD
		@:privateAccess {
			var input = FlxG.keys.getKey(key);
			if (input == null)
				return;
			if (repress && down)
				input.current = JUST_PRESSED;
			else if (down)
				input.press();
			else
				input.release();
			input.last = input.current;
		}
		#end
	}

	public static function releaseAll()
	{
		for (key in held)
			setKey(key, false);
		held = [];
		queue = [];
		joystickActive = false;
		setRightButton(false);
		resetFingers();
	}

	static function resetFingers()
	{
		fingers.clear();
		zoneTouches.clear();
		gesturing = false;
		gestureDone = false;
		gestureMoving = false;
		gestureKeys = null;
		rightPulse = false;
		closeWheel();
		TapSelector.cancel();
	}

	static function onStateSwitch()
	{
		releaseAll();
		owner = null;
		info = null;
		scannedScripts = -1;
		gestures = [];
		zones = [];
		extraKeys = [];
		wheelItems = [];
		TouchUtil.longPressTime = TouchUtil.DEFAULT_LONG_PRESS_TIME;
	}

	static function onPreUpdate()
	{
		if (!enabled || !Options.pcInput || ExternalInput.touchDisabled)
		{
			if (held.length > 0 || rightHeld)
				releaseAll();
			resetFingers();
			scannedScripts = -1;
			return;
		}

		try
		{
			update();
		}
		catch (e:Dynamic)
		{
			enabled = false;
			releaseAll();
			Logs.trace('[PCInput] Disabled after an error: $e', ERROR);
		}
	}

	static function update()
	{
		var top = getTopState();
		if (top != owner)
			changeOwner(top);
		if (top == null)
		{
			apply([], []);
			return;
		}

		scanScripts(top);

		var desired:Array<FlxKey> = [];
		var repressed:Array<FlxKey> = [];

		if (top is PlayState)
			readLanes(cast top, desired, repressed);
		readBack(top, desired);
		if (!info.nativeTouch && info.scriptCount > 0)
		{
			if (top is PlayState)
				readZones(cast top, desired, repressed);
			else
			{
				readWheel(top, desired);
				readFingers(desired);
			}
			readGestures(top, desired);
		}

		if (queue.length > 0)
			for (key in queue.shift())
			{
				addKey(desired, key);
				addKey(repressed, key);
			}

		apply(desired, repressed);
	}

	static function getTopState():FlxState
	{
		var state:FlxState = FlxG.state;
		while (state != null && state.subState != null)
			state = state.subState;
		return state;
	}

	static function changeOwner(state:FlxState)
	{
		queue = [];
		gestures = [];
		zones = [];
		resetFingers();
		owner = state;
		info = new ScriptInputInfo();
		scannedScripts = -1;
	}

	static function getScripts(state:FlxState):Array<ScriptPack>
	{
		if (state is UIState)
			return [];
		if (state is PlayState)
		{
			var game:PlayState = cast state;
			return [game.stateScripts, game.scripts];
		}
		if (state is MusicBeatState)
			return [(cast state : MusicBeatState).stateScripts];
		if (state is MusicBeatSubstate)
			return [(cast state : MusicBeatSubstate).stateScripts];
		return [];
	}

	static function scanScripts(state:FlxState)
	{
		var packs = getScripts(state);
		var total = 0;
		for (pack in packs)
			total += ScriptInputInfo.count(pack);
		if (total == scannedScripts)
			return;
		scannedScripts = total;
		info = new ScriptInputInfo();
		for (pack in packs)
			info.scan(pack);
		assignKeys(state);
	}

	static function assignKeys(state:FlxState)
	{
		gestures = [];
		zones = [];
		extraKeys = [];
		wheelItems = [];
		TouchUtil.longPressTime = TouchUtil.DEFAULT_LONG_PRESS_TIME;
		resetFingers();
		if (info.nativeTouch || info.scriptCount == 0)
			return;

		var keys = getExtraKeys(state);
		if (state is PlayState)
		{
			zones = [for (key in keys) if (!isFunctionKey(key)) key].slice(0, MAX_ZONES);
			showHint(state);
			return;
		}

		extraKeys = keys;
		wheelItems = [for (key in keys) {name: key.toString(), key: key}];
		if (keys.length > 0 && info.rightClick && isScripted(state))
			wheelItems.push({name: "RMB", key: FlxKey.NONE});
		TouchUtil.longPressTime = wheelItems.length > 0 && !info.joystick && !info.click ? WHEEL_OPEN_TIME : TouchUtil.DEFAULT_LONG_PRESS_TIME;

		var actions:Array<Array<FlxKey>> = [for (key in keys) [key]];
		var tapAccepts = isScripted(state) && info.accept && !info.click;
		if (tapAccepts && (info.joystick || actions.length == 0))
			actions.unshift(getAcceptKeys());
		for (direction in [NONE, UP, DOWN, LEFT, RIGHT])
			if (actions.length > 0)
				gestures.push({direction: direction, keys: actions.shift()});
		if (keys.length > 0)
			showHint(state);
	}

	static function showHint(state:FlxState)
	{
		var names = [for (item in wheelItems) item.name];
		if (names.length == 0 && zones.length == 0)
			return;
		var name = Type.getClassName(Type.getClass(state));
		if (state is MusicBeatState)
			name += ':${(cast state : MusicBeatState).scriptName}';
		else if (state is MusicBeatSubstate)
			name += ':${(cast state : MusicBeatSubstate).scriptName}';
		var id = '$name:${zones.join(",")}:${names.join(",")}';
		if (shownHints.contains(id))
			return;

		var camera = getMobileCamera(state);
		if (camera == null)
			return;
		shownHints.push(id);
		for (member in state.members)
			if (member != null && member is KeyHint)
				member.kill();
		state.add(new KeyHint(zones, names, camera));
	}

	static function getMobileCamera(state:FlxState)
	{
		if (state is MusicBeatState)
			return (cast state : MusicBeatState).createMobileCamera();
		if (state is MusicBeatSubstate)
			return (cast state : MusicBeatSubstate).createMobileCamera();
		return null;
	}

	static function getExtraKeys(state:FlxState):Array<FlxKey>
	{
		var scripted = isScripted(state);
		var ignored:Array<FlxKey> = [FlxKey.LEFT, FlxKey.DOWN, FlxKey.UP, FlxKey.RIGHT];
		for (list in (state is PlayState ? getLaneKeys() : [Options.SOLO_LEFT, Options.SOLO_DOWN, Options.SOLO_UP, Options.SOLO_RIGHT, Options.SOLO_BACK]))
			for (key in list)
				addKey(ignored, key);
		if (scripted && (info.steps || info.heldDirections))
			for (key in [FlxKey.W, FlxKey.A, FlxKey.S, FlxKey.D])
				addKey(ignored, key);
		if (scripted && !info.enter && !info.click)
			addKey(ignored, FlxKey.SPACE);

		var result:Array<FlxKey> = [];
		if (needsAcceptGesture(state))
			result.push(FlxKey.ENTER);
		if (info.keys.contains(FlxKey.SPACE) && !ignored.contains(FlxKey.SPACE))
			addKey(result, FlxKey.SPACE);
		if (scripted)
			for (name in info.extraControls)
			{
				#if (mobile && MOD_SUPPORT)
				if (name == "SWITCHMOD" && funkin.mobile.ui.ModsMenuButton.isMainMenu(FlxG.state))
					continue;
				#end
				var list = switch (name)
				{
					case "CHANGE_MODE": Options.SOLO_CHANGE_MODE;
					case "SWITCHMOD": Options.SOLO_SWITCHMOD;
					default: Options.SOLO_RESET;
				}
				if (list != null && list.length > 0)
					addKey(result, list[0]);
			}
		for (last in [false, true])
			for (key in info.keys)
				if (!ignored.contains(key) && isFunctionKey(key) == last)
					addKey(result, key);
		return result;
	}

	static inline function isFunctionKey(key:FlxKey):Bool
		return (key : Int) >= (FlxKey.F1 : Int) && (key : Int) <= (FlxKey.F12 : Int);

	static inline function isScripted(state:FlxState):Bool
		return (state is ModState) || (state is ModSubState);

	static function withUsedKeys(keys:Array<FlxKey>, extra:Array<FlxKey>):Array<FlxKey>
	{
		var result = keys.copy();
		for (key in extra)
			if (info.keys.contains(key))
				addKey(result, key);
		return result;
	}

	static function getDirectionKeys(direction:SwipeDirection):Array<FlxKey>
		return switch (direction)
		{
			case UP: withUsedKeys(Options.SOLO_UP, [FlxKey.UP, FlxKey.W]);
			case DOWN: withUsedKeys(Options.SOLO_DOWN, [FlxKey.DOWN, FlxKey.S]);
			case LEFT: withUsedKeys(Options.SOLO_LEFT, [FlxKey.LEFT, FlxKey.A]);
			case RIGHT: withUsedKeys(Options.SOLO_RIGHT, [FlxKey.RIGHT, FlxKey.D]);
			default: [];
		}

	static function getLaneKeys():Array<Array<FlxKey>>
		return [Options.SOLO_NOTE_LEFT, Options.SOLO_NOTE_DOWN, Options.SOLO_NOTE_UP, Options.SOLO_NOTE_RIGHT];

	static function readLanes(game:PlayState, desired:Array<FlxKey>, repressed:Array<FlxKey>)
	{
		var hitbox = game.hitbox;
		if (hitbox == null || !hitbox.exists || hitbox.keyCount != 4)
			return;
		for (lane => keys in getLaneKeys())
		{
			if (!hitbox.pressed(lane))
				continue;
			var justPressed = hitbox.justPressed(lane);
			for (key in withUsedKeys(keys, [LANE_ARROWS[lane]]))
			{
				addKey(desired, key);
				if (justPressed)
					addKey(repressed, key);
			}
		}
	}

	static function readZones(game:PlayState, desired:Array<FlxKey>, repressed:Array<FlxKey>)
	{
		if (zones.length == 0 || (info.accept && !game.startedCountdown))
		{
			zoneTouches.clear();
			return;
		}
		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			var id = touch.touchPointID;
			var quick = TouchUtil.isQuickTap(touch);
			if (touch.justPressed || quick)
			{
				zoneTouches.remove(id);
				if (TouchUtil.blockedByButton(touch) || (game.hitbox != null && game.hitbox.exists && game.hitbox.occupies(touch)))
					continue;
				var index = Std.int(touch.gameX / FlxG.width * zones.length);
				var key = zones[Std.int(Math.max(0, Math.min(zones.length - 1, index)))];
				if (!quick)
					zoneTouches.set(id, key);
				addKey(desired, key);
				addKey(repressed, key);
				funkin.mobile.system.Haptics.light();
			}
			else if (!touch.pressed)
				zoneTouches.remove(id);
			else if (zoneTouches.exists(id))
				addKey(desired, zoneTouches.get(id));
		}
		#end
	}

	static function readWheel(state:FlxState, desired:Array<FlxKey>)
	{
		#if FLX_TOUCH
		if (wheelItems.length == 0)
			return;
		if (wheelTouch < 0)
		{
			if (gesturing || !TouchUtil.longPressed)
				return;
			var id = TouchUtil.getTrackedTouch();
			var pressed = id >= 0 ? TouchUtil.findTouch(id) : null;
			if (pressed == null)
				return;
			openWheel(state, id, pressed.gameX, pressed.gameY);
		}

		TouchUtil.cancelGesture();
		#if FLX_MOUSE
		if (info.click)
			@:privateAccess FlxG.mouse._leftButton.reset();
		#end

		var touch = TouchUtil.findTouch(wheelTouch);
		if (touch == null || !touch.pressed)
		{
			if (touch != null && wheelItems.length > 1 && wheelIndex >= 0 && wheelTime < WHEEL_HOLD_TIME)
				pressWheelItem(wheelItems[wheelIndex]);
			closeWheel();
			return;
		}

		if (wheelItems.length == 1)
		{
			addKey(desired, wheelItems[0].key);
			return;
		}

		var dx = touch.gameX - wheelX;
		var dy = touch.gameY - wheelY;
		var index = Math.sqrt(dx * dx + dy * dy) >= WHEEL_DEADZONE * TouchUtil.distanceScale ? KeyWheel.pick(dx, dy, wheelItems.length) : -1;
		if (index != wheelIndex)
		{
			wheelIndex = index;
			wheelTime = 0;
			if (wheel != null)
				wheel.selected = index;
			if (index >= 0)
				funkin.mobile.system.Haptics.light();
			return;
		}
		if (index < 0)
			return;
		var wasHeld = wheelTime >= WHEEL_HOLD_TIME;
		wheelTime += FlxG.elapsed;
		if (wheelTime < WHEEL_HOLD_TIME)
			return;
		if (wheelItems[index].key != FlxKey.NONE)
			addKey(desired, wheelItems[index].key);
		else if (!wasHeld)
			rightPulse = true;
		#end
	}

	static function openWheel(state:FlxState, id:Int, x:Float, y:Float)
	{
		TapSelector.cancel();
		wheelTouch = id;
		wheelX = x;
		wheelY = y;
		wheelIndex = -1;
		wheelTime = 0;
		joystickActive = false;
		funkin.mobile.system.Haptics.light();
		if (wheelItems.length < 2)
			return;
		var camera = getMobileCamera(state);
		if (camera != null)
			state.add(wheel = new KeyWheel([for (item in wheelItems) item.name], x, y, camera));
	}

	static function closeWheel()
	{
		wheelTouch = -1;
		wheelIndex = -1;
		wheelTime = 0;
		if (wheel != null)
			wheel.kill();
		wheel = null;
	}

	static function pressWheelItem(item:WheelItem)
	{
		if (item.key == FlxKey.NONE)
			rightPulse = true;
		else
			queueTap([item.key]);
	}

	static function readFingers(desired:Array<FlxKey>)
	{
		if (gestures.length == 0 || wheelTouch >= 0)
			return;
		#if FLX_TOUCH
		var moving = info.joystick && TouchUtil.dragging ? TouchUtil.getTrackedTouch() : -1;
		var count = 0;
		var quickCount = 0;
		var totalX:Float = 0;
		var totalY:Float = 0;
		for (touch in FlxG.touches.list)
		{
			var id = touch.touchPointID;
			if (id == moving)
			{
				fingers.remove(id);
				continue;
			}
			var quick = TouchUtil.isQuickTap(touch);
			if (touch.justPressed || quick)
			{
				fingers.remove(id);
				if (TouchUtil.blockedByButton(touch))
					continue;
				if (quick)
				{
					quickCount++;
					continue;
				}
				fingers.set(id, {x: touch.gameX, y: touch.gameY});
			}
			if (!touch.pressed)
			{
				fingers.remove(id);
				continue;
			}
			var start = fingers.get(id);
			if (start == null)
				continue;
			count++;
			totalX += touch.gameX - start.x;
			totalY += touch.gameY - start.y;
		}

		var total = count + quickCount;
		if (!gesturing)
		{
			if (total == 0 || total + (moving >= 0 ? 1 : 0) < 2)
				return;
			gesturing = true;
			gestureDone = false;
			gestureMoving = moving >= 0;
			gestureFingers = total;
			gestureTime = 0;
			gestureKeys = null;
		}
		else if (total > gestureFingers && gestureKeys == null && !gestureDone)
		{
			gestureFingers = total;
			gestureTime = 0;
		}

		if (!gestureMoving)
		{
			TouchUtil.cancelGesture();
			#if FLX_MOUSE
			if (info.click)
				@:privateAccess FlxG.mouse._leftButton.reset();
			#end
		}

		gestureTime += FlxG.elapsed;
		if (!gestureDone)
		{
			if (count < gestureFingers)
			{
				if (gestureKeys == null)
				{
					queueTap(findGesture(NONE));
					funkin.mobile.system.Haptics.light();
				}
				gestureDone = true;
			}
			else
			{
				if (gestureKeys == null)
					gestureKeys = recognize(totalX / count, totalY / count);
				if (gestureKeys != null)
					for (key in gestureKeys)
						addKey(desired, key);
			}
		}
		if (count == 0)
			gesturing = false;
		#end
	}

	static function recognize(x:Float, y:Float):Array<FlxKey>
	{
		var absX = Math.abs(x);
		var absY = Math.abs(y);
		var distance = Math.max(absX, absY);
		var direction:SwipeDirection = NONE;
		if (distance >= TouchUtil.swipeDistance * TouchUtil.distanceScale * GESTURE_SWIPE_RATIO)
			direction = absX > absY ? (x > 0 ? RIGHT : LEFT) : (y > 0 ? DOWN : UP);
		else if (gestureTime < GESTURE_HOLD_TIME || distance > TouchUtil.tapDistance * TouchUtil.distanceScale * 0.5)
			return null;
		funkin.mobile.system.Haptics.light();
		return findGesture(direction);
	}

	static function findGesture(direction:SwipeDirection):Array<FlxKey>
	{
		for (gesture in gestures)
			if (gesture.direction == direction)
				return gesture.keys;
		return gestures[0].keys;
	}

	static function needsAcceptGesture(state:FlxState):Bool
	{
		if (!info.enter || (state is PlayState) || (state is TitleState))
			return false;
		return !isScripted(state) || info.click;
	}

	static function readBack(state:FlxState, desired:Array<FlxKey>)
	{
		if (info.scriptCount == 0)
			return;
		var back = false;
		if (state is MusicBeatState)
			back = (cast state : MusicBeatState).mobileBackPressed;
		else if (state is MusicBeatSubstate)
			back = (cast state : MusicBeatSubstate).mobileBackPressed;
		if (!back)
			return;
		for (key in Options.SOLO_BACK)
			addKey(desired, key);
		addKey(desired, FlxKey.ESCAPE);
	}

	static function readGestures(state:FlxState, desired:Array<FlxKey>)
	{
		var scripted = isScripted(state);
		if (!scripted)
		{
			if (!info.accept || !(state is PlayState))
				return;
			var game:PlayState = cast state;
			if (game.startedCountdown && game.canPause)
				return;
		}

		if (TouchUtil.tapped)
			readTap(state, scripted);
		if (!scripted)
			return;
		readSelector();

		if (info.rightClick)
			setRightButton(wheelItems.length > 0 ? rightPulse : TouchUtil.longPressed);
		rightPulse = false;

		if (info.joystick)
		{
			if (TouchUtil.dragging)
				readJoystick(desired);
			else
				joystickActive = false;
			return;
		}

		var scroll = TouchUtil.verticalScroll;
		if (info.wheelOnly)
		{
			#if FLX_MOUSE
			if (scroll != 0)
				@:privateAccess FlxG.mouse.wheel = -scroll;
			#end
			return;
		}
		for (_ in 0...Std.int(Math.abs(scroll)))
			queueTap(getDirectionKeys(scroll > 0 ? DOWN : UP));
		if (!TouchUtil.swipeBack)
		{
			if (TouchUtil.swipeLeft)
				queueTap(getDirectionKeys(LEFT));
			else if (TouchUtil.swipeRight)
				queueTap(getDirectionKeys(RIGHT));
		}
	}

	static function readTap(state:FlxState, scripted:Bool)
	{
		if (scripted)
		{
			var key = TapSelector.findTextKey(state, getTextKeys());
			if (info.back && (key == FlxKey.ESCAPE || key == FlxKey.BACKSPACE))
			{
				queueTap(Options.SOLO_BACK.concat([FlxKey.ESCAPE]));
				return;
			}
			if (key != FlxKey.NONE)
			{
				queueTap([key]);
				return;
			}
		}
		if (info.click)
			return;
		if (scripted && info.steps && TapSelector.begin(state, info.scripts, info.selectors))
			return;
		queueTap(!info.accept && extraKeys.length > 0 ? [extraKeys[0]] : getAcceptKeys());
	}

	static function getTextKeys():Array<FlxKey>
	{
		var keys = extraKeys.copy();
		if (info.back)
		{
			addKey(keys, FlxKey.ESCAPE);
			addKey(keys, FlxKey.BACKSPACE);
		}
		return keys;
	}

	static function readSelector()
	{
		if (!TapSelector.active)
			return;
		if (TouchUtil.justPressed)
		{
			TapSelector.cancel();
			return;
		}
		if (queue.length > 0 || held.length > 0)
			return;
		switch (TapSelector.next())
		{
			case MOVE(direction):
				queueTap(getDirectionKeys(direction));
			case CONFIRM:
				queueTap(getAcceptKeys());
			case WAIT:
		}
	}

	static function readJoystick(desired:Array<FlxKey>)
	{
		if (!joystickActive || TouchUtil.justPressed)
		{
			joystickActive = true;
			joystickX = TouchUtil.x - TouchUtil.dragX;
			joystickY = TouchUtil.y - TouchUtil.dragY;
		}
		var dx = TouchUtil.x - joystickX;
		var dy = TouchUtil.y - joystickY;
		var radius = JOYSTICK_RADIUS * TouchUtil.distanceScale;
		var deadzone = JOYSTICK_DEADZONE * TouchUtil.distanceScale;
		var length = Math.sqrt(dx * dx + dy * dy);
		if (length > radius)
		{
			joystickX += dx * (1 - radius / length);
			joystickY += dy * (1 - radius / length);
			dx *= radius / length;
			dy *= radius / length;
		}
		var absX = Math.abs(dx);
		var absY = Math.abs(dy);
		if (absX >= deadzone && absX >= absY * JOYSTICK_AXIS_RATIO)
			for (key in getDirectionKeys(dx > 0 ? RIGHT : LEFT))
				addKey(desired, key);
		if (absY >= deadzone && absY >= absX * JOYSTICK_AXIS_RATIO)
			for (key in getDirectionKeys(dy > 0 ? DOWN : UP))
				addKey(desired, key);
	}

	static function getAcceptKeys():Array<FlxKey>
	{
		if (info.accept && !info.enter)
			return [FlxKey.SPACE];
		var keys:Array<FlxKey> = [FlxKey.ENTER];
		if (Options.SOLO_ACCEPT.length > 0)
			addKey(keys, Options.SOLO_ACCEPT[0]);
		return keys;
	}

	static function queueTap(keys:Array<FlxKey>)
	{
		if (keys != null && keys.length > 0 && queue.length < MAX_QUEUED_TAPS)
			queue.push(keys);
	}

	static function apply(desired:Array<FlxKey>, repressed:Array<FlxKey>)
	{
		for (key in held)
			if (!desired.contains(key))
				setKey(key, false);
		for (key in desired)
		{
			if (!held.contains(key))
				setKey(key, true);
			else if (repressed.contains(key))
				setKey(key, true, true);
		}
		held = desired;
	}

	static function setRightButton(down:Bool)
	{
		#if FLX_MOUSE_ADVANCED
		if (down == rightHeld)
			return;
		rightHeld = down;
		@:privateAccess {
			var button = FlxG.mouse._rightButton;
			if (down)
				button.press();
			else
				button.release();
			button.last = button.current;
		}
		#end
	}

	static inline function addKey(list:Array<FlxKey>, key:FlxKey)
	{
		if (key != FlxKey.NONE && key != FlxKey.ANY && !list.contains(key))
			list.push(key);
	}
}
