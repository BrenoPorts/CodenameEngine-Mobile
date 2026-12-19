package funkin.mobile;

import flixel.FlxG;
import flixel.FlxState;
import flixel.text.FlxText;
import funkin.backend.system.MainState;
import funkin.backend.utils.StorageUtil;
import funkin.mobile.TouchUtil;

class StoragePermissionState extends FlxState
{
	var infoText:FlxText;
	var checkTimer:Float = 0;
	var requested:Bool = false;
	var leftApp:Bool = false;
	var done:Bool = false;
	var waitingRetry:Bool = false;

	static inline var INFO_MESSAGE:String = "Codename Engine keeps its mods in the .CodenameEngine folder.\nAllow \"All files access\" to continue.";
	static inline var RETRY_MESSAGE:String = "Codename Engine needs \"All files access\" to use the .CodenameEngine folder.\nTap the screen to try again.";

	override function create()
	{
		super.create();

		infoText = new FlxText(40, 0, FlxG.width - 80, INFO_MESSAGE, 28);
		infoText.alignment = CENTER;
		infoText.screenCenter(Y);
		add(infoText);

		FlxG.signals.focusLost.add(onAppHidden);
		FlxG.signals.focusGained.add(onAppShown);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (done)
			return;

		if (waitingRetry && (TouchUtil.justPressed || FlxG.keys.justPressed.ANY))
		{
			waitingRetry = false;
			requested = false;
			leftApp = false;
			setInfo(INFO_MESSAGE);
		}

		if (!requested && !waitingRetry)
		{
			requested = true;
			StorageUtil.requestStoragePermission((granted:Bool) -> if (granted) finish() else showRetry());
		}

		checkTimer -= elapsed;
		if (checkTimer <= 0)
		{
			checkTimer = 0.5;
			if (StorageUtil.hasStoragePermission())
				finish();
		}
	}

	function onAppHidden()
		leftApp = true;

	function onAppShown()
	{
		if (done || !leftApp)
			return;
		leftApp = false;
		if (StorageUtil.hasStoragePermission())
			finish();
		else
			showRetry();
	}

	function showRetry()
	{
		if (done || StorageUtil.hasStoragePermission())
			return;
		waitingRetry = true;
		setInfo(RETRY_MESSAGE);
	}

	function setInfo(text:String)
	{
		infoText.text = text;
		infoText.screenCenter(Y);
	}

	function finish()
	{
		if (done)
			return;
		done = true;
		StorageUtil.onPermissionResult(true);
		if (CopyState.needsCopy())
			FlxG.switchState(new CopyState());
		else
			FlxG.switchState(new MainState());
	}

	override function destroy()
	{
		FlxG.signals.focusLost.remove(onAppHidden);
		FlxG.signals.focusGained.remove(onAppShown);
		super.destroy();
	}
}
