package funkin.mobile.system;

import flixel.FlxG;
import funkin.mobile.input.ExternalInput;
#if (android || ios)
import extension.haptics.Haptic;
import extension.haptics.HapticGamepad;
import extension.haptics.HapticPattern;
import extension.haptics.HapticPriority;
#end

class Haptics
{
	public static inline var MODE_NONE:String = "None";
	public static inline var MODE_NOTES:String = "Only Notes";
	public static inline var MODE_ALL:String = "All";
	public static var MODES:Array<String> = [MODE_NONE, MODE_NOTES, MODE_ALL];

	public static inline var MIN_INTENSITY:Float = 0.1;
	public static inline var MAX_INTENSITY:Float = 5;

	public static inline var MIN_INTERVAL:Float = 0.035;
	public static inline var HOLD_INTERVAL:Float = 0.09;
	public static inline var MISS_INTERVAL:Float = 0.15;
	public static inline var MIN_GAMEPAD_DURATION:Float = 0.06;

	static inline var SOFT_TICK:Int = 8;
	static inline var TICK:Int = 7;
	static inline var CLICK:Int = 1;
	static inline var THUD:Int = 2;

	public static var enabled(get, never):Bool;
	public static var notesEnabled(get, never):Bool;
	public static var menusEnabled(get, never):Bool;
	public static var intensity(get, never):Float;
	public static var supported(default, null):Bool = false;

	static var initialized:Bool = false;
	static var amplitudeControl:Bool = false;
	static var primitives:Map<Int, Bool> = [];

	static function get_enabled():Bool
		return #if mobile Options.hapticsMode != MODE_NONE #else false #end;

	static function get_notesEnabled():Bool
		return #if mobile Options.hapticsMode == MODE_NOTES || Options.hapticsMode == MODE_ALL #else false #end;

	static function get_menusEnabled():Bool
		return #if mobile Options.hapticsMode == MODE_ALL #else false #end;

	static function get_intensity():Float
		return #if mobile Math.max(MIN_INTENSITY, Math.min(MAX_INTENSITY, Options.hapticsIntensity)) #else 0 #end;

	public static function init()
	{
		if (initialized)
			return;
		initialized = true;
		#if (android || ios)
		attempt(() -> {
			Haptic.initialize();
			supported = Haptic.isSupported();
			amplitudeControl = supported && Haptic.hasAmplitudeControl();
			#if android
			for (primitive in [SOFT_TICK, TICK, CLICK, THUD])
				primitives.set(primitive, supported && Haptic.isPrimitiveSupported(primitive));
			#end
		});
		FlxG.signals.focusLost.add(cancel);
		#end
	}

	public static function select()
		if (menusEnabled)
			effect(TICK, 0.4, 8, 0.8);

	public static function light()
		if (menusEnabled)
			effect(TICK, 0.6, 12, 0.7);

	public static function medium()
		if (menusEnabled)
			effect(CLICK, 0.7, 22, 0.6);

	public static function heavy()
		if (menusEnabled)
			effect(THUD, 1, 45, 0.3);

	public static function confirm()
	{
		#if (android || ios)
		if (menusEnabled)
			pattern(new HapticPattern().tap(0.55, 0.6, 0.02).pause(0.06).tap(0.9, 0.8, 0.03), HapticPriority.NORMAL);
		#end
	}

	public static function noteHit(rating:String = "sick")
	{
		if (!notesEnabled)
			return;
		switch (rating)
		{
			case "good":
				effect(TICK, 0.45, 9, 0.7, true);
			case "bad" | "shit":
				effect(SOFT_TICK, 0.35, 8, 0.3, true);
			default:
				effect(CLICK, 0.4, 10, 0.8, true);
		}
	}

	public static function hold()
	{
		#if (android || ios)
		if (notesEnabled && Haptic.throttled("hold", HOLD_INTERVAL))
			effect(SOFT_TICK, 0.25, 8, 0.2, true);
		#end
	}

	public static function miss()
	{
		#if (android || ios)
		if (notesEnabled && Haptic.throttled("miss", MISS_INTERVAL))
			pattern(new HapticPattern().buzz(0.04, 0.85, 0.2).pause(0.03).buzz(0.03, 0.5, 0.1), HapticPriority.HIGH);
		#end
	}

	public static function countdown(go:Bool = false)
	{
		if (!notesEnabled)
			return;
		if (go)
			effect(THUD, 0.9, 40, 0.5);
		else
			effect(CLICK, 0.6, 18, 0.6);
	}

	public static function death()
	{
		#if (android || ios)
		if (notesEnabled)
			pattern(new HapticPattern().tap(1, 1, 0.04).ramp(0.4, 0.9, 0.1, 0.15, 8), HapticPriority.CRITICAL);
		#end
	}

	public static function preview()
	{
		#if (android || ios)
		if (enabled)
			pattern(new HapticPattern().buzz(0.04, 0.6, 0.6), HapticPriority.HIGH);
		#end
	}

	public static function menu(duration:Int, strength:Float = 1)
		if (menusEnabled)
			vibrate(duration, strength);

	public static function note(duration:Int, strength:Float = 1)
		if (notesEnabled)
			vibrate(duration, strength);

	public static function vibrate(duration:Int, strength:Float = 1, force:Bool = false)
	{
		#if (android || ios)
		if (!enabled || duration <= 0 || strength <= 0)
			return;
		if (!force && !Haptic.throttled("any", MIN_INTERVAL))
			return;
		var priority = force ? HapticPriority.HIGH : HapticPriority.NORMAL;
		request(priority, duration / 1000, () -> oneShot(duration, strength * intensity, 0.5));
		#end
	}

	public static function cancel()
	{
		#if (android || ios)
		if (!initialized)
			return;
		attempt(() -> {
			HapticPriority.release();
			Haptic.cancel();
		});
		#end
	}

	static function effect(primitive:Int, strength:Float, duration:Int, sharpness:Float, isNote:Bool = false)
	{
		#if (android || ios)
		if (!Haptic.throttled("any", MIN_INTERVAL))
			return;
		var amount = strength * intensity;
		request(isNote ? HapticPriority.LOW : HapticPriority.NORMAL, duration / 1000, () -> {
			#if android
			if (!usesGamepad() && amount <= 1 && primitives.get(primitive) == true)
			{
				Haptic.primitive(primitive, amount);
				return;
			}
			#end
			oneShot(duration, amount, sharpness);
		});
		#end
	}

	#if (android || ios)
	static function pattern(pattern:HapticPattern, priority:Int)
	{
		var amount = intensity;
		pattern.scale(amount);
		if (amount > 1)
			pattern.stretch(Math.min(2, Math.sqrt(amount)));
		request(priority, pattern.length, () -> {
			if (usesGamepad())
				HapticGamepad.play(pattern);
			else if (supported)
				pattern.play();
		});
	}

	static function oneShot(duration:Int, amount:Float, sharpness:Float)
	{
		var length = Math.min(duration * Math.max(1, Math.sqrt(amount)), duration * 3) / 1000;
		var amplitude = Math.min(1, amount);
		if (usesGamepad())
		{
			HapticGamepad.oneShot(Math.max(MIN_GAMEPAD_DURATION, length), amplitude, sharpness);
			return;
		}
		if (!supported)
			return;
		#if android
		if (!amplitudeControl)
			length *= amplitude;
		#end
		Haptic.vibrateOneShot(Math.max(0.001, length), amplitude, sharpness);
	}

	static function usesGamepad():Bool
		return ExternalInput.touchDisabled && ExternalInput.hasGamepad();

	static function request(priority:Int, duration:Float, play:Void->Void)
	{
		init();
		attempt(() -> HapticPriority.request(priority, duration, play));
	}

	static function attempt(action:Void->Void)
	{
		try
		{
			action();
		}
		catch (_:Dynamic) {}
	}
	#end
}
