use crate::{
    catalog::art_path,
    player::{Player, Status},
    profile::Profile,
};
use rayui::media::{self, Action, Command, Info, Item, Session, State};
use std::path::{Path, PathBuf};

#[derive(Default)]
pub struct Dock {
    session: Session,
    current: Option<(u64, u64, bool)>,
    list: Option<(u64, bool, usize)>,
    reported: Option<(State, u64)>,
    art: Option<PathBuf>,
}
fn window(len: usize, slot: usize) -> std::ops::Range<usize> {
    let start = slot.saturating_sub(100).min(len.saturating_sub(200));
    start..(start + 200).min(len)
}
impl Dock {
    pub fn handle(&mut self, p: &mut Player, s: &mut Profile) -> bool {
        let mut changed = false;
        p.volume(media::music_volume() as f64);
        while let Some(cmd) = self.session.poll() {
            changed = true;
            match cmd {
                Command::Play => p.resume(s),
                Command::Pause => p.pause(s),
                Command::Stop => p.stop(s),
                Command::Next => {
                    p.skip(s, 1);
                }
                Command::Previous => {
                    p.skip(s, -1);
                }
                Command::Seek(sec) => p.seek(s, (sec * 1000.) as u64),
                Command::SkipTo(index) => {
                    if let (Some((id, rev, start)), Some(q)) = (self.list, &p.queue)
                        && id == q.album.show.id
                        && rev == q.reversed
                        && index < 200
                        && start + index < q.album.tracks.len()
                    {
                        p.play(s, q.album.clone(), q.slot(start + index), rev)
                    }
                }
            }
        }
        changed
    }
    pub fn update(&mut self, p: &Player, root: &Path, zh: bool, cover_ready: bool) {
        let Some(q) = &p.queue else {
            if self.current.take().is_some() {
                self.session.end();
                self.list = None;
                self.reported = None;
            }
            return;
        };
        let show = &q.album.show;
        let index = q.slot(q.index);
        let range = window(q.album.tracks.len(), index);
        let key = (show.id, q.reversed, range.start);
        if self.list != Some(key) {
            self.list = Some(key);
            self.session.set_list(
                if zh { "选集" } else { "Episodes" },
                range.clone().map(|i| {
                    let t = &q.album.tracks[q.slot(i)];
                    Item::new(&t.title, Some(&t.date))
                }),
            );
        }
        self.session.set_current(Some(index - range.start));
        let info = (p.generation, p.length, cover_ready);
        if self.current != Some(info) {
            self.current = Some(info);
            self.reported = None;
            let path = art_path(root, show.id);
            self.art = path.is_file().then_some(path);
            self.session.set_info(&Info {
                title: &q.track().title,
                artist: Some(&show.host),
                album: Some(&show.name),
                art: self.art.as_deref(),
                duration: (p.length > 0).then_some(p.length as f64 / 1000.),
            });
        }
        let mut actions = Action::PLAY | Action::PAUSE | Action::STOP | Action::SKIP_TO;
        if p.length > 0 {
            actions |= Action::SEEK
        }
        if q.adjacent(1).is_some() {
            actions |= Action::NEXT
        }
        if q.adjacent(-1).is_some() {
            actions |= Action::PREVIOUS
        }
        self.session.set_actions(actions);
        let state = match p.status {
            Status::Playing => State::Playing,
            Status::Failed => State::Stopped,
            _ => State::Paused,
        };
        if self
            .reported
            .is_none_or(|(prev, pos)| prev != state || pos.abs_diff(p.ms) >= 2500)
        {
            self.session.set_state(state, Some(p.ms as f64 / 1000.));
            self.reported = Some((state, p.ms))
        }
    }
}
#[test]
fn system_queue_follows_long_books() {
    for len in [1, 40, 200, 201, 2000] {
        for i in 0..len {
            let w = window(len, i);
            assert!(w.contains(&i) && w.len() <= 200 && w.end <= len);
        }
    }
}
