package funkin.provider;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.res.AssetFileDescriptor;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.graphics.Point;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsContract.Root;
import android.provider.DocumentsProvider;
import android.webkit.MimeTypeMap;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.Collections;
import java.util.LinkedList;

public class DataFolderProvider extends DocumentsProvider
{
	private static final String SUMMARY = "Data Folder";
	private static final int MAX_SEARCH_RESULTS = 50;

	private static File baseDir;
	private static String baseDirPath;

	private static final String[] DEFAULT_ROOT_PROJECTION = new String[] {
		Root.COLUMN_ROOT_ID,
		Root.COLUMN_MIME_TYPES,
		Root.COLUMN_FLAGS,
		Root.COLUMN_ICON,
		Root.COLUMN_TITLE,
		Root.COLUMN_SUMMARY,
		Root.COLUMN_DOCUMENT_ID,
		Root.COLUMN_AVAILABLE_BYTES
	};

	private static final String[] DEFAULT_DOCUMENT_PROJECTION = new String[] {
		Document.COLUMN_DOCUMENT_ID,
		Document.COLUMN_MIME_TYPE,
		Document.COLUMN_DISPLAY_NAME,
		Document.COLUMN_LAST_MODIFIED,
		Document.COLUMN_FLAGS,
		Document.COLUMN_SIZE
	};

	@Override
	public boolean onCreate()
	{
		baseDir = getContext().getExternalFilesDir(null);
		if (baseDir == null)
			baseDir = getContext().getFilesDir();
		if (baseDir == null)
			return false;
		try
		{
			baseDirPath = baseDir.getCanonicalPath();
		}
		catch (IOException e)
		{
			baseDirPath = baseDir.getAbsolutePath();
		}
		return true;
	}

	@Override
	public Cursor queryRoots(String[] projection)
	{
		final MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_ROOT_PROJECTION);
		if (baseDir == null)
			return result;

		final Context context = getContext();
		final ApplicationInfo info = context.getApplicationInfo();
		final MatrixCursor.RowBuilder row = result.newRow();
		row.add(Root.COLUMN_ROOT_ID, getDocIdForFile(baseDir));
		row.add(Root.COLUMN_DOCUMENT_ID, getDocIdForFile(baseDir));
		row.add(Root.COLUMN_SUMMARY, SUMMARY);
		row.add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE | Root.FLAG_SUPPORTS_SEARCH | Root.FLAG_SUPPORTS_IS_CHILD);
		row.add(Root.COLUMN_TITLE, info.loadLabel(context.getPackageManager()).toString());
		row.add(Root.COLUMN_MIME_TYPES, "*/*");
		row.add(Root.COLUMN_AVAILABLE_BYTES, baseDir.getFreeSpace());
		row.add(Root.COLUMN_ICON, info.icon);
		return result;
	}

	@Override
	public Cursor queryDocument(String documentId, String[] projection) throws FileNotFoundException
	{
		final MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_DOCUMENT_PROJECTION);
		includeFile(result, documentId, null);
		return result;
	}

	@Override
	public Cursor queryChildDocuments(String parentDocumentId, String[] projection, String sortOrder) throws FileNotFoundException
	{
		final MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_DOCUMENT_PROJECTION);
		final File parent = getFileForDocId(parentDocumentId);
		File[] children;
		try
		{
			children = parent.listFiles();
		}
		catch (SecurityException e)
		{
			children = null;
		}
		if (children != null)
			for (File file : children)
				includeFile(result, null, file);
		return result;
	}

	@Override
	public ParcelFileDescriptor openDocument(String documentId, String mode, CancellationSignal signal) throws FileNotFoundException
	{
		return ParcelFileDescriptor.open(getFileForDocId(documentId), ParcelFileDescriptor.parseMode(mode));
	}

	@Override
	public AssetFileDescriptor openDocumentThumbnail(String documentId, Point sizeHint, CancellationSignal signal) throws FileNotFoundException
	{
		final File file = getFileForDocId(documentId);
		final ParcelFileDescriptor pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
		return new AssetFileDescriptor(pfd, 0, file.length());
	}

	@Override
	public String createDocument(String parentDocumentId, String mimeType, String displayName) throws FileNotFoundException
	{
		final File parent = getFileForDocId(parentDocumentId);
		File newFile = new File(parent, displayName);
		int suffix = 2;
		while (newFile.exists())
			newFile = new File(parent, displayName + " (" + suffix++ + ")");
		try
		{
			final boolean created = Document.MIME_TYPE_DIR.equals(mimeType) ? newFile.mkdir() : newFile.createNewFile();
			if (!created)
				throw new FileNotFoundException("Failed to create " + newFile.getPath());
		}
		catch (IOException e)
		{
			throw new FileNotFoundException("Failed to create " + newFile.getPath());
		}
		return getDocIdForFile(newFile);
	}

	@Override
	public String renameDocument(String documentId, String displayName) throws FileNotFoundException
	{
		final File file = getFileForDocId(documentId);
		final File target = new File(file.getParentFile(), displayName);
		if (target.exists() || !file.renameTo(target))
			throw new FileNotFoundException("Failed to rename " + documentId);
		return getDocIdForFile(target);
	}

	@Override
	public void deleteDocument(String documentId) throws FileNotFoundException
	{
		if (!deleteRecursive(getFileForDocId(documentId)))
			throw new FileNotFoundException("Failed to delete " + documentId);
	}

	@Override
	public String getDocumentType(String documentId) throws FileNotFoundException
	{
		return getMimeType(getFileForDocId(documentId));
	}

	@Override
	public Cursor querySearchDocuments(String rootId, String query, String[] projection) throws FileNotFoundException
	{
		final MatrixCursor result = new MatrixCursor(projection != null ? projection : DEFAULT_DOCUMENT_PROJECTION);
		final LinkedList<File> pending = new LinkedList<>();
		final String lowerQuery = query.toLowerCase();
		pending.add(getFileForDocId(rootId));
		while (!pending.isEmpty() && result.getCount() < MAX_SEARCH_RESULTS)
		{
			final File file = pending.removeFirst();
			if (!isInsideBase(file))
				continue;
			if (file.isDirectory())
			{
				final File[] children = file.listFiles();
				if (children != null)
					Collections.addAll(pending, children);
			}
			else if (file.getName().toLowerCase().contains(lowerQuery))
			{
				includeFile(result, null, file);
			}
		}
		return result;
	}

	@Override
	public boolean isChildDocument(String parentDocumentId, String documentId)
	{
		try
		{
			final File parent = getFileForDocId(parentDocumentId).getCanonicalFile();
			final File child = getFileForDocId(documentId).getCanonicalFile();
			return child.getPath().startsWith(parent.getPath() + "/");
		}
		catch (IOException e)
		{
			return false;
		}
	}

	private static boolean isInsideBase(File file)
	{
		try
		{
			return file.getCanonicalPath().startsWith(baseDirPath);
		}
		catch (IOException e)
		{
			return false;
		}
	}

	private static boolean deleteRecursive(File file)
	{
		if (file.isDirectory())
		{
			final File[] children = file.listFiles();
			if (children != null)
				for (File child : children)
					if (!deleteRecursive(child))
						return false;
		}
		return file.delete();
	}

	private static String getDocIdForFile(File file)
	{
		return file.getAbsolutePath();
	}

	private static File getFileForDocId(String docId) throws FileNotFoundException
	{
		if (baseDir == null)
			throw new FileNotFoundException("Data folder is not available");
		final File file = (docId == null || docId.isEmpty()) ? baseDir : new File(docId);
		if (!isInsideBase(file))
			throw new FileNotFoundException(docId + " is outside the data folder");
		if (!file.exists())
			throw new FileNotFoundException(file.getAbsolutePath() + " not found");
		return file;
	}

	private static String getMimeType(File file)
	{
		if (file == null || file.isDirectory())
			return Document.MIME_TYPE_DIR;
		final String name = file.getName();
		final int dot = name.lastIndexOf('.');
		if (dot >= 0)
		{
			final String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase());
			if (mime != null)
				return mime;
		}
		return "application/octet-stream";
	}

	private void includeFile(MatrixCursor result, String docId, File file) throws FileNotFoundException
	{
		if (docId == null)
			docId = getDocIdForFile(file);
		else
			file = getFileForDocId(docId);

		int flags = 0;
		if (file.isDirectory())
		{
			if (file.canWrite())
				flags |= Document.FLAG_DIR_SUPPORTS_CREATE;
		}
		else if (file.canWrite())
		{
			flags |= Document.FLAG_SUPPORTS_WRITE;
		}
		final File parent = file.getParentFile();
		if (parent != null && parent.canWrite())
			flags |= Document.FLAG_SUPPORTS_DELETE | Document.FLAG_SUPPORTS_RENAME;

		final String mimeType = getMimeType(file);
		if (mimeType.startsWith("image/"))
			flags |= Document.FLAG_SUPPORTS_THUMBNAIL;

		final MatrixCursor.RowBuilder row = result.newRow();
		row.add(Document.COLUMN_DOCUMENT_ID, docId);
		row.add(Document.COLUMN_DISPLAY_NAME, file.getName());
		row.add(Document.COLUMN_SIZE, file.length());
		row.add(Document.COLUMN_MIME_TYPE, mimeType);
		row.add(Document.COLUMN_LAST_MODIFIED, file.lastModified());
		row.add(Document.COLUMN_FLAGS, flags);
	}
}
