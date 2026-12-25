package funkin.mobile.input;

import flixel.FlxG;
import flixel.FlxState;
import flixel.input.keyboard.FlxKey;
import funkin.backend.scripting.ModState;
import funkin.backend.scripting.ModSubState;
import funkin.backend.scripting.ScriptPack;
import funkin.editors.ui.UIState;
import funkin.menus.TitleState;
import funkin.mobile.ui.KeyButton;

class PCInput
{
	public static inline var MAX_KEY_BUTTONS:Int = 4;
	public static inline var MAX_QUEUED_TAPS:Int = 6;
	public static inline var JOYSTICK_DEADZONE:Float = 40;
	public static inline var JOYSTICK_RADIUS:Float = 90;
	public static inline var JOYSTICK_AXIS_RATIO:Float = 0.4;
	public static inline var BUTTON_TOP:Float = 190;
	public static inline var BUTTON_MARGIN:Float = 24;
	public static inline var BUTTON_GAP:Float = 14;

	public static var enabled:Bool = true;
	public static var active(get, never):Bool;

	static var initialized:Bool = false;
	static var held:Array<FlxKey> = [];
	static var queue:Array<Array<FlxKey>> = [];
	static var rightHeld:Bool = false;
	static var buttonHeld:Bool = false;
	static var joystickActive:Bool = false;
	static var joystickX:Float = 0;
	static var joystickY:Float = 0;

	static var owner:FlxState = null;
	static var info:ScriptInputInfo = null;
	static var scannedScripts:Int = -1;
	static var buttons:Array<KeyButton> = [];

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
	}

	static function onStateSwitch()
	{
		releaseAll();
		owner = null;
		info = null;
		scannedScripts = -1;
		buttons = [];
	}

	static function onPreUpdate()
	{
		if (!enabled || !Options.pcInput || ExternalInput.touchDisabled)
		{
			if (held.length > 0 || rightHeld)
				releaseAll();
			for (button in buttons)
				button.enabled = button.visible = false;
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
		readButtons(desired);
		if (!info.nativeTouch && info.scriptCount > 0)
			readGestures(top, desired);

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
		for (button in buttons)
			if (button.exists)
				button.enabled = button.visible = false;
		queue = [];
		buttons = [];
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
		layoutButtons(state);
	}

	static function layoutButtons(state:FlxState)
	{
		var wanted = getButtonKeys(state);
		for (button in state.members)
			if (button != null && button.exists && button is KeyButton)
			{
				var old:KeyButton = cast button;
				old.enabled = old.visible = false;
			}
		buttons = [];
		if (wanted.length == 0)
			return;

		var camera = null;
		if (state is MusicBeatState)
			camera = (cast state : MusicBeatState).createMobileCamera();
		else if (state is MusicBeatSubstate)
			camera = (cast state : MusicBeatSubstate).createMobileCamera();
		if (camera == null)
			return;

		for (index => key in wanted)
		{
			var button:KeyButton = null;
			for (member in state.members)
				if (member != null && member.exists && member is KeyButton && (cast member : KeyButton).key == key)
					button = cast member;
			if (button == null)
				state.add(button = new KeyButton(key, 0, 0, camera));
			button.enabled = button.visible = true;
			button.x = FlxG.width - KeyButton.SIZE - BUTTON_MARGIN;
			button.y = BUTTON_TOP + index * (KeyButton.SIZE + BUTTON_GAP);
			buttons.push(button);
		}
	}

	static function getButtonKeys(state:FlxState):Array<FlxKey>
	{
		if (info.nativeTouch)
			return [];
		var scripted = isScripted(state);
		var ignored:Array<FlxKey> = [];
		for (list in (state is PlayState ? getLaneKeys() : [Options.SOLO_LEFT, Options.SOLO_DOWN, Options.SOLO_UP, Options.SOLO_RIGHT, Options.SOLO_BACK]))
			for (key in list)
				addKey(ignored, key);
		if (scripted && !info.enter && !info.click)
			addKey(ignored, FlxKey.SPACE);

		var result:Array<FlxKey> = [];
		if (needsAcceptButton(state))
			result.push(FlxKey.ENTER);
		if (info.keys.contains(FlxKey.SPACE) && !ignored.contains(FlxKey.SPACE))
			result.push(FlxKey.SPACE);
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
		for (key in info.keys)
			if (!ignored.contains(key))
				addKey(result, key);
		return result.slice(0, MAX_KEY_BUTTONS);
	}

	static inline function isScripted(state:FlxState):Bool
		return (state is ModState) || (state is ModSubState);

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
			for (key in keys)
			{
				addKey(desired, key);
				if (justPressed)
					addKey(repressed, key);
			}
		}
	}

	static function readButtons(desired:Array<FlxKey>)
	{
		var wasHeld = buttonHeld;
		buttonHeld = false;
		for (button in buttons)
			if (button.refreshHeld())
			{
				buttonHeld = true;
				addKey(desired, button.key);
			}
		#if FLX_MOUSE
		if (info.click && (buttonHeld || wasHeld))
			@:privateAccess FlxG.mouse._leftButton.reset();
		#end
	}

	static function needsAcceptButton(state:FlxState):Bool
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

		if (!info.click && TouchUtil.tapped)
			queueTap(getAcceptKeys());
		if (!scripted)
			return;

		if (info.rightClick)
			setRightButton(TouchUtil.longPressed);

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
			queueTap(scroll > 0 ? Options.SOLO_DOWN : Options.SOLO_UP);
		if (!TouchUtil.swipeBack)
		{
			if (TouchUtil.swipeLeft)
				queueTap(Options.SOLO_LEFT);
			else if (TouchUtil.swipeRight)
				queueTap(Options.SOLO_RIGHT);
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
			for (key in (dx > 0 ? Options.SOLO_RIGHT : Options.SOLO_LEFT))
				addKey(desired, key);
		if (absY >= deadzone && absY >= absX * JOYSTICK_AXIS_RATIO)
			for (key in (dy > 0 ? Options.SOLO_DOWN : Options.SOLO_UP))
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
