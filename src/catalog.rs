//! Public podcast directory and RSS 2.0. A track exists only if the publisher
//! supplied an audio enclosure. No login, cookies or private playback APIs.
use anyhow::{Result, anyhow, bail, ensure};
use image::{ImageReader, RgbaImage};
use roxmltree::Node;
use serde::{Deserialize, Serialize};
use std::{
    collections::HashSet,
    io::Cursor,
    path::{Path, PathBuf},
    sync::mpsc,
    time::Duration,
};
use url::Url;

#[derive(Clone, Debug, Default, Deserialize, Serialize, PartialEq)]
pub struct Show {
    pub id: u64,
    pub name: String,
    pub host: String,
    #[serde(default)]
    pub artwork: String,
}
impl Show {
    pub fn numbered(id: u64) -> Self {
        Self {
            id,
            name: format!("#{id}"),
            ..Self::default()
        }
    }
    pub fn web(&self) -> String {
        format!("https://www.ximalaya.com/album/{}", self.id)
    }
}

// Directory identifiers, with short labels to display during first launch.
pub fn selection() -> Vec<Show> {
    [
        (5411224, "科学史评话", "科学史评话"),
        (72721793, "经典传统相声", "曲艺大剧院"),
        (393099, "为你读诗", "为你读诗"),
        (44599381, "三国演义", "小熊有声"),
        (4612218, "晓书童频道", "晓书童"),
        (2801256, "国家大剧院 · 聆听古典", "国家大剧院FM"),
        (12260119, "《三国演义》细节解密", "大锤说史"),
        (273058, "旅行笔记", "喜马拉雅播客"),
        (257813, "一千零一夜合集", "喜马拉雅儿童官方"),
    ]
    .into_iter()
    .map(|(id, title, host)| Show {
        id,
        name: title.into(),
        host: host.into(),
        artwork: String::new(),
    })
    .collect()
}

#[derive(Debug, Clone)]
pub struct Track {
    pub key: String,
    pub title: String,
    pub uri: String,
    pub ms: u64,
    pub date: String,
}
#[derive(Debug)]
pub struct Album {
    pub show: Show,
    pub tracks: Vec<Track>,
}

fn clean(s: &str) -> String {
    s.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(240)
        .collect()
}
fn field<'a>(node: Node<'a, '_>, key: &str) -> &'a str {
    node.children()
        .find(|x| x.is_element() && x.tag_name().name() == key)
        .and_then(|e| e.text())
        .unwrap_or("")
        .trim()
}
fn duration(s: &str) -> u64 {
    let mut total = 0;
    for part in s.split(':') {
        let Ok(n) = part.trim().parse::<f64>() else {
            return 0;
        };
        if !n.is_finite() || !(0.0..=604800.0).contains(&n) {
            return 0;
        }
        total = total * 60 + (n * 1000.).round() as u64;
        if total > 604800000 {
            return 0;
        }
    }
    total
}
fn media_url(raw: &str, art: bool) -> Option<Url> {
    let mut u = Url::parse(raw.trim()).ok()?;
    let h = u.domain()?;
    let ok = ["ximalaya.com", "xmcdn.com"]
        .iter()
        .any(|d| h == *d || h.strip_suffix(d).is_some_and(|s| s.ends_with('.')))
        || art && h.ends_with(".mzstatic.com");
    if !ok || !u.username().is_empty() || u.password().is_some() || u.port().is_some() {
        return None;
    }
    if u.scheme() == "http" {
        u.set_scheme("https").ok()?;
    }
    (u.scheme() == "https").then_some(u)
}
fn feed_id(raw: &str) -> Option<u64> {
    let u = media_url(raw, false)?;
    if !matches!(u.domain(), Some("www.ximalaya.com" | "ximalaya.com")) {
        return None;
    }
    u.path()
        .strip_prefix("/album/")?
        .strip_suffix(".xml")?
        .parse()
        .ok()
        .filter(|id| *id > 0)
}
fn parse_feed(id: u64, xml: &str) -> Result<Album> {
    let doc = roxmltree::Document::parse_with_options(
        xml,
        roxmltree::ParsingOptions {
            nodes_limit: 350_000,
            ..Default::default()
        },
    )?;
    let c = doc
        .root_element()
        .children()
        .find(|n| n.has_tag_name("channel"))
        .ok_or_else(|| anyhow!("missing RSS channel"))?;
    let artwork = c
        .children()
        .filter(|n| n.is_element() && n.tag_name().name() == "image")
        .find_map(|n| media_url(n.attribute("href").unwrap_or_else(|| field(n, "url")), true))
        .map(String::from)
        .unwrap_or_default();
    let show = Show {
        id,
        name: clean(field(c, "title")),
        host: clean(field(c, "author")),
        artwork,
    };
    ensure!(!show.name.is_empty(), "missing title");
    let mut found = HashSet::new();
    let mut tracks = vec![];
    for item in c.children().filter(|n| n.has_tag_name("item")) {
        let Some(u) = item
            .children()
            .filter(|n| n.has_tag_name("enclosure"))
            .filter(|n| {
                n.attribute("type")
                    .is_none_or(|s| s.starts_with("audio/") || s == "application/octet-stream")
            })
            .find_map(|n| media_url(n.attribute("url")?, false))
        else {
            continue;
        };
        let guid = field(item, "guid");
        let key = if guid.is_empty() {
            u.path()
        } else {
            guid.split('?').next().unwrap_or(guid)
        };
        let key = key.chars().take(512).collect::<String>();
        if key.is_empty() || !found.insert(key.clone()) {
            continue;
        }
        let dt = chrono::DateTime::parse_from_rfc2822(field(item, "pubDate")).ok();
        let title = clean(field(item, "title"));
        if title.is_empty() {
            continue;
        }
        tracks.push((
            dt.as_ref().map(|d| d.timestamp()),
            Track {
                key,
                title,
                uri: u.into(),
                ms: duration(field(item, "duration")),
                date: dt
                    .map(|d| d.format("%Y.%m.%d").to_string())
                    .unwrap_or_default(),
            },
        ));
    }
    ensure!(!tracks.is_empty(), "no public episodes");
    // Keep equal-date order. For undated shows respect the publisher's order.
    if tracks.iter().all(|(d, _)| d.is_some()) {
        tracks.sort_by_key(|(date, _)| *date);
    }
    Ok(Album {
        show,
        tracks: tracks.into_iter().map(|(_, t)| t).collect(),
    })
}

#[derive(Clone)]
pub struct Public(ureq::Agent);
impl Public {
    pub fn new() -> Self {
        let cfg = ureq::Agent::config_builder()
            .https_only(true)
            .max_redirects(4)
            .timeout_global(Some(Duration::from_secs(18)))
            .timeout_connect(Some(Duration::from_secs(6)))
            .user_agent("xmly-gizlet/0.3 (public podcast reader)")
            .build();
        Self(cfg.new_agent())
    }
    pub fn album(&self, id: u64) -> Result<Album> {
        ensure!(id > 0, "empty identifier");
        let url = format!("https://www.ximalaya.com/album/{id}.xml");
        let text = self
            .0
            .get(&url)
            .call()?
            .body_mut()
            .with_config()
            .limit(12 * 1024 * 1024)
            .read_to_string()?;
        parse_feed(id, &text)
    }
    pub fn search(&self, term: &str) -> Result<Vec<Show>> {
        if term.trim().is_empty() {
            bail!("empty search")
        }
        let text = self
            .0
            .get("https://itunes.apple.com/search")
            .query("country", "cn")
            .query("entity", "podcast")
            .query("media", "podcast")
            .query("limit", "100")
            .query("term", term)
            .call()?
            .body_mut()
            .with_config()
            .limit(3 * 1024 * 1024)
            .read_to_string()?;
        from_directory(&text)
    }
    fn cover(&self, show: &Show, root: &Path) -> Result<RgbaImage> {
        let path = art_path(root, show.id);
        if let Ok(bytes) = std::fs::read(&path)
            && let Ok(pic) = decode(&bytes)
        {
            return Ok(pic);
        }
        let u = media_url(&show.artwork, true).ok_or_else(|| anyhow!("no artwork"))?;
        let bytes = self
            .0
            .get(u.as_str())
            .call()?
            .body_mut()
            .with_config()
            .limit(4 * 1024 * 1024)
            .read_to_vec()?;
        let pic = decode(&bytes)?;
        if std::fs::create_dir_all(path.parent().unwrap()).is_ok() {
            let tmp = path.with_extension("part");
            if image::DynamicImage::ImageRgba8(pic.clone())
                .to_rgb8()
                .save_with_format(&tmp, image::ImageFormat::Jpeg)
                .is_ok()
            {
                let _ = std::fs::rename(tmp, path);
                trim_art(root);
            }
        }
        Ok(pic)
    }
}
fn decode(bytes: &[u8]) -> Result<RgbaImage> {
    let mut reader = ImageReader::new(Cursor::new(bytes)).with_guessed_format()?;
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(4096);
    limits.max_image_height = Some(4096);
    limits.max_alloc = Some(48 * 1024 * 1024);
    reader.limits(limits);
    Ok(reader
        .decode()?
        .resize_to_fill(448, 448, image::imageops::FilterType::Triangle)
        .into_rgba8())
}
pub fn art_path(root: &Path, id: u64) -> PathBuf {
    root.join("art").join(format!("{id}.jpg"))
}
fn trim_art(root: &Path) {
    let Ok(entries) = std::fs::read_dir(root.join("art")) else {
        return;
    };
    let mut all: Vec<_> = entries
        .flatten()
        .filter(|e| e.path().extension().is_some_and(|x| x == "jpg"))
        .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path())))
        .collect();
    all.sort_by_key(|(date, _)| std::cmp::Reverse(*date));
    for (_, file) in all.into_iter().skip(60) {
        let _ = std::fs::remove_file(file);
    }
}
fn from_directory(text: &str) -> Result<Vec<Show>> {
    let json: serde_json::Value = serde_json::from_str(text)?;
    let rows = json["results"]
        .as_array()
        .ok_or_else(|| anyhow!("invalid directory response"))?;
    let mut seen = HashSet::new();
    Ok(rows
        .iter()
        .filter_map(|row| {
            let id = feed_id(row["feedUrl"].as_str()?)?;
            let name = clean(row["collectionName"].as_str()?);
            if name.is_empty() || !seen.insert(id) {
                return None;
            }
            let host = clean(row["artistName"].as_str().unwrap_or(""));
            let artwork = row["artworkUrl600"]
                .as_str()
                .and_then(|s| media_url(s, true))
                .map(String::from)
                .unwrap_or_default();
            Some(Show {
                id,
                name,
                host,
                artwork,
            })
        })
        .collect())
}

pub enum Job {
    Feed(u64),
    Search(String),
}
pub enum Response {
    Feed(u64, Option<Album>),
    Results(String, Option<Vec<Show>>),
    Art(u64, Option<RgbaImage>, bool),
}
pub struct Network {
    pub jobs: mpsc::Sender<Job>,
    pub art: mpsc::SyncSender<Show>,
    pub events: mpsc::Receiver<Response>,
}
impl Network {
    pub fn start(root: PathBuf) -> Self {
        let (jobs, queued) = mpsc::channel();
        let (art, covers) = mpsc::sync_channel::<Show>(5);
        let (send, events) = mpsc::sync_channel(5);
        let service = Public::new();
        let pictures = service.clone();
        let returned = send.clone();
        std::thread::spawn(move || {
            for show in covers {
                let image = pictures.cover(&show, &root).ok();
                if returned
                    .send(Response::Art(show.id, image, !show.artwork.is_empty()))
                    .is_err()
                {
                    break;
                }
            }
        });
        std::thread::spawn(move || {
            for job in queued {
                let reply = match job {
                    Job::Feed(id) => Response::Feed(id, service.album(id).ok()),
                    Job::Search(term) => {
                        let list = service.search(&term).ok();
                        Response::Results(term, list)
                    }
                };
                if send.send(reply).is_err() {
                    break;
                }
            }
        });
        Self { jobs, art, events }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn enclosures_are_ordered_and_deduplicated() {
        let xml = r#"<rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>山河</title><itunes:author>小明</itunes:author>
        <item><title>下</title><pubDate>Tue, 02 Jan 2024 00:00:00 GMT</pubDate><guid>second</guid><enclosure url="https://jt.ximalaya.com/2" type="audio/x-m4a"/></item>
        <item><title>上</title><pubDate>Mon, 01 Jan 2024 00:00:00 GMT</pubDate><guid>first</guid><itunes:duration>1:02:03</itunes:duration><enclosure url="https://cdn.xmcdn.com/1"/></item>
        <item><title>重</title><guid>first</guid><enclosure url="https://cdn.xmcdn.com/1"/></item>
        <item><title>禁</title><enclosure url="file:///music"/></item><item><title>仅限应用</title></item></channel></rss>"#;
        let a = parse_feed(41, xml).unwrap();
        assert_eq!(a.show.host, "小明");
        assert_eq!(a.tracks.len(), 2);
        assert_eq!(a.tracks[0].title, "上");
        assert_eq!(a.tracks[0].ms, 3723000);
    }
    #[test]
    fn restrict_sources() {
        for s in [
            "ftp://xmcdn.com/a",
            "https://xmcdn.com.foo.org/a",
            "https://notxmcdn.com/song",
            "https://bad@xmcdn.com/a",
            "file:///etc/hosts",
        ] {
            assert!(media_url(s, false).is_none())
        }
        assert!(parse_feed(1, "<rss><channel><title>empty</title></channel></rss>").is_err());
        let raw = r#"{"results":[{"feedUrl":"https://www.ximalaya.com/album/89.xml","collectionName":"读诗"},{"feedUrl":"https://example.org/album/9.xml","collectionName":"irrelevant"}]}"#;
        assert_eq!(from_directory(raw).unwrap()[0].id, 89);
        assert_eq!(from_directory(raw).unwrap().len(), 1);
    }
}
