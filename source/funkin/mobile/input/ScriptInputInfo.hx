package funkin.mobile.input;

import flixel.input.keyboard.FlxKey;
import funkin.backend.scripting.HScript;
import funkin.backend.scripting.Script;
import funkin.backend.scripting.ScriptPack;

class ScriptInputInfo
{
	static final BLOCK_COMMENTS:EReg = ~/\/\*[\s\S]*?\*\//g;
	static final LINE_COMMENTS:EReg = ~/\/\/[^\n]*/g;
	static final NATIVE_TOUCH:EReg = ~/\b(TouchUtil|MobileButton|MobileControls|PCInput)\b|FlxG\.touches\b/;
	static final STEPS:EReg = ~/controls\.(LEFT|RIGHT|UP|DOWN)_P\b|\.justPressed\.(LEFT|RIGHT|UP|DOWN|W|A|S|D)\b/;
	static final HELD:EReg = ~/controls\.(LEFT|RIGHT|UP|DOWN)\b|\.pressed\.(LEFT|RIGHT|UP|DOWN|W|A|S|D)\b/;
	static final ACCEPT:EReg = ~/controls\.(ACCEPT\b|\w+\(\s*["'](ACCEPT|accept)\b)|\bENTER\b|\bSPACE\b|\.(justPressed|pressed)\.ANY\b/;
	static final ENTER:EReg = ~/controls\.(ACCEPT\b|\w+\(\s*["'](ACCEPT|accept)\b)|\bENTER\b|\.(justPressed|pressed)\.ANY\b/;
	static final BACK:EReg = ~/controls\.BACK\b|\b(ESCAPE|BACKSPACE)\b/;
	static final CLICK:EReg = ~/FlxG\.mouse\.(justPressed|justReleased|pressed|released|overlaps)\b|\.overlaps\(\s*FlxG\.mouse|\b(FlxMouseEvent|FlxMouseEventManager|FlxButton)\b/;
	static final RIGHT_CLICK:EReg = ~/FlxG\.mouse\.(justPressedRight|pressedRight|justReleasedRight)\b/;
	static final WHEEL:EReg = ~/FlxG\.mouse\.wheel\b/;
	static final KEYS:EReg = ~/(?:keys\.(?:justPressed|pressed|justReleased)|FlxKey)\.([A-Z][A-Z0-9_]*)\b/;
	static final KEY_LISTS:EReg = ~/\.any(?:JustPressed|Pressed|JustReleased)\(\s*\[([^\]]*)\]/;
	static final LISTED_KEY:EReg = ~/["']([A-Za-z][A-Za-z0-9_]*)["']/;
	static final EXTRA_CONTROLS:EReg = ~/controls\.(CHANGE_MODE|SWITCHMOD|RESET)\b/;
	static final MODS_MENU:EReg = ~/\bModSwitchMenu\b|controls\.SWITCHMOD\b/;
	static final OWN_MODS_BUTTON:EReg = ~/MobileButton\.createMods\b/;
	static final SELECTORS:EReg = ~/\bvar\s+(cur[A-Z]\w*|\w*(?:Selected|Selection|Index))\b/;
	static final IGNORED_KEYS:Array<FlxKey> = [FlxKey.ANY, FlxKey.NONE, FlxKey.ENTER, FlxKey.ESCAPE];

	public var scriptCount(default, null):Int = 0;
	public var nativeTouch(default, null):Bool = false;
	public var steps(default, null):Bool = false;
	public var heldDirections(default, null):Bool = false;
	public var accept(default, null):Bool = false;
	public var enter(default, null):Bool = false;
	public var back(default, null):Bool = false;
	public var click(default, null):Bool = false;
	public var rightClick(default, null):Bool = false;
	public var wheel(default, null):Bool = false;
	public var modsMenu(default, null):Bool = false;
	public var ownModsButton(default, null):Bool = false;
	public var keys(default, null):Array<FlxKey> = [];
	public var selectors(default, null):Array<String> = [];
	public var scripts(default, null):Array<HScript> = [];
	public var extraControls(default, null):Array<String> = [];

	public var joystick(get, never):Bool;
	public var wheelOnly(get, never):Bool;

	inline function get_joystick():Bool
		return heldDirections && !steps;

	inline function get_wheelOnly():Bool
		return wheel && !steps && !heldDirections;

	public function new() {}

	public static function count(pack:ScriptPack):Int
	{
		if (pack == null || pack.scripts == null)
			return 0;
		var total = 0;
		for (script in pack.scripts)
			total += script is ScriptPack ? count(cast script) : 1;
		return total;
	}

	public function scan(pack:ScriptPack)
	{
		if (pack == null || pack.scripts == null)
			return;
		for (script in pack.scripts)
		{
			if (script is ScriptPack)
				scan(cast script);
			else if (script is HScript)
			{
				var hscript:HScript = cast script;
				scripts.push(hscript);
				if (hscript.code != null)
					scanCode(hscript.code);
			}
		}
	}

	public function scanCode(code:String)
	{
		scriptCount++;
		code = LINE_COMMENTS.replace(BLOCK_COMMENTS.replace(code, ""), "");

		nativeTouch = nativeTouch || NATIVE_TOUCH.match(code);
		steps = steps || STEPS.match(code);
		heldDirections = heldDirections || HELD.match(code);
		accept = accept || ACCEPT.match(code);
		enter = enter || ENTER.match(code);
		back = back || BACK.match(code);
		click = click || CLICK.match(code);
		rightClick = rightClick || RIGHT_CLICK.match(code);
		modsMenu = modsMenu || MODS_MENU.match(code);
		ownModsButton = ownModsButton || OWN_MODS_BUTTON.match(code);
		wheel = wheel || WHEEL.match(code);

		for (name in findAll(KEYS, code))
			addKey(name);
		for (list in findAll(KEY_LISTS, code))
			for (name in findAll(LISTED_KEY, list))
				addKey(name.toUpperCase());
		for (name in findAll(SELECTORS, code))
			if (!selectors.contains(name))
				selectors.push(name);
		for (name in findAll(EXTRA_CONTROLS, code))
			if (!extraControls.contains(name))
				extraControls.push(name);
	}

	function addKey(name:String)
	{
		if (!FlxKey.fromStringMap.exists(name))
			return;
		var key:FlxKey = FlxKey.fromStringMap.get(name);
		if (!IGNORED_KEYS.contains(key) && !keys.contains(key))
			keys.push(key);
	}

	static function findAll(regex:EReg, code:String):Array<String>
	{
		var found:Array<String> = [];
		var position = 0;
		while (position < code.length && regex.matchSub(code, position))
		{
			found.push(regex.matched(1));
			var matched = regex.matchedPos();
			position = matched.pos + matched.len;
		}
		return found;
	}
}
