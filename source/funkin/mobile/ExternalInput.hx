package funkin.mobile;

import flixel.FlxG;

class ExternalInput
{
	public static var connected(get, never):Bool;

	static var keyboardUsed:Bool = false;
	static var initialized:Bool = false;

	public static function init()
	{
		if (initialized)
			return;
		initialized = true;
		#if (ios && FLX_KEYBOARD)
		FlxG.signals.postUpdate.add(() -> if (!keyboardUsed && FlxG.keys.justPressed.ANY) keyboardUsed = true);
		#end
	}

	public static function hasGamepad():Bool
	{
		#if FLX_GAMEPAD
		return FlxG.gamepads.numActiveGamepads > 0;
		#else
		return false;
		#end
	}

	public static function hasKeyboard():Bool
	{
		#if android
		try
		{
			return androidmanager.view.Input.physicalKeyboard;
		}
		catch (_:Dynamic)
		{
			return false;
		}
		#elseif ios
		return keyboardUsed;
		#elseif mobile
		return false;
		#else
		return true;
		#end
	}

	static function get_connected():Bool
		return hasGamepad() || hasKeyboard();
}
