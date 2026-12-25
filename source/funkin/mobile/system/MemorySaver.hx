package funkin.mobile.system;

import flixel.FlxG;
import funkin.backend.utils.MemoryUtil;

class MemorySaver
{
	public static inline var TARGET_FREE_SPACE:Int = 40;
	public static inline var MINIMUM_FREE_SPACE:Int = 4 * 1024 * 1024;

	static var initialized:Bool = false;

	public static function init()
	{
		if (initialized)
			return;
		initialized = true;

		#if cpp
		untyped __global__.__hxcpp_set_target_free_space_percentage(TARGET_FREE_SPACE);
		untyped __global__.__hxcpp_set_minimum_free_space(MINIMUM_FREE_SPACE);
		#end

		FlxG.signals.focusLost.add(trim);
	}

	public static function trim()
	{
		try
		{
			MemoryUtil.clearMajor();
		}
		catch (_:Dynamic) {}
	}
}
