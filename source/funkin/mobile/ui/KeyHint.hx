package funkin.mobile.ui;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.mobile.input.ExternalInput;

class KeyHint extends FlxSpriteGroup
{
	public static inline var SHOW_TIME:Float = 4;
	public static inline var FADE_TIME:Float = 0.5;
	public static inline var TOP:Float = 130;

	var timer:Float = 0;

	public function new(zones:Array<FlxKey>, keys:Array<String>, camera:FlxCamera)
	{
		super();
		cameras = [camera];

		var column = FlxG.width / Math.max(1, zones.length);
		for (index => key in zones)
			addText(index * column, column, 36, TU.translate("mobile.gestures.zone", [key.toString()], "Tap here: {0}"));

		if (keys.length == 1)
			addText(0, FlxG.width, 32, TU.translate("mobile.gestures.hold", [keys[0]], "Hold: {0}"));
		else if (keys.length > 1)
			addText(0, FlxG.width, 32, TU.translate("mobile.gestures.wheel", [keys.join(", ")], "Hold and slide: {0}"));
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
