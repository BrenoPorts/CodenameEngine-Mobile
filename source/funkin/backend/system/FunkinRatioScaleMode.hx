package funkin.backend.system;

import flixel.system.scaleModes.RatioScaleMode;

class FunkinRatioScaleMode extends RatioScaleMode {
	@:isVar public var width(get, set):Null<Int> = null;
	@:isVar public var height(get, set):Null<Int> = null;

	override public function onMeasure(Width:Int, Height:Int):Void
	{
		if (isFullScreenStyle() && Width > 0 && Height > 0)
		{
			var targetWidth:Int = width;
			var targetHeight:Int = height;
			if (Width / Height >= width / height)
				targetWidth = Math.round(height * Width / Height);
			else
				targetHeight = Math.round(width * Height / Width);

			var oldWidth:Int = FlxG.width;
			var oldHeight:Int = FlxG.height;
			@:privateAccess {
				FlxG.width = targetWidth;
				FlxG.height = targetHeight;
			}
			for (camera in FlxG.cameras.list)
			{
				if (camera == null || !isFullCamera(camera, oldWidth, oldHeight))
					continue;
				camera.width = targetWidth;
				camera.height = targetHeight;
			}
			gameSize.set(Width, Height);
			updateDeviceSize(Width, Height);
			updateScaleOffset();
			updateGamePosition();
			return;
		}
		super.onMeasure(Width, Height);
	}

	public override function updateGameSize(Width:Int, Height:Int):Void
	{
		var ratio:Float = width / height;
		var realRatio:Float = Width / Height;

		var scaleY:Bool = realRatio < ratio;
		if (fillScreen)
		{
			scaleY = !scaleY;
		}

		var targetWidth:Int = width;
		var targetHeight:Int = height;

		if (scaleY)
		{
			gameSize.x = Width;
			gameSize.y = Math.floor(gameSize.x / ratio);
		}
		else
		{
			gameSize.y = Height;
			gameSize.x = Math.floor(gameSize.y * ratio);
		}

		@:privateAccess {

			for(c in FlxG.cameras.list) {
				if (c != null && isFullCamera(c, FlxG.width, FlxG.height)) {
					c.width = targetWidth;
					c.height = targetHeight;
				}
			}

			FlxG.width = targetWidth;
			FlxG.height = targetHeight;
		}
	}

	static inline function isFullCamera(camera:flixel.FlxCamera, oldWidth:Int, oldHeight:Int):Bool
		return camera.x == 0 && camera.y == 0 && ((camera.width == oldWidth && camera.height == oldHeight) || (camera.width == FlxG.initialWidth && camera.height == FlxG.initialHeight));

	public static inline var AUTO_FULL_RATIO:Float = 1.85;

	public static function isFullScreenStyle():Bool {
		#if mobile
		return switch (Options.screenStyle) {
			case "Full": true;
			case "Original": false;
			default: isWideDevice();
		}
		#else
		return false;
		#end
	}

	public static function isWideDevice():Bool {
		var stage = openfl.Lib.current.stage;
		if (stage == null || stage.stageWidth <= 0 || stage.stageHeight <= 0) return false;
		var longSide:Float = Math.max(stage.stageWidth, stage.stageHeight);
		var shortSide:Float = Math.min(stage.stageWidth, stage.stageHeight);
		return longSide / shortSide >= AUTO_FULL_RATIO;
	}

	public static function refresh() {
		@:privateAccess
		if (FlxG.game != null) FlxG.game.onResize(null);
		funkin.backend.utils.ScreenUtil.adaptState(FlxG.state);
	}

	public function resetSize() {
		width = null;
		height = null;
	}
	private inline function get_width():Null<Int>
		return this.width == null ? FlxG.initialWidth : this.width;
	private inline function get_height():Null<Int>
		return this.height == null ? FlxG.initialHeight : this.height;
	private inline function set_width(v:Null<Int>):Null<Int> {
		this.width = v;
		@:privateAccess
		FlxG.game.onResize(null);
		return v;
	}
	private inline function set_height(v:Null<Int>):Null<Int> {
		this.height = v;
		@:privateAccess
		FlxG.game.onResize(null);
		return v;
	}
}