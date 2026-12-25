use std::collections::HashMap;
use std::fs;
use std::io::Cursor;
use std::num::NonZeroU64;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};

use rayon::prelude::*;

const SKIP_DIRS: &[&str] = &[".git", ".haxelib", "export", "node_modules", "target"];
const JUNK_FILES: &[&str] = &[".ds_store", "thumbs.db", "desktop.ini"];
const SOURCE_EXTENSIONS: &[&str] = &[
    "psd", "psb", "fla", "xfl", "ase", "aseprite", "xcf", "kra", "sai", "clip", "blend", "flp", "als", "mmp", "bak", "tmp",
];

struct Config {
    roots: Vec<PathBuf>,
    level: u8,
    zopfli: u64,
    strip_sources: bool,
    duplicates: bool,
    dry_run: bool,
    cache: Option<PathBuf>,
    store: Option<PathBuf>,
    jobs: usize,
    verbose: bool,
}

#[derive(Default)]
struct Stats {
    before: AtomicU64,
    after: AtomicU64,
    changed: AtomicUsize,
    skipped: AtomicUsize,
    cached: AtomicUsize,
    stored: AtomicUsize,
    removed: AtomicUsize,
    removed_bytes: AtomicU64,
    failed: AtomicUsize,
}

enum Kind {
    Png,
    Json,
    Xml,
}

fn usage() -> &'static str {
    "usage: cne-optimizer [paths...] [--level 0-6] [--zopfli N] [--max] [--strip-sources] [--duplicates] [--dry-run] [--cache FILE] [--store DIR] [--jobs N] [--verbose]"
}

fn parse_args() -> Result<Config, String> {
    let mut config = Config {
        roots: Vec::new(),
        level: 2,
        zopfli: 0,
        strip_sources: false,
        duplicates: false,
        dry_run: false,
        cache: None,
        store: None,
        jobs: 0,
        verbose: false,
    };
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--level" => config.level = next_number(&mut args, "--level")?.min(6) as u8,
            "--zopfli" => config.zopfli = next_number(&mut args, "--zopfli")?,
            "--max" => {
                config.level = 6;
                config.zopfli = config.zopfli.max(15);
            }
            "--strip-sources" => config.strip_sources = true,
            "--duplicates" => config.duplicates = true,
            "--dry-run" => config.dry_run = true,
            "--cache" => config.cache = Some(PathBuf::from(args.next().ok_or("--cache needs a file")?)),
            "--store" => config.store = Some(PathBuf::from(args.next().ok_or("--store needs a folder")?)),
            "--jobs" => config.jobs = next_number(&mut args, "--jobs")? as usize,
            "--verbose" | "-v" => config.verbose = true,
            "--help" | "-h" => return Err(usage().to_string()),
            other if other.starts_with("--") => return Err(format!("unknown option {other}\n{}", usage())),
            other => config.roots.push(PathBuf::from(other)),
        }
    }
    if config.roots.is_empty() {
        config.roots.push(PathBuf::from("assets"));
    }
    Ok(config)
}

fn next_number(args: &mut impl Iterator<Item = String>, name: &str) -> Result<u64, String> {
    args.next()
        .and_then(|value| value.parse().ok())
        .ok_or_else(|| format!("{name} needs a number"))
}

fn format_size(size: i64) -> String {
    let negative = size < 0;
    let mut value = size.unsigned_abs() as f64;
    let units = ["B", "KB", "MB", "GB"];
    let mut unit = 0;
    while value >= 1024.0 && unit < units.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }
    let sign = if negative { "-" } else { "" };
    if unit == 0 {
        format!("{sign}{value} B")
    } else {
        format!("{sign}{value:.1} {}", units[unit])
    }
}

fn extension(path: &Path) -> String {
    path.extension()
        .and_then(|e| e.to_str())
        .map(|e| e.to_ascii_lowercase())
        .unwrap_or_default()
}

fn collect(root: &Path, out: &mut Vec<PathBuf>) {
    if root.is_file() {
        out.push(root.to_path_buf());
        return;
    }
    let Ok(entries) = fs::read_dir(root) else { return };
    let mut entries: Vec<_> = entries.flatten().collect();
    entries.sort_by_key(|e| e.file_name());
    for entry in entries {
        let path = entry.path();
        let name = entry.file_name().to_string_lossy().to_string();
        let Ok(kind) = entry.file_type() else { continue };
        if kind.is_symlink() {
            continue;
        }
        if kind.is_dir() {
            if !SKIP_DIRS.contains(&name.as_str()) {
                collect(&path, out);
            }
        } else if kind.is_file() {
            out.push(path);
        }
    }
}

fn kind_of(path: &Path) -> Option<Kind> {
    match extension(path).as_str() {
        "png" => Some(Kind::Png),
        "json" => Some(Kind::Json),
        "xml" => Some(Kind::Xml),
        _ => None,
    }
}

fn checksum(data: &[u8]) -> u32 {
    let mut hasher = crc32fast::Hasher::new();
    hasher.update(data);
    hasher.finalize()
}

fn load_cache(path: &Option<PathBuf>, salt: &str) -> HashMap<String, (u64, u32)> {
    let mut map = HashMap::new();
    let Some(path) = path else { return map };
    let Ok(text) = fs::read_to_string(path) else { return map };
    let mut lines = text.lines();
    if lines.next() != Some(salt) {
        return map;
    }
    for line in lines {
        let mut parts = line.rsplitn(3, '\t');
        let (Some(sum), Some(size), Some(name)) = (parts.next(), parts.next(), parts.next()) else { continue };
        if let (Ok(size), Ok(sum)) = (size.parse(), sum.parse()) {
            map.insert(name.to_string(), (size, sum));
        }
    }
    map
}

fn save_cache(path: &Option<PathBuf>, salt: &str, map: &HashMap<String, (u64, u32)>) {
    let Some(path) = path else { return };
    let mut keys: Vec<_> = map.keys().collect();
    keys.sort();
    let mut text = String::with_capacity(keys.len() * 64);
    text.push_str(salt);
    text.push('\n');
    for key in keys {
        let (size, sum) = map[key];
        text.push_str(&format!("{key}\t{size}\t{sum}\n"));
    }
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let _ = fs::write(path, text);
}

fn png_options(config: &Config) -> oxipng::Options {
    let mut options = oxipng::Options::from_preset(config.level);
    options.optimize_alpha = true;
    options.strip = oxipng::StripChunks::Safe;
    options.fix_errors = false;
    options.force = false;
    if config.zopfli > 0 {
        let mut zopfli = oxipng::ZopfliOptions::default();
        zopfli.iteration_count = NonZeroU64::new(config.zopfli).unwrap();
        options.deflater = oxipng::Deflater::Zopfli(zopfli);
    }
    options
}

struct Pixels {
    width: u32,
    height: u32,
    rgba: Vec<u16>,
}

fn decode(data: &[u8]) -> Option<Pixels> {
    let mut decoder = png::Decoder::new(Cursor::new(data));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::ALPHA);
    let mut reader = decoder.read_info().ok()?;
    if reader.info().is_animated() {
        return None;
    }
    let mut buffer = vec![0u8; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buffer).ok()?;
    let channels = match info.color_type {
        png::ColorType::Rgba => 4,
        png::ColorType::GrayscaleAlpha => 2,
        png::ColorType::Rgb => 3,
        png::ColorType::Grayscale => 1,
        png::ColorType::Indexed => return None,
    };
    let wide = info.bit_depth == png::BitDepth::Sixteen;
    let samples_per_line = info.width as usize * channels;
    let mut rgba = Vec::with_capacity(info.width as usize * info.height as usize * 4);
    for row in 0..info.height as usize {
        let line = &buffer[row * info.line_size..row * info.line_size + info.line_size];
        let sample = |i: usize| -> u16 {
            if wide {
                u16::from_be_bytes([line[i * 2], line[i * 2 + 1]])
            } else {
                line[i] as u16 * 257
            }
        };
        let mut i = 0;
        while i < samples_per_line {
            let (r, g, b, a) = match channels {
                4 => (sample(i), sample(i + 1), sample(i + 2), sample(i + 3)),
                3 => (sample(i), sample(i + 1), sample(i + 2), u16::MAX),
                2 => (sample(i), sample(i), sample(i), sample(i + 1)),
                _ => (sample(i), sample(i), sample(i), u16::MAX),
            };
            rgba.extend_from_slice(&[r, g, b, a]);
            i += channels;
        }
    }
    Some(Pixels { width: info.width, height: info.height, rgba })
}

fn same_pixels(a: &Pixels, b: &Pixels) -> bool {
    if a.width != b.width || a.height != b.height || a.rgba.len() != b.rgba.len() {
        return false;
    }
    a.rgba.chunks_exact(4).zip(b.rgba.chunks_exact(4)).all(|(x, y)| {
        if x[3] == 0 && y[3] == 0 {
            true
        } else {
            x == y
        }
    })
}

fn optimize_png(data: &[u8], options: &oxipng::Options) -> Result<Option<Vec<u8>>, String> {
    let original = decode(data).ok_or("unsupported or broken png")?;
    let output = oxipng::optimize_from_memory(data, options).map_err(|e| e.to_string())?;
    if output.len() >= data.len() {
        return Ok(None);
    }
    let result = decode(&output).ok_or("optimized png could not be read back")?;
    if !same_pixels(&original, &result) {
        return Err("pixels changed, kept original".into());
    }
    Ok(Some(output))
}

fn strip_bom(data: &[u8]) -> &[u8] {
    data.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(data)
}

fn optimize_json(data: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let text = strip_bom(data);
    let value: serde_json::Value = serde_json::from_slice(text).map_err(|_| "not strict json, skipped".to_string())?;
    let output = serde_json::to_vec(&value).map_err(|e| e.to_string())?;
    let check: serde_json::Value = serde_json::from_slice(&output).map_err(|e| e.to_string())?;
    if check != value {
        return Err("json changed, kept original".into());
    }
    Ok(if output.len() < data.len() { Some(output) } else { None })
}

fn xml_signature(doc: &roxmltree::Document) -> Vec<String> {
    let mut out = Vec::new();
    for node in doc.descendants() {
        if node.is_element() {
            let mut line = format!("<{}", node.tag_name().name());
            for attr in node.attributes() {
                line.push_str(&format!(" {}={:?}", attr.name(), attr.value()));
            }
            out.push(line);
        } else if node.is_text() {
            let text = node.text().unwrap_or("");
            if !text.trim().is_empty() {
                out.push(format!("#{text:?}"));
            }
        }
    }
    out
}

fn minify_xml(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = String::with_capacity(text.len());
    let mut i = 0;
    let mut pending = String::new();
    let mut last_was_open = false;
    while i < bytes.len() {
        if text[i..].starts_with("<!--") {
            match text[i..].find("-->") {
                Some(end) => {
                    i += end + 3;
                    continue;
                }
                None => break,
            }
        }
        if bytes[i] == b'<' {
            let end = match find_tag_end(&text[i..]) {
                Some(end) => i + end + 1,
                None => {
                    out.push_str(&pending);
                    out.push_str(&text[i..]);
                    return out;
                }
            };
            let tag = &text[i..end];
            let closing = tag.starts_with("</");
            if !pending.trim().is_empty() || (closing && last_was_open && !pending.is_empty()) {
                out.push_str(&pending);
            }
            pending.clear();
            last_was_open = !closing && !tag.ends_with("/>") && !tag.starts_with("<?") && !tag.starts_with("<!");
            out.push_str(&collapse_tag(tag));
            i = end;
        } else {
            let next = text[i..].find('<').map(|n| i + n).unwrap_or(bytes.len());
            pending.push_str(&text[i..next]);
            i = next;
        }
    }
    if !pending.trim().is_empty() {
        out.push_str(&pending);
    }
    out
}

fn find_tag_end(tag: &str) -> Option<usize> {
    let mut quote: Option<char> = None;
    for (index, c) in tag.char_indices() {
        match quote {
            Some(q) if c == q => quote = None,
            Some(_) => {}
            None if c == '"' || c == '\'' => quote = Some(c),
            None if c == '>' => return Some(index),
            None => {}
        }
    }
    None
}

fn collapse_tag(tag: &str) -> String {
    let mut out = String::with_capacity(tag.len());
    let mut quote: Option<char> = None;
    let mut space = false;
    for c in tag.chars() {
        match quote {
            Some(q) => {
                out.push(c);
                if c == q {
                    quote = None;
                }
            }
            None => {
                if c.is_ascii_whitespace() {
                    space = true;
                    continue;
                }
                if space {
                    if c != '>' && c != '/' && c != '=' && !out.ends_with('=') {
                        out.push(' ');
                    } else if c == '/' && !out.ends_with('<') {
                        out.push(' ');
                    }
                    space = false;
                }
                if c == '"' || c == '\'' {
                    quote = Some(c);
                }
                out.push(c);
            }
        }
    }
    if out.ends_with(" />") {
        let trimmed = out.len() - 3;
        out.replace_range(trimmed.., "/>");
    }
    out
}

fn optimize_xml(data: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let text = std::str::from_utf8(strip_bom(data)).map_err(|_| "not utf-8, skipped".to_string())?;
    if text.contains("<![CDATA[") || text.contains("xml:space") {
        return Ok(None);
    }
    if let Some(start) = text.find("<!DOCTYPE") {
        let end = text[start..].find('>').map(|e| start + e).unwrap_or(text.len());
        if text[start..end].contains('[') {
            return Ok(None);
        }
    }
    let parsing = roxmltree::ParsingOptions { allow_dtd: true, ..Default::default() };
    let original = roxmltree::Document::parse_with_options(text, parsing).map_err(|_| "invalid xml, skipped".to_string())?;
    let output = minify_xml(text);
    let result = roxmltree::Document::parse_with_options(&output, parsing).map_err(|e| format!("minified xml is invalid: {e}"))?;
    if xml_signature(&original) != xml_signature(&result) {
        return Err("xml changed, kept original".into());
    }
    let output = output.into_bytes();
    Ok(if output.len() < data.len() { Some(output) } else { None })
}

fn remove_file(path: &Path, config: &Config, stats: &Stats, reason: &str) {
    let size = fs::metadata(path).map(|m| m.len()).unwrap_or(0);
    if config.dry_run || fs::remove_file(path).is_ok() {
        stats.removed.fetch_add(1, Ordering::Relaxed);
        stats.removed_bytes.fetch_add(size, Ordering::Relaxed);
        if config.verbose {
            println!("removed {} ({reason}, {})", path.display(), format_size(size as i64));
        }
    }
}

fn report_duplicates(files: &[PathBuf]) {
    let mut groups: HashMap<(u64, u32), Vec<&PathBuf>> = HashMap::new();
    for path in files {
        if let Ok(data) = fs::read(path) {
            groups.entry((data.len() as u64, checksum(&data))).or_default().push(path);
        }
    }
    let mut wasted = 0u64;
    let mut list: Vec<_> = groups.into_iter().filter(|(_, v)| v.len() > 1).collect();
    list.sort_by(|a, b| (b.0.0 * (b.1.len() as u64 - 1)).cmp(&(a.0.0 * (a.1.len() as u64 - 1))));
    for ((size, _), paths) in &list {
        wasted += size * (paths.len() as u64 - 1);
        println!("duplicate ({}): {}", format_size(*size as i64), paths.iter().map(|p| p.display().to_string()).collect::<Vec<_>>().join(", "));
    }
    if !list.is_empty() {
        println!("duplicates waste {}", format_size(wasted as i64));
    }
}

fn main() -> ExitCode {
    let mut config = match parse_args() {
        Ok(config) => config,
        Err(message) => {
            eprintln!("{message}");
            return ExitCode::from(2);
        }
    };
    if let Some(store) = &config.store {
        let salt = format!("level{}-zopfli{}", config.level, config.zopfli);
        config.store = Some(store.join(salt));
    }
    if config.jobs > 0 {
        let _ = rayon::ThreadPoolBuilder::new().num_threads(config.jobs).build_global();
    }

    let mut files = Vec::new();
    for root in &config.roots {
        if root.exists() {
            collect(root, &mut files);
        } else {
            eprintln!("skipping missing path {}", root.display());
        }
    }

    let stats = Stats::default();
    let mut work = Vec::new();
    for path in files {
        let name = path.file_name().map(|n| n.to_string_lossy().to_ascii_lowercase()).unwrap_or_default();
        if JUNK_FILES.contains(&name.as_str()) || name.starts_with("._") {
            remove_file(&path, &config, &stats, "junk");
        } else if config.strip_sources && SOURCE_EXTENSIONS.contains(&extension(&path).as_str()) {
            remove_file(&path, &config, &stats, "source file");
        } else {
            work.push(path);
        }
    }

    if config.duplicates {
        report_duplicates(&work);
    }

    let salt = format!("v1 level={} zopfli={}", config.level, config.zopfli);
    let cache = Mutex::new(load_cache(&config.cache, &salt));
    let options = png_options(&config);

    work.par_iter().for_each(|path| {
        let Some(kind) = kind_of(path) else { return };
        let Ok(data) = fs::read(path) else {
            stats.failed.fetch_add(1, Ordering::Relaxed);
            return;
        };
        let key = path.to_string_lossy().replace('\\', "/");
        let sum = checksum(&data);
        if cache.lock().unwrap().get(&key) == Some(&(data.len() as u64, sum)) {
            stats.cached.fetch_add(1, Ordering::Relaxed);
            return;
        }
        let store_path = config.store.as_ref().map(|dir| {
            dir.join(format!("{:08x}-{}.{}", sum, data.len(), extension(path)))
        });
        if let Some(store_path) = &store_path {
            if let Ok(stored) = fs::read(store_path) {
                stats.stored.fetch_add(1, Ordering::Relaxed);
                if !stored.is_empty() && stored.len() < data.len() {
                    stats.before.fetch_add(data.len() as u64, Ordering::Relaxed);
                    stats.after.fetch_add(stored.len() as u64, Ordering::Relaxed);
                    stats.changed.fetch_add(1, Ordering::Relaxed);
                    if !config.dry_run && fs::write(path, &stored).is_err() {
                        stats.failed.fetch_add(1, Ordering::Relaxed);
                    }
                }
                return;
            }
        }
        let result = match kind {
            Kind::Png => optimize_png(&data, &options),
            Kind::Json => optimize_json(&data),
            Kind::Xml => optimize_xml(&data),
        };
        if let (Some(store_path), false) = (&store_path, config.dry_run) {
            let content: &[u8] = match &result {
                Ok(Some(output)) => output,
                _ => &[],
            };
            if let Some(parent) = store_path.parent() {
                let _ = fs::create_dir_all(parent);
            }
            let _ = fs::write(store_path, content);
        }
        let final_data = match result {
            Ok(Some(output)) => {
                stats.before.fetch_add(data.len() as u64, Ordering::Relaxed);
                stats.after.fetch_add(output.len() as u64, Ordering::Relaxed);
                stats.changed.fetch_add(1, Ordering::Relaxed);
                if config.verbose {
                    println!("{}: {} -> {}", key, format_size(data.len() as i64), format_size(output.len() as i64));
                }
                if !config.dry_run && fs::write(path, &output).is_err() {
                    stats.failed.fetch_add(1, Ordering::Relaxed);
                    return;
                }
                output
            }
            Ok(None) => {
                stats.skipped.fetch_add(1, Ordering::Relaxed);
                data
            }
            Err(message) => {
                if config.verbose || message.contains("changed") || message.contains("invalid:") {
                    println!("{key}: {message}");
                }
                stats.skipped.fetch_add(1, Ordering::Relaxed);
                data
            }
        };
        if !config.dry_run {
            cache.lock().unwrap().insert(key, (final_data.len() as u64, checksum(&final_data)));
        }
    });

    if !config.dry_run {
        save_cache(&config.cache, &salt, &cache.into_inner().unwrap());
    }

    let before = stats.before.load(Ordering::Relaxed) as i64;
    let after = stats.after.load(Ordering::Relaxed) as i64;
    let removed_bytes = stats.removed_bytes.load(Ordering::Relaxed) as i64;
    println!(
        "{}optimized {} files, saved {} ({} unchanged, {} cached, {} from store, {} removed for {}, {} failed), total saved {}",
        if config.dry_run { "[dry run] " } else { "" },
        stats.changed.load(Ordering::Relaxed),
        format_size(before - after),
        stats.skipped.load(Ordering::Relaxed),
        stats.cached.load(Ordering::Relaxed),
        stats.stored.load(Ordering::Relaxed),
        stats.removed.load(Ordering::Relaxed),
        format_size(removed_bytes),
        stats.failed.load(Ordering::Relaxed),
        format_size(before - after + removed_bytes)
    );
    ExitCode::SUCCESS
}
