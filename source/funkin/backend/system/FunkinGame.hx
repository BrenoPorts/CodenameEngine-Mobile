package funkin.backend.system;

import funkin.options.PlayerSettings;
import flixel.input.keyboard.FlxKey;
import flixel.FlxGame;
import flixel.FlxG;
import funkin.backend.system.modules.AntiCrash;
import funkin.backend.system.modules.AntiCrashSession;
import funkin.backend.system.modules.CrashHandler;
import openfl.events.KeyboardEvent;
import openfl.events.Event;

class FunkinGame extends FlxGame {
	var skipNextTickUpdate:Bool = false;
	var manualPause:Bool = false; //fake autopause

	public override function switchState() {
		AntiCrashSession.mark("switching state");
		var attempts = 0;
		while (true) {
			try {
				super.switchState();
				break;
			} catch (e:Dynamic) {
				var failed = _state;
				attempts++;
				var handled = attempts <= 3 && AntiCrash.handleStateCreateError(e, failed);
				try {
					if (failed != null && failed.members != null) failed.destroy();
				} catch (_:Dynamic) {}
				_state = new flixel.FlxState();
				if (!handled || _nextState == null)
					throw e;
			}
		}
		// draw once to put all images in gpu then put the last update time to now to prevent lag spikes or whatever
		draw();
		ticks = getTicks();
		skipNextTickUpdate = true;
	}

	override function resizeGame(width:Int, height:Int):Void {
		if (_state == null) {
			FlxG.resizeGame(width, height);
			return;
		}
		try {
			super.resizeGame(width, height);
		} catch (e:Dynamic) {
			AntiCrash.isolate(e, "resize", _state);
		}
	}

	override function update(deltaTime:Float):Void {
		if (_state == null) {
			if (_nextState != null)
				switchState();
			return;
		}
		super.update(deltaTime);
	}

	var __skipNextFullscreenToggle:Bool = false;
	override function __enterFrame(deltaTime:Float) {
		// The state that threw must not update again, or it throws on every frame.
		if (CrashHandler.blocking) {
			ticks = getTicks();
			try {
				draw();
			} catch (_:Dynamic) {}
			return;
		}
		if (skipNextTickUpdate != (skipNextTickUpdate = false)) ticks = getTicks();
		if (manualPause) {
			var prevAutoPause = FlxG.autoPause;
			FlxG.autoPause = true;
			super.__enterFrame(deltaTime);
			FlxG.autoPause = prevAutoPause;
			draw();
			return;
		}
		super.__enterFrame(deltaTime);
	}

	override function step(deltaTime:Float) {
		try {
			super.step(deltaTime);
		} catch (e:Dynamic) {
			AntiCrash.handleError(e, "update");
		}
		#if desktop
		#if FLX_RECORD
		if (replaying) return;
		#end

		// Toggling fullscreen tends to call __enterFrame for resizing, so do a debounce
		if (__skipNextFullscreenToggle) __skipNextFullscreenToggle = false;
		else if (funkin.options.PlayerSettings.solo.controls.FULLSCREEN) {
			__skipNextFullscreenToggle = true;
			FlxG.fullscreen = !FlxG.fullscreen;
		}
		#end
	}

	override function draw():Void {
		if (_state == null)
			return;
		try {
			super.draw();
		} catch (e:Dynamic) {
			try {
				FlxG.cameras.unlock();
			} catch (_:Dynamic) {}
			AntiCrash.handleError(e, "draw");
		}
	}

	override public function onFocus(_):Void {
		if (manualPause) return;
		super.onFocus(_);
	}

	override public function onFocusLost(event:Event):Void {
		if (manualPause) return;
		super.onFocusLost(event);
	}

	public function toggleManualPause() {
		var prevAutoPause = FlxG.autoPause;
		FlxG.autoPause = true;

		if (!manualPause) {
			onFocusLost(null);
			manualPause = true;
		} else {
			manualPause = false;
			onFocus(null);
		}
		FlxG.autoPause = prevAutoPause;
	}
}
