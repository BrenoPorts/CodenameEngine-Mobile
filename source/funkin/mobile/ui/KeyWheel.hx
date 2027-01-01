package funkin.mobile.ui;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;

class KeyWheel extends FlxSpriteGroup
{
	public static inline var MIN_RADIUS:Float = 130;
	public static inline var MAX_RADIUS:Float = 260;
	public static inline var LABEL_SPACE:Float = 96;
	public static inline var LABEL_WIDTH:Int = 220;
	public static inline var MARGIN:Float = 50;
	public static inline var IDLE_ALPHA:Float = 0.75;

	public var selected(default, set):Int = -1;

	var labels:Array<FlxText> = [];

	public function new(names:Array<String>, centerX:Float, centerY:Float, camera:FlxCamera)
	{
		super();
		cameras = [camera];

		var radius = Math.max(MIN_RADIUS, Math.min(MAX_RADIUS, names.length * LABEL_SPACE / (Math.PI * 2)));
		var border = radius + MARGIN;
		centerX = Math.max(border, Math.min(FlxG.width - border, centerX));
		centerY = Math.max(border, Math.min(FlxG.height - border, centerY));
		for (index => name in names)
		{
			var angle = getAngle(index, names.length);
			var text = new FlxText(0, 0, LABEL_WIDTH, name);
			text.setFormat(Paths.font("vcr.ttf"), 36, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
			text.borderSize = 3;
			text.setPosition(centerX + Math.cos(angle) * radius - text.width / 2, centerY + Math.sin(angle) * radius - text.height / 2);
			text.alpha = IDLE_ALPHA;
			labels.push(text);
			add(text);
		}
		scrollFactor.set();
	}

	public static inline function getAngle(index:Int, count:Int):Float
		return index * Math.PI * 2 / count - Math.PI / 2;

	public static function pick(x:Float, y:Float, count:Int):Int
	{
		var step = Math.PI * 2 / count;
		var index = Math.round((Math.atan2(y, x) + Math.PI / 2) / step);
		return ((index % count) + count) % count;
	}

	function set_selected(value:Int):Int
	{
		if (value == selected)
			return value;
		for (index => label in labels)
		{
			var chosen = index == value;
			label.color = chosen ? 0xFFFFD84A : FlxColor.WHITE;
			label.alpha = chosen ? 1 : IDLE_ALPHA;
			label.scale.set(chosen ? 1.4 : 1, chosen ? 1.4 : 1);
		}
		return selected = value;
	}
}
