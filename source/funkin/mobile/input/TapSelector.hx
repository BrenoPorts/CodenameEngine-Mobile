package funkin.mobile.input;

import flixel.FlxBasic;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import funkin.backend.scripting.HScript;
import funkin.mobile.input.PCInput.SwipeDirection;

enum SelectorAction
{
	WAIT;
	MOVE(direction:SwipeDirection);
	CONFIRM;
}

class TapSelector
{
	public static inline var WAIT_FRAMES:Int = 8;
	public static inline var MAX_MOVES:Int = 64;
	public static inline var MAX_ITEM_AREA:Float = 0.6;
	public static inline var MAX_DEPTH:Int = 3;
	public static inline var SAME_LINE:Float = 10;

	static final SELECTORS:Array<String> = [
		"curSelected", "curSelection", "currentSelection", "currentSelected", "selectedIndex", "curOption", "curItem", "curIndex", "curButton", "curChoice",
		"selected", "selection"
	];

	public static var active(default, null):Bool = false;

	static var script:HScript = null;
	static var variable:String = null;
	static var items:Array<Dynamic> = null;
	static var target:Int = 0;
	static var last:Int = 0;
	static var moves:Int = 0;
	static var waiting:Int = 0;
	static var attempt:Int = 0;
	static var flips:Int = 0;
	static var inverted:Bool = false;
	static var directions:Array<SwipeDirection> = [];

	public static function cancel()
	{
		active = false;
		script = null;
		variable = null;
		items = null;
		directions = [];
	}

	public static function begin(state:FlxState, scripts:Array<HScript>, extraSelectors:Array<String>):Bool
	{
		cancel();
		for (candidate in scripts)
			for (name in SELECTORS.concat(extraSelectors))
			{
				var value = readIndex(candidate, name);
				if (value < 0)
					continue;
				for (list in getItemLists(state, candidate))
				{
					if (value >= list.length)
						continue;
					var index = pickItem(list);
					if (index < 0)
						continue;
					script = candidate;
					variable = name;
					items = list;
					target = index;
					last = value;
					moves = waiting = attempt = flips = 0;
					inverted = false;
					directions = [];
					active = true;
					return true;
				}
			}
		return false;
	}

	public static function next():SelectorAction
	{
		var value = readIndex(script, variable);
		if (value < 0)
		{
			cancel();
			return WAIT;
		}
		if (value == target)
		{
			cancel();
			return CONFIRM;
		}

		if (value != last)
		{
			if (Math.abs(target - value) > Math.abs(target - last) && ++flips <= 2)
				inverted = !inverted;
			last = value;
			attempt = 0;
			waiting = 0;
			directions = [];
		}
		if (waiting > 0)
		{
			waiting--;
			return WAIT;
		}
		if (directions.length == 0)
			directions = getDirections(value);
		if (attempt >= directions.length || ++moves > MAX_MOVES)
		{
			cancel();
			return WAIT;
		}
		waiting = WAIT_FRAMES;
		return MOVE(directions[attempt++]);
	}

	static function getDirections(value:Int):Array<SwipeDirection>
	{
		var result:Array<SwipeDirection> = [];
		function push(direction:SwipeDirection)
		{
			if (inverted)
				direction = opposite(direction);
			if (!result.contains(direction))
				result.push(direction);
		}

		var from:FlxObject = value < items.length && items[value] is FlxObject ? cast items[value] : null;
		var to:FlxObject = target < items.length && items[target] is FlxObject ? cast items[target] : null;
		if (from != null && to != null && from.exists && to.exists)
		{
			var dx = (to.x + to.width / 2) - (from.x + from.width / 2);
			var dy = (to.y + to.height / 2) - (from.y + from.height / 2);
			var horizontal = dx > 0 ? RIGHT : LEFT;
			var vertical = dy > 0 ? DOWN : UP;
			if (Math.abs(dy) > Math.max(SAME_LINE, Math.abs(dx) * 0.5))
				push(vertical);
			if (Math.abs(dx) > SAME_LINE)
				push(horizontal);
		}
		push(target > value ? DOWN : UP);
		push(target > value ? RIGHT : LEFT);
		return result;
	}

	static function opposite(direction:SwipeDirection):SwipeDirection
		return switch (direction)
		{
			case UP: DOWN;
			case DOWN: UP;
			case LEFT: RIGHT;
			case RIGHT: LEFT;
			default: direction;
		}

	static function readIndex(script:HScript, name:String):Int
	{
		if (script == null || script.interp == null)
			return -1;
		var value:Dynamic = script.get(name);
		if (value == null && script.interp.publicVariables != null)
			value = script.interp.publicVariables.get(name);
		return value is Int ? cast value : -1;
	}

	static function getItemLists(state:FlxState, script:HScript):Array<Array<Dynamic>>
	{
		var lists:Array<Array<Dynamic>> = [];
		if (script.interp != null)
			for (value in script.interp.variables)
				addList(lists, value);
		for (member in state.members)
			if (member != null && !(member is funkin.mobile.ui.KeyHint) && !(member is funkin.mobile.ui.KeyWheel))
				addList(lists, member);
		return lists;
	}

	static function addList(lists:Array<Array<Dynamic>>, value:Dynamic)
	{
		if (value == null)
			return;
		var members:Array<Dynamic> = null;
		if (value is Array)
			members = cast value;
		else if (value is FlxTypedGroup)
			members = cast(value, FlxTypedGroup<Dynamic>).members;
		else if (value is FlxTypedSpriteGroup)
			members = cast(value, FlxTypedSpriteGroup<Dynamic>).members;
		if (members != null && members.length > 1 && !lists.contains(members))
			lists.push(members);
	}

	static function pickItem(list:Array<Dynamic>):Int
	{
		var best = -1;
		var bestDistance = Math.POSITIVE_INFINITY;
		for (index => item in list)
		{
			if (!(item is FlxObject))
				continue;
			var object:FlxObject = cast item;
			if (!isTouchable(object) || object.width * object.height > FlxG.width * FlxG.height * MAX_ITEM_AREA || !TouchUtil.overlaps(object))
				continue;
			var camera = object.getDefaultCamera();
			var point = TouchUtil.getWorldPosition(camera);
			var screen = object.getScreenPosition(null, camera);
			var dx = point.x - camera.scroll.x - screen.x - object.width / 2;
			var dy = point.y - camera.scroll.y - screen.y - object.height / 2;
			point.put();
			screen.put();
			var distance = dx * dx + dy * dy;
			if (distance < bestDistance)
			{
				bestDistance = distance;
				best = index;
			}
		}
		return best;
	}

	static function isTouchable(object:FlxBasic):Bool
		return object.exists && object.visible && (!(object is FlxSprite) || (cast object : FlxSprite).alpha > 0.05);

	public static function findTextKey(state:FlxState, keys:Array<FlxKey>):FlxKey
		return keys.length == 0 ? FlxKey.NONE : searchText(cast state.members, keys, 0);

	static function searchText(members:Array<Dynamic>, keys:Array<FlxKey>, depth:Int):FlxKey
	{
		if (members == null || depth > MAX_DEPTH)
			return FlxKey.NONE;
		var index = members.length;
		while (index-- > 0)
		{
			var member:Dynamic = members[index];
			if (member == null || !(member is FlxBasic) || member is funkin.mobile.ui.KeyHint || member is funkin.mobile.ui.KeyWheel || !isTouchable(member))
				continue;
			var key:FlxKey = FlxKey.NONE;
			if (member is FlxText)
				key = readText(cast member, keys);
			else if (member is FlxTypedGroup)
				key = searchText(cast(member, FlxTypedGroup<Dynamic>).members, keys, depth + 1);
			else if (member is FlxTypedSpriteGroup)
				key = searchText(cast(member, FlxTypedSpriteGroup<Dynamic>).members, keys, depth + 1);
			if (key != FlxKey.NONE)
				return key;
		}
		return FlxKey.NONE;
	}

	static function readText(text:FlxText, keys:Array<FlxKey>):FlxKey
	{
		if (text.text == null || text.text.length == 0 || !TouchUtil.overlaps(text))
			return FlxKey.NONE;
		var camera = text.getDefaultCamera();
		var point:FlxPoint = TouchUtil.getWorldPosition(camera);
		var screen = text.getScreenPosition(null, camera);
		var ratioX = (point.x - camera.scroll.x - screen.x) / Math.max(1, text.width);
		var ratioY = (point.y - camera.scroll.y - screen.y) / Math.max(1, text.height);
		point.put();
		screen.put();
		return findKeyAt(text.text, keys, ratioX, ratioY);
	}

	public static function findKeyAt(content:String, keys:Array<FlxKey>, ratioX:Float, ratioY:Float):FlxKey
	{
		var lines = content.toUpperCase().split("\n");
		var line = lines[Std.int(Math.max(0, Math.min(lines.length - 1, Math.floor(ratioY * lines.length))))];
		var best:FlxKey = FlxKey.NONE;
		var bestDistance = Math.POSITIVE_INFINITY;
		for (key in keys)
			for (name in getKeyNames(key))
			{
				var position = findKeyName(line, name);
				if (position < 0)
					continue;
				var distance = Math.abs((position + name.length / 2) / line.length - ratioX);
				if (distance < bestDistance)
				{
					bestDistance = distance;
					best = key;
				}
			}
		return best;
	}

	static function getKeyNames(key:FlxKey):Array<String>
	{
		var name = key.toString();
		return switch (key)
		{
			case FlxKey.ESCAPE: [name, "ESC"];
			case FlxKey.CONTROL: [name, "CTRL"];
			case FlxKey.ZERO: [name, "0"];
			case FlxKey.ONE: [name, "1"];
			case FlxKey.TWO: [name, "2"];
			case FlxKey.THREE: [name, "3"];
			case FlxKey.FOUR: [name, "4"];
			case FlxKey.FIVE: [name, "5"];
			case FlxKey.SIX: [name, "6"];
			case FlxKey.SEVEN: [name, "7"];
			case FlxKey.EIGHT: [name, "8"];
			case FlxKey.NINE: [name, "9"];
			default: name == null ? [] : [name];
		}
	}

	static function findKeyName(line:String, name:String):Int
	{
		var regex = name.length > 1 ? new EReg("(^|[^A-Z0-9])(" + name + ")($|[^A-Z0-9])",
			"") : new EReg("([\\[(<\"'/]\\s*|\\b(?:PRESS|HOLD|HIT|TAP|USE|APERTE|PRESSIONE|SEGURE|KEY|TECLA|OR|OU|AND|E)\\s+|^\\s*)(" + name
				+ ")(\\s*[\\])>\"'/:]|\\s+(?:TO|FOR|PARA|OR|OU|AND|KEY)\\b|\\s*$)", "");
		return regex.match(line) ? regex.matchedPos().pos + regex.matched(1).length : -1;
	}
}
