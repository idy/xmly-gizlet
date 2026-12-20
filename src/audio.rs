//! A single worker owns GStreamer. The controller deals only in milliseconds
//! and tags each open so even events already queued belong to the right item.
use gst::{ClockTime, MessageView, State, prelude::*};
use gstreamer as gst;
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::time::{Duration, Instant};

pub enum Cmd {
    Open {
        id: u64,
        uri: String,
        position: u64,
        speed: f64,
    },
    Pause,
    Resume,
    Stop,
    Seek(u64),
    Speed(f64),
    Volume(f64),
}

#[derive(Debug)]
pub enum Event {
    Ready { duration: u64 },
    Position(u64),
    Playing,
    Paused,
    Buffering(u8),
    End,
    Error(String),
}

pub struct Audio {
    pub tx: Sender<Cmd>,
    pub rx: Receiver<(u64, Event)>,
}

/// The worker exits and releases the pipeline when its last sender is dropped.
/// Silent playback still uses the pipeline clock and a real decoder.
pub fn start(silent: bool) -> Audio {
    let (tx, commands) = mpsc::channel();
    let (events, rx) = mpsc::channel();
    std::thread::spawn(move || {
        let mut current: Option<(u64, Track)> = None;
        let mut volume = 1.0;
        loop {
            // One command and a bounded bus drain per turn keep both responsive.
            let command = if let Some((_, track)) = &current {
                let interval = if track.reported.is_some() { 100 } else { 20 };
                commands.recv_timeout(Duration::from_millis(interval))
            } else {
                commands.recv().map_err(Into::into)
            };
            match command {
                Err(RecvTimeoutError::Disconnected) => break,
                Err(RecvTimeoutError::Timeout) => (),
                Ok(Cmd::Open {
                    id,
                    uri,
                    position,
                    speed,
                }) => {
                    // Drop the old pipeline and its bus before changing generations.
                    current = None;
                    match Track::open(&uri, position, speed, volume, silent) {
                        Ok(track) => current = Some((id, track)),
                        Err(reason) => {
                            let _ = events.send((id, Event::Error(reason.into())));
                        }
                    }
                }
                Ok(Cmd::Stop) => current = None,
                Ok(cmd) => {
                    if let Cmd::Volume(v) = cmd
                        && v.is_finite()
                    {
                        volume = v.clamp(0.0, 1.0);
                    }
                    if let Some((_, track)) = &mut current {
                        match cmd {
                            Cmd::Pause => track.play = false,
                            Cmd::Resume => track.play = true,
                            Cmd::Seek(ms) => track.seek = Some(ms),
                            Cmd::Speed(rate) if rate.is_finite() => {
                                track.speed = rate.clamp(0.75, 2.0)
                            }
                            Cmd::Volume(_) => track.player.set_property("volume", volume),
                            _ => (),
                        }
                    }
                }
            }
            if let Some((id, track)) = &mut current {
                let emit = |event| {
                    let _ = events.send((*id, event));
                };
                match track.poll(emit) {
                    Ok(false) => continue,
                    Ok(true) => emit(Event::End),
                    Err(reason) => emit(Event::Error(reason.into())),
                }
                current = None;
            }
        }
    });
    Audio { tx, rx }
}

struct Track {
    player: gst::Element,
    bus: gst::Bus,
    play: bool,
    buffered: u8,
    seek: Option<u64>,
    speed: f64,
    applied_speed: f64,
    duration: Option<u64>,
    reported: Option<State>,
    last_sample: Instant,
    last_position: Option<u64>,
    last_progress: Instant,
}

impl Drop for Track {
    fn drop(&mut self) {
        let _ = self.player.set_state(State::Null);
    }
}

impl Track {
    fn open(
        uri: &str,
        position: u64,
        speed: f64,
        volume: f64,
        silent: bool,
    ) -> Result<Self, &'static str> {
        let url = url::Url::parse(uri).map_err(|_| "无效的音频地址")?;
        let local = uri.starts_with("file:///") && !url.has_host();
        let remote = url.scheme() == "https"
            && url.has_host()
            && url.username().is_empty()
            && url.password().is_none();
        if !local && !remote {
            return Err("仅支持本地文件或公开的 HTTPS 音频");
        }
        if !speed.is_finite() {
            return Err("无效的播放速度");
        }

        gst::init().map_err(|_| "无法初始化 GStreamer")?;
        let player = gst::ElementFactory::make("playbin")
            .property_from_str("flags", "audio+soft-volume")
            .property("uri", url.as_str())
            .property("volume", volume)
            .build()
            .map_err(|_| "缺少 GStreamer 播放组件")?;
        if silent {
            let sink = gst::ElementFactory::make("fakesink")
                .property("sync", true)
                .build()
                .map_err(|_| "缺少 GStreamer 测试音频输出")?;
            player.set_property("audio-sink", sink);
        }
        // Rate seeks also work without the optional pitch-preserving filter.
        if let Ok(tempo) = gst::ElementFactory::make("scaletempo").build() {
            player.set_property("audio-filter", tempo);
        }
        let track = Self {
            bus: player.bus().ok_or("无法创建音频消息总线")?,
            player,
            play: true,
            buffered: 100,
            seek: (position > 0 || speed != 1.0).then_some(position),
            speed: speed.clamp(0.75, 2.0),
            applied_speed: 1.0,
            duration: None,
            reported: None,
            last_sample: Instant::now(),
            last_position: None,
            last_progress: Instant::now(),
        };
        track
            .player
            .set_state(State::Paused)
            .map_err(|_| "无法打开音频")?;
        Ok(track)
    }

    /// Returns true at EOS. Never forward GStreamer diagnostics containing URLs.
    fn poll(&mut self, emit: impl Fn(Event)) -> Result<bool, &'static str> {
        for message in self.bus.iter().take(64) {
            match message.view() {
                MessageView::Eos(_) => return Ok(true),
                MessageView::Error(message) => {
                    let error = message.error();
                    return Err(match error.kind::<gst::ResourceError>() {
                        Some(
                            gst::ResourceError::Busy
                            | gst::ResourceError::OpenWrite
                            | gst::ResourceError::Write,
                        ) => "音频输出设备不可用",
                        Some(gst::ResourceError::NotFound) => "找不到音频文件",
                        Some(gst::ResourceError::NotAuthorized) => "无法访问该音频",
                        Some(_) => "读取音频失败，请检查文件或网络",
                        None if error.is::<gst::StreamError>() => "不支持的音频格式或文件损坏",
                        None => "音频播放失败，请检查解码器和输出设备",
                    });
                }
                MessageView::DurationChanged(_) => self.duration = None,
                MessageView::Buffering(b) => {
                    self.buffered = b.percent().clamp(0, 100) as u8;
                    if self.play {
                        emit(Event::Buffering(self.buffered));
                        self.reported = None;
                    }
                }
                _ => (),
            }
        }
        if self.last_progress.elapsed() > Duration::from_secs(30) {
            return Err("音频加载超时，请重试");
        }
        // A zero timeout observes preroll and flushing seek completion without
        // blocking the worker. Commands arriving during either update the target.
        let (result, state, _) = self.player.state(ClockTime::ZERO);
        if result.map_err(|_| "音频设备或解码器不可用")? == gst::StateChangeSuccess::Async
        {
            return Ok(false);
        }
        if self.duration.is_none() {
            let duration = self
                .player
                .query_duration::<ClockTime>()
                .map_or(0, |t| t.mseconds());
            self.duration = Some(duration);
            emit(Event::Ready { duration });
        }
        if self.seek.is_some() || self.speed != self.applied_speed {
            let pos = self
                .seek
                .take()
                .or_else(|| self.position())
                .ok_or("无法获取播放位置")?;
            let duration = self.duration.unwrap_or(0);
            let pos = if duration > 0 { pos.min(duration) } else { pos };
            let start =
                ClockTime::try_from(Duration::from_millis(pos)).map_err(|_| "无效的播放位置")?;
            self.player
                .seek(
                    self.speed,
                    gst::SeekFlags::FLUSH | gst::SeekFlags::ACCURATE,
                    gst::SeekType::Set,
                    start,
                    gst::SeekType::None,
                    ClockTime::NONE,
                )
                .map_err(|_| "该音频不支持跳转或变速")?;
            self.applied_speed = self.speed;
            self.reported = None;
            return Ok(false);
        }
        // Automatic buffering pauses must never override the user's pause.
        let target = if self.play && self.buffered == 100 {
            State::Playing
        } else {
            State::Paused
        };
        if state != target {
            self.player
                .set_state(target)
                .map_err(|_| "无法切换播放状态")?;
            return Ok(false);
        }
        if self.play && self.buffered < 100 {
            if self.reported.take().is_some() {
                emit(Event::Buffering(self.buffered));
            }
            return Ok(false);
        }
        let changed = self.reported != Some(state);
        if changed || !self.play {
            self.last_progress = Instant::now();
        }
        if changed || (self.play && self.last_sample.elapsed() >= Duration::from_millis(200)) {
            if let Some(pos) = self.position() {
                if self.last_position.replace(pos) != Some(pos) {
                    self.last_progress = Instant::now();
                }
                emit(Event::Position(pos));
            }
            self.last_sample = Instant::now();
        }
        if changed {
            self.reported = Some(state);
            emit(if self.play {
                Event::Playing
            } else {
                Event::Paused
            });
        }
        Ok(false)
    }

    fn position(&self) -> Option<u64> {
        self.player
            .query_position::<ClockTime>()
            .map(|t| t.mseconds())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn wait(audio: &Audio, id: u64, matches: impl Fn(&Event) -> bool) {
        let deadline = Instant::now() + Duration::from_secs(5);
        loop {
            let (generation, event) = audio
                .rx
                .recv_timeout(deadline.saturating_duration_since(Instant::now()))
                .unwrap();
            assert_eq!(generation, id);
            if matches(&event) {
                return;
            }
            assert!(
                !matches!(event, Event::Error(_) | Event::End),
                "unexpected {event:?}"
            );
        }
    }

    #[test]
    fn wav_preroll_pause_seek_resume_and_end() {
        // Three seconds of mono, 16-bit PCM at 8 kHz.
        let size = 3 * 8000 * 2u32;
        let mut wav = b"RIFF".to_vec();
        wav.extend((size + 36).to_le_bytes());
        wav.extend(b"WAVEfmt \x10\0\0\0\x01\0\x01\0");
        wav.extend(8000u32.to_le_bytes());
        wav.extend(16000u32.to_le_bytes());
        wav.extend(b"\x02\0\x10\0data");
        wav.extend(size.to_le_bytes());
        wav.resize(44 + size as usize, 0);
        let path = std::env::temp_dir().join(format!("xmly-wav-{}.wav", std::process::id()));
        fs::write(&path, wav).unwrap();
        let uri = url::Url::from_file_path(&path).unwrap().to_string();
        let audio = start(true);
        let send = |cmd| audio.tx.send(cmd).unwrap();
        let until = |expected: fn(&Event) -> bool| wait(&audio, 1, expected);
        // A pause queued during preroll affects only this generation.
        send(Cmd::Open {
            id: 0,
            uri: uri.clone(),
            position: 0,
            speed: 1.0,
        });
        send(Cmd::Pause);
        wait(&audio, 0, |e| matches!(e, Event::Paused));
        send(Cmd::Open {
            id: 1,
            uri,
            position: 500,
            speed: 1.25,
        });
        until(|e| matches!(e, Event::Ready { duration: 3000 }));
        until(|e| matches!(e, Event::Position(500..=1000)));
        until(|e| matches!(e, Event::Playing));
        send(Cmd::Pause);
        until(|e| matches!(e, Event::Paused));
        send(Cmd::Volume(0.3));
        send(Cmd::Speed(2.0));
        send(Cmd::Seek(2200));
        until(|e| matches!(e, Event::Position(2190..=2210)));
        until(|e| matches!(e, Event::Paused));
        send(Cmd::Resume);
        until(|e| matches!(e, Event::Playing));
        until(|e| matches!(e, Event::End));
        fs::remove_file(path).unwrap();
    }

    #[test]
    fn rejects_unsupported_sources_and_redacts_errors() {
        let audio = start(true);
        for (id, uri) in [
            (7, "http://example.invalid/test.wav"),
            (8, "file:///missing-audio/test.wav"),
        ] {
            audio
                .tx
                .send(Cmd::Open {
                    id,
                    uri: uri.into(),
                    position: 0,
                    speed: 1.0,
                })
                .unwrap();
            wait(
                &audio,
                id,
                |e| matches!(e, Event::Error(s) if !s.contains("test.wav") && !s.contains("://")),
            );
            audio.tx.send(Cmd::Stop).unwrap();
        }
    }
}
