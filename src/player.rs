use crate::{
    audio::{Audio, Cmd, Event},
    catalog::{Album, Track},
    profile::{Profile, SPEEDS},
};
use std::{
    sync::Arc,
    time::{Duration, Instant},
};

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Status {
    Loading(u8),
    Playing,
    Paused,
    Finished,
    Failed,
}
#[derive(Default, Clone, Copy)]
pub enum Sleep {
    #[default]
    Off,
    End,
    At(Instant),
}
pub const TIMER_MINUTES: [u64; 6] = [0, 0, 10, 20, 30, 60];

pub struct Queue {
    pub album: Arc<Album>,
    pub index: usize,
    pub reversed: bool,
}
impl Queue {
    pub fn track(&self) -> &Track {
        &self.album.tracks[self.index]
    }
    pub fn slot(&self, index: usize) -> usize {
        order(self.album.tracks.len(), index, self.reversed)
    }
    pub fn adjacent(&self, delta: isize) -> Option<usize> {
        let i = self
            .index
            .checked_add_signed(if self.reversed { -delta } else { delta })?;
        (i < self.album.tracks.len()).then_some(i)
    }
}
pub fn order(len: usize, index: usize, reverse: bool) -> usize {
    if reverse { len - 1 - index } else { index }
}

pub struct Player {
    audio: Audio,
    pub queue: Option<Queue>,
    pub status: Status,
    pub ms: u64,
    pub length: u64,
    pub generation: u64,
    pub sleep: Sleep,
    pub error: String,
    pub timer_choice: usize,
    wanted: bool,
    started: bool,
    attempts: u8,
    retry: Option<Instant>,
    saved_at: Instant,
    sampled_at: Instant,
    volume: f64,
}
impl Player {
    pub fn new(audio: Audio) -> Self {
        Self {
            audio,
            queue: None,
            status: Status::Paused,
            ms: 0,
            length: 0,
            generation: 0,
            sleep: Sleep::Off,
            error: String::new(),
            timer_choice: 0,
            wanted: false,
            started: false,
            attempts: 0,
            retry: None,
            saved_at: Instant::now(),
            sampled_at: Instant::now(),
            volume: -1.,
        }
    }
    pub fn current(&self) -> Option<u64> {
        self.queue.as_ref().map(|q| q.album.show.id)
    }
    pub fn active(&self) -> bool {
        self.wanted
    }
    /// Interpolate only the motor animation between decoder reports. Stop
    /// extrapolating after a single sampling interval if the stream stalls.
    pub fn motor_ms(&self, speed: f64) -> f32 {
        let dt = if self.status == Status::Playing {
            self.sampled_at.elapsed().as_secs_f32().min(0.22)
        } else {
            0.
        };
        self.ms as f32 + dt * 1000. * speed as f32
    }
    fn send(&self, cmd: Cmd) {
        let _ = self.audio.tx.send(cmd);
    }
    pub fn volume(&mut self, v: f64) {
        if (v - self.volume).abs() > 0.001 {
            self.volume = v;
            self.send(Cmd::Volume(v))
        }
    }
    pub fn remember(&mut self, s: &mut Profile) {
        if let Some(q) = &self.queue
            && self.started
        {
            let done = self.status == Status::Finished;
            s.remember(
                &q.album.show,
                q.track(),
                self.ms,
                self.length,
                done,
                q.reversed,
            );
            self.saved_at = Instant::now();
        }
    }
    pub fn play(&mut self, s: &mut Profile, album: Arc<Album>, i: usize, reversed: bool) {
        if i >= album.tracks.len() {
            return;
        }
        self.remember(s);
        let item = &album.tracks[i];
        self.length = item.ms;
        self.ms = s
            .mark(album.show.id, &item.key)
            .filter(|m| !m.finished && (item.ms == 0 || m.ms < item.ms))
            .map_or(0, |m| m.ms);
        self.queue = Some(Queue {
            album,
            index: i,
            reversed,
        });
        self.started = false;
        self.attempts = 0;
        self.open(s);
    }
    fn open(&mut self, s: &Profile) {
        if let Some(q) = &self.queue {
            self.generation += 1;
            self.status = Status::Loading(0);
            self.error.clear();
            self.wanted = true;
            self.retry = None;
            self.send(Cmd::Open {
                id: self.generation,
                uri: q.track().uri.clone(),
                position: self.ms,
                speed: SPEEDS[s.speed],
            });
        }
    }
    pub fn skip(&mut self, s: &mut Profile, delta: isize) -> bool {
        if let Some(q) = &self.queue
            && let Some(i) = q.adjacent(delta)
        {
            self.play(s, q.album.clone(), i, q.reversed);
            true
        } else {
            false
        }
    }
    pub fn toggle(&mut self, s: &mut Profile) {
        if self.wanted {
            self.pause(s)
        } else {
            self.resume(s)
        }
    }
    pub fn pause(&mut self, s: &mut Profile) {
        if !self.wanted {
            return;
        }
        self.wanted = false;
        self.remember(s);
        if self.retry.take().is_some() {
            self.status = Status::Failed;
        } else {
            self.send(Cmd::Pause);
            self.status = Status::Paused;
        }
    }
    pub fn resume(&mut self, s: &mut Profile) {
        if self.wanted || self.queue.is_none() {
            return;
        }
        if self.status == Status::Finished {
            if !self.skip(s, 1) {
                self.ms = 0;
                self.started = false;
                self.open(s)
            }
        } else if self.status == Status::Failed {
            self.attempts = 0;
            self.open(s);
        } else {
            self.wanted = true;
            self.send(Cmd::Resume);
            self.status = Status::Loading(0)
        }
    }
    pub fn stop(&mut self, s: &mut Profile) {
        self.remember(s);
        self.generation += 1;
        self.wanted = false;
        self.started = false;
        self.retry = None;
        self.queue = None;
        self.status = Status::Paused;
        self.set_timer(0, Instant::now());
        self.send(Cmd::Stop);
    }
    pub fn seek(&mut self, s: &mut Profile, ms: u64) {
        if self.queue.is_none() || matches!(self.status, Status::Failed | Status::Finished) {
            return;
        }
        self.ms = if self.length > 0 {
            ms.min(self.length.saturating_sub(100))
        } else {
            ms
        };
        self.sampled_at = Instant::now();
        self.send(Cmd::Seek(self.ms));
        self.remember(s);
    }
    pub fn speed(&mut self, s: &mut Profile) {
        s.speed = (s.speed + 1) % SPEEDS.len();
        self.send(Cmd::Speed(SPEEDS[s.speed]));
    }
    pub fn set_timer(&mut self, i: usize, now: Instant) {
        self.timer_choice = i;
        self.sleep = match i {
            0 => Sleep::Off,
            1 => Sleep::End,
            _ => Sleep::At(now + Duration::from_secs(TIMER_MINUTES[i] * 60)),
        };
    }
    // Only the active generation can advance the queue, including when the
    // listener changes episodes during a buffer stall or a scheduled retry.
    pub fn tick(&mut self, s: &mut Profile, now: Instant) -> bool {
        let mut dirty = false;
        if let Sleep::At(t) = self.sleep
            && t <= now
        {
            self.set_timer(0, now);
            self.pause(s);
            dirty = true;
        }
        if self.retry.is_some_and(|t| t <= now) && self.wanted {
            self.open(s)
        }
        while let Ok((epoch, event)) = self.audio.rx.try_recv() {
            if epoch != self.generation || self.queue.is_none() {
                continue;
            }
            match event {
                Event::Ready { duration } => {
                    if duration > 0 {
                        self.length = duration
                    }
                }
                Event::Position(ms) => {
                    self.ms = ms;
                    self.sampled_at = now;
                }
                Event::Playing if self.wanted => {
                    self.status = Status::Playing;
                    self.started = true;
                    self.remember(s);
                    dirty = true;
                }
                Event::Paused if !self.wanted => {
                    self.status = Status::Paused;
                    self.remember(s);
                    dirty = true;
                }
                Event::Buffering(n) if self.wanted => self.status = Status::Loading(n),
                Event::End => {
                    self.ms = self.length;
                    self.status = Status::Finished;
                    self.started = true;
                    self.remember(s);
                    dirty = true;
                    let next = self.wanted && !matches!(self.sleep, Sleep::End);
                    self.wanted = false;
                    if !next || !self.skip(s, 1) {
                        self.set_timer(0, now);
                    }
                }
                Event::Error(msg) => {
                    self.error = msg;
                    self.remember(s);
                    dirty = true;
                    if self.started && self.wanted && self.attempts < 2 {
                        self.attempts += 1;
                        self.retry = Some(now + Duration::from_secs(self.attempts as u64));
                        self.status = Status::Loading(0);
                    } else {
                        self.wanted = false;
                        self.status = Status::Failed;
                    }
                }
                _ => {}
            }
        }
        if self.status == Status::Playing
            && now.saturating_duration_since(self.saved_at) >= Duration::from_secs(10)
        {
            self.remember(s);
            dirty = true;
        }
        dirty
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::Show;
    use std::sync::mpsc;
    fn setup() -> (Player, Profile, Arc<Album>, mpsc::Sender<(u64, Event)>) {
        let (tx, _) = mpsc::channel();
        let (events, rx) = mpsc::channel();
        let album = Album {
            show: Show::numbered(101),
            tracks: (0..1001)
                .map(|i| Track {
                    key: i.to_string(),
                    title: format!("第{i}集"),
                    uri: String::new(),
                    ms: 120000,
                    date: String::new(),
                })
                .collect(),
        };
        (
            Player::new(Audio { tx, rx }),
            Profile::default(),
            Arc::new(album),
            events,
        )
    }
    #[test]
    fn deep_automatic_advance_and_restore() {
        let (mut p, mut s, a, tx) = setup();
        p.play(&mut s, a.clone(), 599, false);
        tx.send((1, Event::End)).unwrap();
        p.tick(&mut s, Instant::now());
        assert_eq!(p.queue.as_ref().unwrap().index, 600);
        assert!(s.mark(101, "599").unwrap().finished);
        tx.send((2, Event::Playing)).unwrap();
        tx.send((2, Event::Position(50432))).unwrap();
        p.tick(&mut s, Instant::now());
        p.pause(&mut s);
        p.play(&mut s, a, 600, true);
        assert_eq!(p.ms, 50432);
        assert!(p.skip(&mut s, 1));
        assert_eq!(p.queue.as_ref().unwrap().index, 599);
        assert_eq!(p.ms, 0);
    }
    #[test]
    fn timer_stops_at_end_and_rejects_stale_events() {
        let (mut p, mut s, a, tx) = setup();
        let now = Instant::now();
        p.play(&mut s, a, 900, true);
        p.skip(&mut s, 1);
        p.set_timer(1, now);
        tx.send((1, Event::End)).unwrap();
        p.tick(&mut s, now);
        assert!(p.active());
        tx.send((2, Event::End)).unwrap();
        p.tick(&mut s, now);
        assert_eq!(p.status, Status::Finished);
        assert!(!p.active());
        p.toggle(&mut s);
        assert_eq!(p.queue.as_ref().unwrap().index, 898);
        p.set_timer(2, now);
        p.tick(&mut s, now + Duration::from_secs(600));
        assert!(!p.active());
    }
    #[test]
    fn seeks_are_bounded_and_retry_does_not_unpause() {
        let (mut p, mut s, a, tx) = setup();
        let now = Instant::now();
        p.play(&mut s, a, 0, false);
        tx.send((1, Event::Playing)).unwrap();
        p.tick(&mut s, now);
        p.seek(&mut s, u64::MAX);
        assert!(p.ms < 120000);
        tx.send((1, Event::Error("offline".into()))).unwrap();
        p.tick(&mut s, now);
        p.pause(&mut s);
        p.tick(&mut s, now + Duration::from_secs(2));
        assert!(!p.active());
        assert_eq!(p.generation, 1);
    }
}
