package funkin.mobile.ui;

#if (mobile && MOD_SUPPORT)
import flixel.FlxG;
import flixel.FlxState;
import funkin.backend.assets.ModsFolder;
import funkin.menus.MainMenuState;
import funkin.menus.ModSwitchMenu;
import funkin.menus.TitleState;
import funkin.mobile.input.ScriptInputInfo;

class ModsMenuButton
{
	static final MENU_NAMES:Array<String> = ["menu", "menustate", "custommenu", "custommenustate"];

	static var watching:Bool = false;
	static var initialized:Bool = false;
	static var menuRequested:Bool = false;
	static var knownMenus:Array<String> = [];

	static var owner:FlxState = null;
	static var ownerIsMenu:Bool = false;
	static var button:MobileButton = null;

	public static function watchRedirects()
	{
		if (watching)
			return;
		watching = true;
		FlxG.signals.preStateSwitch.add(onPreStateSwitch);
	}

	public static function init()
	{
		if (initialized)
			return;
		initialized = true;
		FlxG.signals.preUpdate.add(onPreUpdate);
		ModsFolder.onModSwitch.add((_) -> knownMenus = []);
	}

	public static function isMainMenu(state:FlxState):Bool
	{
		if (state == null)
			return false;
		if (state != owner)
			changeOwner(state);
		return ownerIsMenu;
	}

	static function onPreStateSwitch()
	{
		var requested:Dynamic = @:privateAccess FlxG.game._requestedState;
		menuRequested = requested is MainMenuState;
	}

	static function changeOwner(state:FlxState)
	{
		owner = state;
		button = null;
		ownerIsMenu = detectMenu(state);
		menuRequested = false;
	}

	static function detectMenu(state:FlxState):Bool
	{
		if (!(state is MusicBeatState) || (state is PlayState) || (state is TitleState) || (state is funkin.editors.ui.UIState))
			return false;

		var menu:MusicBeatState = cast state;
		var info = new ScriptInputInfo();
		info.scan(menu.stateScripts);
		if (info.ownModsButton)
			return false;
		if (state is MainMenuState)
			return true;

		var className = Type.getClassName(Type.getClass(state));
		var key = '$className:${menu.scriptName}';
		if (menuRequested && !knownMenus.contains(key))
			knownMenus.push(key);
		if (knownMenus.contains(key) || info.modsMenu)
			return true;

		var name = menu.scriptName != null ? menu.scriptName : className;
		if (Flags.MOD_REDIRECT_STATES.get("MainMenuState") == name)
			return true;
		name = name.substr(Std.int(Math.max(name.lastIndexOf("/"), name.lastIndexOf("."))) + 1).toLowerCase();
		name = ~/[^a-z]/g.replace(name, "");
		return name.indexOf("mainmenu") >= 0 || MENU_NAMES.contains(name);
	}

	static function onPreUpdate()
	{
		var state = FlxG.state;
		if (state == null || state.members == null || state.subState != null || !isMainMenu(state))
			return;

		var menu:MusicBeatState = cast state;
		showButton(menu);
		if (button.isTouched(true) && !isLeaving(menu))
			openModsMenu(menu);
	}

	static function showButton(menu:MusicBeatState)
	{
		var camera = menu.createMobileCamera();
		if (button == null || button.scale == null)
			button = MobileButton.createMods(camera);
		if (!menu.members.contains(button))
			menu.add(button);
		button.exists = button.alive = button.active = button.visible = button.enabled = true;

		var cameras = FlxG.cameras.list;
		if (cameras[cameras.length - 1] != camera)
		{
			if (cameras.contains(camera))
				FlxG.cameras.remove(camera, false);
			FlxG.cameras.add(camera, false);
		}
	}

	static function isLeaving(menu:MusicBeatState):Bool
	{
		if (!(menu is MainMenuState))
			return false;
		var scripts = ScriptInputInfo.count(menu.stateScripts);
		return scripts == 0 && @:privateAccess (cast menu : MainMenuState).selectedSomethin;
	}

	static function openModsMenu(menu:MusicBeatState)
	{
		#if FLX_MOUSE
		@:privateAccess FlxG.mouse._leftButton.reset();
		#end
		menu.persistentUpdate = false;
		menu.persistentDraw = true;
		menu.openSubState(new ModSwitchMenu());
	}
}
#end
