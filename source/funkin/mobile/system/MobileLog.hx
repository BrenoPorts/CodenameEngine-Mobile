package funkin.mobile.system;

#if sys
import sys.io.File;
import sys.io.FileOutput;
import sys.thread.Mutex;
#end

class MobileLog
{
	public static var enabled:Bool = true;

	#if sys
	static var output:FileOutput = null;
	static var failed:Bool = false;
	static var mutex:Mutex = new Mutex();
	#end

	public static function getLogPath():String
		return funkin.backend.utils.StorageUtil.storageDirectory + "logs/latest.log";

	public static function write(line:String)
	{
		#if sys
		if (!enabled || failed)
			return;

		mutex.acquire();
		try
		{
			if (output == null)
			{
				var folder = funkin.backend.utils.StorageUtil.storageDirectory + "logs";
				funkin.backend.utils.StorageUtil.createDirectory(folder);
				var path = getLogPath();
				try
				{
					if (sys.FileSystem.exists(path))
					{
						var previous = folder + "/previous.log";
						if (sys.FileSystem.exists(previous))
							sys.FileSystem.deleteFile(previous);
						sys.FileSystem.rename(path, previous);
					}
				}
				catch (_:Dynamic) {}
				output = File.write(path, false);
			}
			output.writeString(line + "\n");
			output.flush();
		}
		catch (e:Dynamic)
		{
			failed = true;
		}
		mutex.release();
		#end
	}
}
