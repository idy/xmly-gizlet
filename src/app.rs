use crate::{
    catalog::{self, Album, Job, Network, Response, Show},
    phone::Pairing,
    player::{Player, Status, TIMER_MINUTES, order},
    profile::{Profile, SPEEDS},
    search::{KEYS, Keyboard},
};
use gizlet_device_input::Button::{self, *};
use qrcodegen::{QrCode, QrCodeEcc};
use std::{
    collections::{HashSet, VecDeque},
    sync::Arc,
    time::{Duration, Instant},
};

pub type Book = Arc<Album>;
pub const MENU: [(&str, &str); 6] = [
    ("最近收听", "History"),
    ("我的收藏", "Saved"),
    ("精选专辑", "Selections"),
    ("搜索专辑", "Search"),
    ("手机输入", "Phone input"),
    ("播放设置", "Listening"),
];
pub const PAGESIZE: usize = 7;

#[derive(Clone, Copy, PartialEq)]
pub enum Purpose {
    Listen,
    Browse,
}
pub enum Page {
    Shelf,
    Menu(usize),
    Library {
        title: String,
        shows: Vec<Show>,
        row: usize,
    },
    Fetch {
        show: Show,
        action: Purpose,
        failed: bool,
    },
    Lookup {
        term: String,
        failed: bool,
    },
    Episodes {
        album: Book,
        row: usize,
        reverse: bool,
        queue: bool,
    },
    Playing,
    Jump {
        album: Book,
        number: usize,
        place: usize,
    },
    Timer(usize),
    Settings(usize),
    Search(Keyboard),
    Phone(Option<Box<Pairing>>),
    Link(Show, Box<QrCode>),
}
impl Page {
    fn episodes(album: Book, index: usize, reverse: bool, queue: bool) -> Self {
        let row = order(album.tracks.len(), index, reverse);
        Self::Episodes {
            album,
            row,
            reverse,
            queue,
        }
    }
}

pub struct App {
    pub zh: bool,
    pub p: Player,
    pub profile: Profile,
    pub nav: Vec<Page>,
    pub shelf: Vec<Show>,
    pub selected: usize,
    pub slide: f32,
    pub toast: Option<(String, Instant)>,
    pub changed: bool,
    pub network: Network,
    books: VecDeque<Book>,
    in_flight: HashSet<u64>,
    attempted: HashSet<u64>,
    settled: Instant,
}
fn shift(i: usize, d: isize, len: usize) -> usize {
    i.saturating_add_signed(d).min(len.saturating_sub(1))
}
fn step(i: &mut usize, b: Button, len: usize, by: usize) {
    let d = match b {
        Up => -1,
        Down => 1,
        Left | L1 => -(by as isize),
        Right | R1 => by as isize,
        L2 => -70,
        R2 => 70,
        _ => 0,
    };
    *i = shift(*i, d, len);
}
pub fn labels(zh: bool, cn: &'static str, en: &'static str) -> &'static str {
    if zh { cn } else { en }
}
impl App {
    pub fn new(zh: bool, profile: Profile, p: Player, network: Network) -> Self {
        let mut app = Self {
            zh,
            p,
            profile,
            nav: vec![Page::Shelf],
            shelf: vec![],
            selected: 0,
            slide: 0.,
            toast: None,
            changed: false,
            books: VecDeque::new(),
            in_flight: HashSet::new(),
            attempted: HashSet::new(),
            settled: Instant::now(),
            network,
        };
        app.rebuild(None);
        app
    }
    pub fn active(&self) -> &Page {
        self.nav.last().expect("shelf")
    }
    fn rebuild(&mut self, prefer: Option<u64>) {
        let mut ids = HashSet::new();
        self.shelf = self
            .profile
            .recent
            .iter()
            .chain(&self.profile.saved)
            .cloned()
            .chain(catalog::selection())
            .filter(|s| ids.insert(s.id))
            .collect();
        self.selected = self
            .shelf
            .iter()
            .position(|s| Some(s.id) == prefer)
            .unwrap_or(0);
        self.slide = 0.;
        self.settled = Instant::now();
    }
    pub fn say(&mut self, cn: &'static str, en: &'static str) {
        self.message(labels(self.zh, cn, en).to_string())
    }
    fn message(&mut self, text: String) {
        self.toast = Some((text, Instant::now() + Duration::from_millis(1750)));
    }
    fn back(&mut self) {
        if self.nav.len() > 1 {
            self.nav.pop();
        }
        if let Some(Page::Library { title, shows, row }) = self.nav.last_mut() {
            let id = shows.get(*row).map(|s| s.id);
            if title == labels(self.zh, MENU[1].0, MENU[1].1) {
                *shows = self.profile.saved.iter().cloned().collect();
            }
            if title == labels(self.zh, MENU[0].0, MENU[0].1) {
                *shows = self.profile.recent.iter().cloned().collect();
            }
            *row = shows
                .iter()
                .position(|s| Some(s.id) == id)
                .unwrap_or_else(|| (*row).min(shows.len().saturating_sub(1)));
        }
        if matches!(self.active(), Page::Shelf) {
            let id = self.shelf[self.selected].id;
            self.rebuild(Some(id));
        }
    }
    fn push(&mut self, page: Page) {
        self.nav.push(page);
        self.toast = None;
    }
    pub fn album(&self, id: u64) -> Option<&Book> {
        self.books.iter().find(|b| b.show.id == id)
    }
    fn fetch(&mut self, id: u64) {
        if self.in_flight.insert(id) {
            self.attempted.insert(id);
            let _ = self.network.jobs.send(Job::Feed(id));
        }
    }
    pub fn accept(&mut self, r: Response) {
        match r {
            Response::Feed(id, value) => {
                self.in_flight.remove(&id);
                let action = match self.active() {
                    Page::Fetch { show, action, .. } if show.id == id => Some(*action),
                    _ => None,
                };
                if let Some(a) = value {
                    let a = Arc::new(a);
                    if let Some(s) = self.shelf.iter_mut().find(|s| s.id == id) {
                        s.artwork.clone_from(&a.show.artwork);
                    }
                    self.books.retain(|x| x.show.id != id);
                    self.books.push_front(a.clone());
                    if let Some(evicted) = self.books.get(6) {
                        self.attempted.remove(&evicted.show.id);
                    }
                    self.books.truncate(6);
                    if let Some(action) = action {
                        self.nav.pop();
                        self.enter(a, action)
                    }
                } else if action.is_some()
                    && let Some(Page::Fetch { failed, .. }) = self.nav.last_mut()
                {
                    *failed = true;
                }
            }
            Response::Results(term, shows) => {
                if !matches!(self.active(),Page::Lookup{term:t,..} if *t==term) {
                    return;
                }
                if let Some(shows) = shows {
                    self.nav.pop();
                    self.push(Page::Library {
                        title: term,
                        shows,
                        row: 0,
                    });
                } else if let Some(Page::Lookup { failed, .. }) = self.nav.last_mut() {
                    *failed = true;
                }
            }
            Response::Art(..) => unreachable!("owned by the renderer"),
        }
    }
    fn enter(&mut self, a: Book, action: Purpose) {
        let mark = self.profile.latest(a.show.id);
        let pos = mark.and_then(|m| a.tracks.iter().position(|t| t.key == m.key));
        let reverse = mark.is_some_and(|m| m.reversed);
        let mut i = pos.unwrap_or(0);
        if pos.is_some() && mark.is_some_and(|m| m.finished) && action == Purpose::Listen {
            i = i
                .checked_add_signed(if reverse { -1 } else { 1 })
                .filter(|n| *n < a.tracks.len())
                .unwrap_or(i);
        }
        if action == Purpose::Listen {
            self.play(a, i, reverse);
        } else {
            self.push(Page::episodes(a, i, reverse, false));
        }
    }
    fn open(&mut self, show: Show, action: Purpose) {
        if self.p.current() == Some(show.id)
            && let Some(q) = &self.p.queue
        {
            if action == Purpose::Listen {
                self.p.resume(&mut self.profile);
                self.push(Page::Playing)
            } else {
                self.push(Page::episodes(q.album.clone(), q.index, q.reversed, false))
            }
        } else if let Some(book) = self.album(show.id).cloned() {
            self.enter(book, action)
        } else {
            self.fetch(show.id);
            self.push(Page::Fetch {
                show,
                action,
                failed: false,
            })
        }
    }
    fn play(&mut self, a: Book, i: usize, reverse: bool) {
        if self
            .p
            .queue
            .as_ref()
            .is_some_and(|q| q.album.show.id == a.show.id && q.track().key == a.tracks[i].key)
            && self.p.status != Status::Finished
        {
            self.p.queue.as_mut().unwrap().reversed = reverse;
            self.p.resume(&mut self.profile);
        } else {
            self.p.play(&mut self.profile, a, i, reverse)
        }
        self.changed = true;
        if !matches!(self.active(), Page::Playing) {
            self.push(Page::Playing)
        }
    }
    fn now(&mut self) {
        if self.p.queue.is_some() {
            self.push(Page::Playing)
        } else if let Some(a) = self.profile.recent.front() {
            self.open(a.clone(), Purpose::Listen)
        } else {
            self.open(self.shelf[self.selected].clone(), Purpose::Listen)
        }
    }
    fn favorite(&mut self, show: Show) {
        if self.profile.toggle(show) {
            self.say("已加入收藏", "Saved")
        } else {
            self.say("已取消收藏", "Removed")
        }
        self.changed = true;
    }
    fn search(&mut self) {
        let mut k = Keyboard::default();
        k.update(&self.profile);
        self.push(Page::Search(k));
    }
    pub fn input(&mut self, c: char) {
        if let Some(Page::Search(k)) = self.nav.last_mut()
            && !c.is_control()
            && k.text.chars().count() < 64
        {
            k.text.push(c);
            k.update(&self.profile);
        }
    }
    fn lookup(&mut self, term: String) {
        let term = term.trim().to_string();
        if term.is_empty() {
            return;
        }
        self.profile.query(&term);
        self.changed = true;
        if let Ok(n) = term.parse::<u64>()
            && n > 0
        {
            self.open(Show::numbered(n), Purpose::Browse);
            return;
        }
        let _ = self.network.jobs.send(Job::Search(term.clone()));
        self.push(Page::Lookup {
            term,
            failed: false,
        })
    }
    fn show_link(&mut self, show: Show) {
        if let Ok(qr) = QrCode::encode_text(&show.web(), QrCodeEcc::Medium) {
            self.push(Page::Link(show, Box::new(qr)))
        }
    }
    fn phone(&mut self) {
        self.push(Page::Phone(Pairing::open().map(Box::new)))
    }
    fn library(&mut self, which: usize) {
        let (cn, en) = MENU[which];
        let shows = match which {
            0 => self.profile.recent.iter().cloned().collect(),
            1 => self.profile.saved.iter().cloned().collect(),
            2 => catalog::selection(),
            3 => return self.search(),
            4 => return self.phone(),
            _ => return self.push(Page::Settings(0)),
        };
        self.push(Page::Library {
            title: labels(self.zh, cn, en).to_owned(),
            shows,
            row: 0,
        });
    }
    pub fn update(&mut self, now: Instant, dt: f32) {
        self.changed |= self.p.tick(&mut self.profile, now);
        if self.toast.as_ref().is_some_and(|(_, t)| now >= *t) {
            self.toast = None;
        }
        self.slide *= (-17. * dt).exp();
        if self.slide.abs() < 0.002 {
            self.slide = 0.
        }
        if matches!(self.active(), Page::Shelf)
            && now.saturating_duration_since(self.settled) > Duration::from_millis(240)
            && self.in_flight.is_empty()
        {
            // Prefetch just the selected sleeve and its neighbours after the dial settles.
            for offset in [0, 1, -1] {
                let i = (self.selected as isize + offset).rem_euclid(self.shelf.len() as isize)
                    as usize;
                let id = self.shelf[i].id;
                if !self.attempted.contains(&id) {
                    self.fetch(id);
                    break;
                }
            }
        }
        if let Some(Page::Phone(Some(pair))) = self.nav.last_mut() {
            if now >= pair.until {
                self.back();
                self.say("二维码已过期", "Code expired")
            } else if let Some(text) = pair.poll() {
                self.back();
                self.lookup(text)
            }
        }
    }
    fn speed(&mut self) {
        self.p.speed(&mut self.profile);
        self.changed = true;
        self.message(format!("{} ×", SPEEDS[self.profile.speed]));
    }
    pub fn press(&mut self, b: Button) {
        self.toast = None;
        let last = self.nav.last_mut().unwrap();
        match last {
            Page::Shelf => match b {
                Left | Right | L1 | R1 => {
                    let d = if matches!(b, Left | L1) { -1 } else { 1 };
                    self.selected =
                        (self.selected as isize + d).rem_euclid(self.shelf.len() as isize) as usize;
                    self.slide = (self.slide + d as f32).clamp(-1.5, 1.5);
                    self.settled = Instant::now();
                }
                Up | B => self.push(Page::Menu(0)),
                A | Down => self.open(
                    self.shelf[self.selected].clone(),
                    if b == A {
                        Purpose::Listen
                    } else {
                        Purpose::Browse
                    },
                ),
                X => self.search(),
                Y => self.favorite(self.shelf[self.selected].clone()),
                Start => self.now(),
                Select => self.push(Page::Timer(self.p.timer_choice)),
                _ => {}
            },
            Page::Menu(row) => match b {
                A => {
                    let i = *row;
                    self.library(i)
                }
                B => self.back(),
                Start => self.now(),
                _ => step(row, b, MENU.len(), 1),
            },
            Page::Library { shows, row, .. } => match b {
                B => self.back(),
                Start => self.now(),
                X => self.search(),
                A | Y | Select if !shows.is_empty() => {
                    let show = shows[*row].clone();
                    match b {
                        A => self.open(show, Purpose::Browse),
                        Y => self.open(show, Purpose::Listen),
                        _ => self.show_link(show),
                    }
                }
                _ => step(row, b, shows.len(), PAGESIZE),
            },
            Page::Fetch { show, failed, .. } => match b {
                B => self.back(),
                A if *failed => {
                    *failed = false;
                    let id = show.id;
                    self.fetch(id);
                }
                Select if *failed => {
                    let show = show.clone();
                    self.show_link(show)
                }
                _ => {}
            },
            Page::Lookup { term, failed } => match b {
                B => self.back(),
                A if *failed => {
                    *failed = false;
                    let _ = self.network.jobs.send(Job::Search(term.clone()));
                }
                _ => {}
            },
            Page::Episodes {
                album,
                row,
                reverse,
                queue,
            } => {
                let n = album.tracks.len();
                match b {
                    B => self.back(),
                    A => {
                        let i = order(n, *row, *reverse);
                        let (a, r, q) = (album.clone(), *reverse, *queue);
                        if q {
                            self.nav.pop();
                        }
                        self.play(a, i, r)
                    }
                    Y => {
                        let s = album.show.clone();
                        self.favorite(s)
                    }
                    X => {
                        *reverse = !*reverse;
                        *row = n - 1 - *row;
                        let r = *reverse;
                        self.say(
                            if r { "最新在前" } else { "最早在前" },
                            if r { "Newest first" } else { "Oldest first" },
                        );
                    }
                    Select => {
                        let s = album.show.clone();
                        self.show_link(s)
                    }
                    Right => {
                        let number = order(n, *row, *reverse) + 1;
                        let book = album.clone();
                        self.push(Page::Jump {
                            album: book,
                            number,
                            place: 0,
                        });
                    }
                    Left => {
                        let key = self
                            .p
                            .queue
                            .as_ref()
                            .filter(|q| q.album.show.id == album.show.id)
                            .map(|q| &q.track().key)
                            .or_else(|| self.profile.latest(album.show.id).map(|m| &m.key));
                        *row = key
                            .and_then(|k| album.tracks.iter().position(|t| t.key == *k))
                            .map_or(0, |i| order(n, i, *reverse));
                    }
                    Start if *queue => self.back(),
                    Start => self.now(),
                    _ => step(row, b, n, PAGESIZE),
                }
            }
            Page::Jump {
                album,
                number,
                place,
            } => {
                let max = album.tracks.len();
                let unit = 10usize.pow(*place as u32);
                match b {
                    B => self.back(),
                    Left if unit * 10 <= max => *place += 1,
                    Right => *place = place.saturating_sub(1),
                    Up | Down => {
                        let digit = *number / unit % 10;
                        let new_digit = (digit + if b == Up { 1 } else { 9 }) % 10;
                        *number = *number - digit * unit + new_digit * unit;
                    }
                    A if (1..=max).contains(number) => {
                        let target = *number - 1;
                        self.back();
                        if let Some(Page::Episodes { row, reverse, .. }) = self.nav.last_mut() {
                            *row = order(max, target, *reverse);
                        }
                    }
                    A => self.say("请选择范围内的集数", "Choose a number within the list"),
                    _ => {}
                }
            }
            Page::Playing => {
                match b {
                    A => self.p.toggle(&mut self.profile),
                    B => self.back(),
                    Up | Y | Start => {
                        if let Some(q) = &self.p.queue {
                            self.push(Page::episodes(q.album.clone(), q.index, q.reversed, true));
                        }
                    }
                    L1 | R1 => {
                        if !self.p.skip(&mut self.profile, if b == L1 { -1 } else { 1 }) {
                            self.say("已经到头了", "End of list")
                        }
                    }
                    Left | Right => {
                        let pos = if b == Left {
                            self.p.ms.saturating_sub(15000)
                        } else {
                            self.p.ms.saturating_add(30000)
                        };
                        self.p.seek(&mut self.profile, pos)
                    }
                    X => self.speed(),
                    Select => self.push(Page::Timer(self.p.timer_choice)),
                    Down => {
                        self.nav.truncate(1);
                        self.rebuild(self.p.current());
                    }
                    _ => {}
                }
                self.changed = true;
            }
            Page::Timer(row) => match b {
                B => self.back(),
                A => {
                    self.p.set_timer(*row, Instant::now());
                    self.back();
                    self.say("定时设置已更新", "Timer updated")
                }
                _ => step(row, b, TIMER_MINUTES.len(), 1),
            },
            Page::Settings(row) => match b {
                B => self.back(),
                A => match *row {
                    0 => self.speed(),
                    1 => self.push(Page::Timer(self.p.timer_choice)),
                    _ => {
                        self.p.stop(&mut self.profile);
                        self.changed = true;
                        self.back();
                    }
                },
                _ => step(row, b, 3, 1),
            },
            Page::Search(k) => match b {
                B if k.choice.is_some() => k.choice = None,
                B if !k.text.is_empty() => {
                    k.text.pop();
                    k.update(&self.profile)
                }
                B => self.back(),
                X => {
                    k.text.clear();
                    k.update(&self.profile)
                }
                Y => self.phone(),
                Start => {
                    if let Some(s) = k.current() {
                        let s = s.to_owned();
                        self.lookup(s)
                    }
                }
                A if k.choice.is_none() => {
                    let c = KEYS[k.key] as char;
                    self.input(c.to_ascii_lowercase())
                }
                A => {
                    if let Some(s) = k.current() {
                        let s = s.to_owned();
                        self.lookup(s)
                    }
                }
                L1 => k.choice = None,
                R1 => k.choice = Some(0),
                Left if k.choice.is_some() => k.choice = None,
                Up | Down if k.choice.is_some() => {
                    step(k.choice.as_mut().unwrap(), b, k.matches.len(), 1)
                }
                _ if k.choice.is_none() => match b {
                    Left if k.key % 6 > 0 => k.key -= 1,
                    Right if k.key % 6 < 5 => k.key += 1,
                    Right => k.choice = Some(0),
                    Down if k.key < 30 => k.key += 6,
                    Up if k.key >= 6 => k.key -= 6,
                    _ => {}
                },
                _ => {}
            },
            Page::Phone(_) | Page::Link(..) => {
                if matches!(b, A | B) {
                    self.back()
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        audio::{Audio, Cmd, Event},
        catalog::Track,
    };
    use std::sync::mpsc;
    struct Rig {
        app: App,
        events: mpsc::Sender<(u64, Event)>,
        cmds: mpsc::Receiver<Cmd>,
    }
    fn rig() -> Rig {
        let (tx, cmds) = mpsc::channel();
        let (events, rx) = mpsc::channel();
        let network = Network {
            jobs: mpsc::channel().0,
            events: mpsc::channel().1,
            art: mpsc::sync_channel(1).0,
        };
        let mut app = App::new(
            true,
            Profile::default(),
            Player::new(Audio { tx, rx }),
            network,
        );
        let show = app.shelf[0].clone();
        let tracks = (1..=628)
            .map(|n| Track {
                key: n.to_string(),
                title: format!("第{n}集"),
                uri: String::new(),
                ms: 600_000,
                date: String::new(),
            })
            .collect();
        app.books.push_front(Arc::new(Album { show, tracks }));
        Rig { app, events, cmds }
    }
    #[test]
    fn dial_preserves_selection_across_order_changes_and_back() {
        let mut r = rig();
        let a = &mut r.app;
        for b in [Down, Right, Left, Up, Up, Up, Up, Left, Up, A, X, A] {
            a.press(b);
        }
        let q = a.p.queue.as_ref().unwrap();
        assert_eq!(q.track().key, "141");
        assert!(q.reversed);
        assert!(matches!(r.cmds.recv().unwrap(), Cmd::Open { .. }));
        a.press(B);
        assert!(matches!(
            a.active(),
            Page::Episodes {
                row: 487,
                reverse: true,
                ..
            }
        ));
        a.press(B);
        assert!(matches!(a.active(), Page::Shelf));
    }
    #[test]
    fn a_toggles_once_and_queue_picks_the_actual_episode() {
        let mut r = rig();
        let a = &mut r.app;
        a.press(A);
        r.events.send((1, Event::Playing)).unwrap();
        a.update(Instant::now(), 0.01);
        for b in [A, A, Right, Left, Y, Down, A] {
            a.press(b);
        }
        assert_eq!(a.p.queue.as_ref().unwrap().track().key, "2");
        assert!(matches!(a.active(), Page::Playing));
        assert!(matches!(
            r.cmds.try_iter().collect::<Vec<_>>().as_slice(),
            [
                Cmd::Open { .. },
                Cmd::Pause,
                Cmd::Resume,
                Cmd::Seek(30000),
                Cmd::Seek(15000),
                Cmd::Open { .. }
            ]
        ));
    }
    #[test]
    fn cancelled_request_cannot_autoplay() {
        let mut r = rig();
        let a = &mut r.app;
        a.press(Right);
        a.press(A);
        let show = a.shelf[1].clone();
        a.press(B);
        let tracks = a.books[0].tracks.clone();
        a.accept(Response::Feed(show.id, Some(Album { show, tracks })));
        assert!(a.p.queue.is_none());
        assert!(matches!(a.active(), Page::Shelf));
    }
    #[test]
    fn resume_matches_identity_after_new_episodes_arrive() {
        let mut r = rig();
        let a = &mut r.app;
        let mut album = a.books.pop_front().unwrap();
        a.profile.remember(
            &album.show,
            &album.tracks[332],
            101000,
            600000,
            false,
            false,
        );
        Arc::get_mut(&mut album).unwrap().tracks.remove(0);
        a.books.push_back(album);
        a.press(A);
        let q = a.p.queue.as_ref().unwrap();
        assert_eq!(q.index, 331);
        assert_eq!(q.track().key, "333");
        assert_eq!(a.p.ms, 101000);
    }
    #[test]
    fn queue_and_search_can_be_cancelled_without_a_second_player() {
        let mut r = rig();
        let a = &mut r.app;
        for b in [A, Y, R1, R1, B, Down, X, A, B, B] {
            a.press(b);
        }
        assert!(matches!(a.active(), Page::Shelf));
        assert_eq!(r.cmds.try_iter().count(), 1);
    }
}
