package funkin.mobile.system;

#if android
import androidmanager.content.Assets;
import androidmanager.content.FileManager;
import androidmanager.content.Storage;

class AndroidStorage
{
	public static function getPath(location:StorageLocation, ?subfolder:String):String
		return attempt(() -> Storage.getPath(location, subfolder), null);

	public static function isMounted():Bool
		return attempt(() -> Storage.available && Storage.writable, true);

	public static function isWritable(path:String):Bool
		return attempt(() -> Storage.isWritable(path), false);

	public static function createNoMedia(path:String):Bool
		return attempt(() -> Storage.createNoMedia(path), false);

	public static function getSize(path:String):Float
		return attempt(() -> Storage.getSize(path), -1);

	public static function openUri(uri:String, mimeType:String):Bool
		return attempt(() -> FileManager.openUri(uri, mimeType), false);

	public static function copyAsset(assetPath:String, targetPath:String):Bool
		return attempt(() -> Assets.copy(assetPath, targetPath), false);

	public static function getFreeSpace(path:String):Float
		return attempt(() -> {
			var space = Storage.getSpace(path);
			space == null ? -1 : space.available;
		}, -1);

	static function attempt<T>(action:Void->T, fallback:T):T
	{
		try
		{
			return action();
		}
		catch (e:Dynamic)
		{
			return fallback;
		}
	}
}
#end
