package funkin.mobile.ui;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import funkin.mobile.input.ExternalInput;
import funkin.mobile.input.TouchUtil;

class KeyButton extends MobileButton
{
	public static inline var SIZE:Int = 104;
	public static inline var CORNER:Int = 28;
	public static inline var IDLE_ALPHA:Float = 0.35;
	public static inline var PRESSED_ALPHA:Float = 0.8;

	public var key(default, null):FlxKey;
	public var held(default, null):Bool = false;

	var label:FlxText;
	var touchID:Null<Int> = null;

	public function new(key:FlxKey, x:Float, y:Float, camera:FlxCamera)
	{
		super(x, y, null, null, 1);
		this.key = key;
		cameras = [camera];

		makeGraphic(SIZE, SIZE, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRoundRect(this, 3, 3, SIZE - 6, SIZE - 6, CORNER, CORNER, 0xFF202028, {thickness: 5, color: FlxColor.WHITE});
		updateHitbox();
		alpha = IDLE_ALPHA;

		var name = key.toString();
		label = new FlxText(0, 0, SIZE, name, name.length > 3 ? 26 : 44);
		label.setFormat(Paths.font("vcr.ttf"), name.length > 3 ? 26 : 44, FlxColor.WHITE, CENTER);
		label.scrollFactor.set();
		label.cameras = cameras;
	}

	public function refreshHeld():Bool
	{
		var wasHeld = held;
		held = false;
		if (!enabled || !exists || !visible || ExternalInput.touchDisabled)
		{
			touchID = null;
			return false;
		}

		#if FLX_TOUCH
		var camera = getDefaultCamera();
		var point = FlxPoint.get();
		var stillDown = false;
		for (touch in FlxG.touches.list)
		{
			if (touchID == touch.touchPointID && touch.pressed)
				stillDown = held = true;
			else if ((touch.justPressed || TouchUtil.isQuickTap(touch)) && touchHits(touch.getWorldPosition(camera, point), camera))
			{
				held = true;
				if (touch.pressed)
				{
					touchID = touch.touchPointID;
					stillDown = true;
				}
			}
		}
		if (!stillDown)
			touchID = null;
		point.put();
		#end
		if (held && !wasHeld)
			funkin.mobile.system.Haptics.light();
		return held;
	}

	override function draw()
	{
		if (ExternalInput.touchDisabled)
			return;
		alpha = held ? PRESSED_ALPHA : IDLE_ALPHA;
		super.draw();
		label.setPosition(x, y + (height - label.height) / 2);
		label.alpha = held ? 1 : 0.7;
		label.draw();
	}

	override function destroy()
	{
		label = flixel.util.FlxDestroyUtil.destroy(label);
		super.destroy();
	}
}
