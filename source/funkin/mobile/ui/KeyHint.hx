package funkin.mobile.ui;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.mobile.input.ExternalInput;
import funkin.mobile.input.PCInput.TouchGesture;

class KeyHint extends FlxSpriteGroup
{
	public static inline var SHOW_TIME:Float = 4;
	public static inline var FADE_TIME:Float = 0.5;
	public static inline var TOP:Float = 130;

	static final DIRECTIONS:Array<String> = ["tap", "up", "down", "left", "right"];
	static final DEFAULTS:Array<String> = ["{0}-finger tap: {1}", "{0} fingers up: {1}", "{0} fingers down: {1}", "{0} fingers left: {1}", "{0} fingers right: {1}"];

	var timer:Float = 0;

	public function new(zones:Array<FlxKey>, gestures:Array<TouchGesture>, camera:FlxCamera)
	{
		super();
		cameras = [camera];

		var column = FlxG.width / Math.max(1, zones.length);
		for (index => key in zones)
			addText(index * column, column, 36, TU.translate("mobile.gestures.zone", [key.toString()], "Tap here: {0}"));

		if (gestures.length > 0)
			addText(0, FlxG.width, 28, [
				for (gesture in gestures)
					TU.translate("mobile.gestures." + DIRECTIONS[gesture.direction], [gesture.fingers, gesture.keys[0].toString()], DEFAULTS[gesture.direction])
			].join("\n"));
		scrollFactor.set();
	}

	function addText(x:Float, width:Float, size:Int, content:String)
	{
		var text = new FlxText(x, TOP, width, content);
		text.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
		text.borderSize = 2;
		add(text);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		timer += elapsed;
		alpha = Math.max(0, Math.min(1, (SHOW_TIME + FADE_TIME - timer) / FADE_TIME));
		if (timer >= SHOW_TIME + FADE_TIME)
			kill();
	}

	override function draw()
	{
		if (!ExternalInput.touchDisabled)
			super.draw();
	}
}
