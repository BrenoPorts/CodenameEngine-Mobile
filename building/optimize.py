import argparse
import io
import json
import os
import sys
import xml.etree.ElementTree as ElementTree
from concurrent.futures import ProcessPoolExecutor

try:
    from PIL import Image
except ImportError:
    Image = None

SKIP_DIRS = {".git", ".haxelib", "export", "node_modules"}


def format_size(size):
    for unit in ["B", "KB", "MB", "GB"]:
        if abs(size) < 1024 or unit == "GB":
            return f"{size:.1f} {unit}" if unit != "B" else f"{size} B"
        size /= 1024


def pixels_of(image):
    return image.convert("RGBA").tobytes()


def to_palette(image):
    rgba = image.convert("RGBA")
    colors = rgba.getcolors(256)
    if colors is None:
        return None
    palette = [color for _, color in colors]
    index = {color: i for i, color in enumerate(palette)}
    result = Image.new("P", rgba.size)
    raw = rgba.tobytes()
    result.putdata([index[tuple(raw[i:i + 4])] for i in range(0, len(raw), 4)])
    flat = []
    for r, g, b, _ in palette:
        flat.extend((r, g, b))
    result.putpalette(flat)
    alphas = bytes(a for _, _, _, a in palette)
    if any(a != 255 for a in alphas):
        result.info["transparency"] = alphas
    return result


def encode_png(image):
    buffer = io.BytesIO()
    params = {"optimize": True}
    if image.mode == "P" and "transparency" in image.info:
        params["transparency"] = image.info["transparency"]
    image.save(buffer, "PNG", **params)
    return buffer.getvalue()


def optimize_png(path, palette):
    with open(path, "rb") as file:
        original = file.read()
    with Image.open(io.BytesIO(original)) as source:
        source.load()
        reference = pixels_of(source)
        candidates = [source]
        if source.mode in ("RGBA", "LA") and source.getchannel("A").getextrema() == (255, 255):
            candidates.append(source.convert("RGB"))
        if palette and source.mode != "P":
            paletted = to_palette(source)
            if paletted is not None:
                candidates.append(paletted)
        best = original
        for candidate in candidates:
            try:
                data = encode_png(candidate)
            except (OSError, ValueError):
                continue
            if len(data) >= len(best):
                continue
            with Image.open(io.BytesIO(data)) as check:
                check.load()
                if pixels_of(check) != reference:
                    continue
            best = data
    return original, best


def optimize_json(path):
    with open(path, "rb") as file:
        original = file.read()
    try:
        data = json.loads(original.decode("utf-8-sig"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return original, original
    minified = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return original, minified


def optimize_atlas(path):
    with open(path, "rb") as file:
        original = file.read()
    try:
        root = ElementTree.fromstring(original)
    except ElementTree.ParseError:
        return original, original
    if root.tag != "TextureAtlas":
        return original, original
    for element in root.iter():
        element.text = None
        element.tail = None
    minified = b'<?xml version="1.0" encoding="utf-8"?>' + ElementTree.tostring(root, encoding="utf-8", xml_declaration=False)
    return original, minified


def process(task):
    path, kind, palette, dry_run = task
    try:
        if kind == "png":
            original, optimized = optimize_png(path, palette)
        elif kind == "json":
            original, optimized = optimize_json(path)
        else:
            original, optimized = optimize_atlas(path)
    except Exception as error:
        return path, kind, 0, 0, str(error)
    if len(optimized) >= len(original):
        return path, kind, len(original), len(original), None
    if not dry_run:
        temp = path + ".tmp"
        with open(temp, "wb") as file:
            file.write(optimized)
        os.replace(temp, path)
    return path, kind, len(original), len(optimized), None


def collect(roots):
    for root in roots:
        if os.path.isfile(root):
            yield root
            continue
        for folder, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for name in files:
                yield os.path.join(folder, name)


def kind_of(path, kinds):
    extension = os.path.splitext(path)[1].lower()
    if extension == ".png" and "png" in kinds:
        return "png"
    if extension == ".json" and "json" in kinds:
        return "json"
    if extension == ".xml" and "xml" in kinds:
        return "xml"
    return None


def main():
    parser = argparse.ArgumentParser(description="Losslessly optimize PNG, JSON and sprite atlas XML files.")
    parser.add_argument("paths", nargs="*", default=["assets", "mods"], help="Files or folders to optimize")
    parser.add_argument("--no-png", action="store_true", help="Skip PNG images")
    parser.add_argument("--no-json", action="store_true", help="Skip JSON files")
    parser.add_argument("--no-xml", action="store_true", help="Skip sprite atlas XML files")
    parser.add_argument("--no-palette", action="store_true", help="Do not convert images with 256 colors or less to palette PNGs")
    parser.add_argument("--dry-run", action="store_true", help="Report the savings without writing any file")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1, help="Number of parallel workers")
    parser.add_argument("--verbose", action="store_true", help="List every optimized file")
    args = parser.parse_args()

    kinds = set()
    if not args.no_png:
        if Image is None:
            print("Pillow is not installed, skipping PNG files (pip install Pillow)", file=sys.stderr)
        else:
            kinds.add("png")
    if not args.no_json:
        kinds.add("json")
    if not args.no_xml:
        kinds.add("xml")

    roots = [path for path in args.paths if os.path.exists(path)]
    if not roots:
        print("Nothing to optimize")
        return 0

    tasks = []
    for path in collect(roots):
        kind = kind_of(path, kinds)
        if kind is not None:
            tasks.append((path, kind, not args.no_palette, args.dry_run))

    totals = {kind: [0, 0, 0] for kind in ("png", "json", "xml")}
    errors = 0
    with ProcessPoolExecutor(max_workers=max(1, args.jobs)) as executor:
        for path, kind, before, after, error in executor.map(process, tasks, chunksize=8):
            if error is not None:
                errors += 1
                print(f"Failed to optimize {path}: {error}", file=sys.stderr)
                continue
            totals[kind][0] += before
            totals[kind][1] += after
            if after < before:
                totals[kind][2] += 1
                if args.verbose:
                    print(f"{path}: {format_size(before)} -> {format_size(after)}")

    saved_total = 0
    for kind, (before, after, count) in totals.items():
        if before == 0:
            continue
        saved = before - after
        saved_total += saved
        print(f"{kind.upper()}: {count} files optimized, {format_size(before)} -> {format_size(after)} (saved {format_size(saved)})")
    action = "Would save" if args.dry_run else "Saved"
    print(f"{action} {format_size(saved_total)} in total")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
