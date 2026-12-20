//! A separate profile namespace protects data from older installations.
//! Only show descriptors and bookmarks go to disk. Audio URLs live in RAM.
use crate::catalog::{Show, Track};
use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    sync::mpsc,
};

pub const SPEEDS: [f64; 6] = [1., 1.25, 1.5, 1.75, 2., 0.75];
pub fn home() -> PathBuf {
    let env = |k| {
        std::env::var_os(k)
            .filter(|p| !p.is_empty())
            .map(PathBuf::from)
    };
    env("GIZLET_SAVE_DIR")
        .unwrap_or_else(|| {
            env("XDG_DATA_HOME")
                .unwrap_or_else(|| env("HOME").unwrap_or_default().join(".local/share"))
                .join("dev.idy.xmly")
        })
        .join("native-v1")
}
#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Mark {
    pub show: u64,
    pub key: String,
    pub title: String,
    pub ms: u64,
    pub length: u64,
    pub finished: bool,
    pub reversed: bool,
}
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct Profile {
    pub recent: VecDeque<Show>,
    pub saved: VecDeque<Show>,
    pub marks: VecDeque<Mark>,
    pub queries: VecDeque<String>,
    pub speed: usize,
}
impl Profile {
    pub fn load(root: &Path) -> anyhow::Result<Self> {
        let path = root.join("listening.json");
        if !path.try_exists()? {
            return Ok(Self::default());
        }
        let mut s: Self = serde_json::from_reader(fs::File::open(path)?)?;
        s.speed %= SPEEDS.len();
        Ok(s)
    }
    pub fn remember(
        &mut self,
        show: &Show,
        t: &Track,
        ms: u64,
        length: u64,
        finished: bool,
        reversed: bool,
    ) {
        if self.recent.front() != Some(show) {
            self.recent.retain(|s| s.id != show.id);
            self.recent.push_front(show.clone());
            self.recent.truncate(40);
        }
        if let Some(last) = self
            .marks
            .front_mut()
            .filter(|m| m.show == show.id && m.key == t.key)
        {
            last.ms = ms;
            last.length = length;
            last.reversed = reversed;
            last.finished = finished;
            return;
        }
        self.marks.retain(|m| m.show != show.id || m.key != t.key);
        self.marks.push_front(Mark {
            show: show.id,
            key: t.key.clone(),
            title: t.title.clone(),
            ms,
            length,
            finished,
            reversed,
        });
        self.marks.truncate(5000);
    }
    pub fn mark(&self, id: u64, key: &str) -> Option<&Mark> {
        self.marks.iter().find(|m| m.show == id && m.key == key)
    }
    pub fn latest(&self, id: u64) -> Option<&Mark> {
        self.marks.iter().find(|m| m.show == id)
    }
    pub fn saved(&self, id: u64) -> bool {
        self.saved.iter().any(|s| s.id == id)
    }
    pub fn toggle(&mut self, show: Show) -> bool {
        if self.saved(show.id) {
            self.saved.retain(|s| s.id != show.id);
            false
        } else {
            self.saved.push_front(show);
            true
        }
    }
    pub fn query(&mut self, s: &str) {
        self.queries.retain(|q| q != s);
        self.queries.push_front(s.to_owned());
        self.queries.truncate(15);
    }
    fn save(&self, root: &Path) -> io::Result<()> {
        fs::create_dir_all(root)?;
        let path = root.join("listening.json");
        let tmp = root.join(format!(".listening-{}.tmp", std::process::id()));
        let mut file = fs::File::create(&tmp)?;
        file.write_all(&serde_json::to_vec(self)?)?;
        file.sync_all()?;
        fs::rename(tmp, path)
    }
}

/// Serialize snapshots off the rendering thread. A final snapshot is drained on shutdown.
pub struct Saver {
    tx: mpsc::Sender<Profile>,
    pub errors: mpsc::Receiver<()>,
    thread: std::thread::JoinHandle<()>,
}
impl Saver {
    pub fn new(root: PathBuf) -> Self {
        let (tx, rx) = mpsc::channel::<Profile>();
        let (err, errors) = mpsc::channel();
        let thread = std::thread::spawn(move || {
            while let Ok(mut state) = rx.recv() {
                for newer in rx.try_iter() {
                    state = newer;
                }
                if state.save(&root).is_err() {
                    let _ = err.send(());
                }
            }
        });
        Self { tx, errors, thread }
    }
    pub fn write(&self, profile: &Profile) {
        let _ = self.tx.send(profile.clone());
    }
    pub fn finish(self) {
        drop(self.tx);
        let _ = self.thread.join();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn independent_bookmarks_and_toggles() {
        let mut p = Profile::default();
        let s = Show::numbered(101);
        let mut t = Track {
            key: "a".into(),
            title: "1".into(),
            uri: "https://example.com/episode".into(),
            ms: 10000,
            date: String::new(),
        };
        p.remember(&s, &t, 3456, 10000, false, false);
        t.key = "b".into();
        p.remember(&s, &t, 7890, 10000, false, true);
        assert!(p.toggle(s.clone()));
        assert!(!p.toggle(s.clone()));
        let json = serde_json::to_string(&p).unwrap();
        assert!(!json.contains("example.com"));
        let p: Profile = serde_json::from_str(&json).unwrap();
        assert_eq!(p.recent.len(), 1);
        assert!(p.latest(s.id).unwrap().reversed);
        assert_eq!(p.mark(s.id, "a").unwrap().ms, 3456);
    }
}
