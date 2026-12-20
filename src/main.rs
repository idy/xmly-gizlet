mod app;
mod audio;
mod catalog;
mod media;
mod phone;
mod player;
mod profile;
mod search;
mod ui;

use anyhow::{Result, ensure};
use app::{App, Page};
use catalog::{Network, Response};
use gizlet_device_input::{Button, Frame, Input};
use player::{Player, Status};
use profile::{Profile, Saver};
use raylib_sys::{self as rl, ConfigFlags as F};
use rayui::{paint::Painter, platform::fonts::Fonts, theme::Theme};
use std::{
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant},
};

/// A/D-pad edges are decoded once in screen space. Only navigation repeats.
#[derive(Default)]
struct Keys {
    held: u32,
    repeat: [f64; 4],
}
impl Keys {
    fn read(&mut self, frame: &Frame, t: f64, enabled: bool) -> Vec<Button> {
        let mut actions = Vec::new();
        for b in Button::ALL {
            let i = b as usize;
            let edge = self.held & b.bit() == 0 && frame.active(b);
            if edge || (i < 4 && frame.mapped.down(b) && t >= self.repeat[i]) {
                if enabled {
                    actions.push(b);
                }
                if i < 4 {
                    self.repeat[i] = t + if edge || !enabled { 0.39 } else { 0.104 }
                }
            }
        }
        self.held = frame.mapped.bits();
        actions
    }
}
struct Window;
impl Window {
    fn open(capture: bool) -> Result<Self> {
        let device = cfg!(feature = "gizlet-os");
        let mut flags = F::FLAG_VSYNC_HINT as u32;
        if !device {
            if capture {
                flags |= F::FLAG_WINDOW_HIDDEN as u32;
            } else {
                flags |= F::FLAG_WINDOW_RESIZABLE as u32 | F::FLAG_WINDOW_HIGHDPI as u32;
            }
        }
        let (w, h) = if device {
            (0, 0)
        } else if capture {
            (1024, 768)
        } else {
            (960, 720)
        };
        // SAFETY: one window, the entire raylib lifetime runs on this thread.
        unsafe {
            rl::SetTraceLogLevel(rl::TraceLogLevel::LOG_ERROR as i32);
            rl::SetConfigFlags(flags);
            rl::InitWindow(w, h, c"Ximalaya FM  /  Gizlet".as_ptr());
            ensure!(rl::IsWindowReady(), "No graphics context available");
            rl::SetExitKey(0);
            rl::SetTargetFPS(60);
            if !device {
                rl::SetWindowMinSize(640, 480);
            }
        }
        Ok(Self)
    }
}
impl Drop for Window {
    fn drop(&mut self) {
        unsafe { rl::CloseWindow() }
    }
}
fn frame(p: &mut Painter, app: &App, art: &mut ui::Art) {
    p.resize();
    p.begin_frame();
    p.time = unsafe { rl::GetTime() };
    unsafe { rl::BeginDrawing() };
    ui::render(p, app, art);
    unsafe { rl::EndDrawing() };
}
fn advance(app: &mut App, art: &mut ui::Art, now: Instant, dt: f32) {
    while let Ok(event) = app.network.events.try_recv() {
        match event {
            Response::Art(id, pic, has_url) => art.receive(id, pic, has_url),
            reply => app.accept(reply),
        }
    }
    app.update(now, dt);
}
fn capture(p: &mut Painter, app: &mut App, art: &mut ui::Art, out: &Path) -> Result<()> {
    use Button::*;
    std::fs::create_dir_all(out)?;
    let mut shot = |file: &str,
                    app: &mut App,
                    art: &mut ui::Art,
                    ready: fn(&App, &ui::Art) -> bool|
     -> Result<()> {
        let start = Instant::now();
        let mut settled = 0;
        while settled < 6 {
            ensure!(
                start.elapsed() < Duration::from_secs(80),
                "Timed out rendering {file}"
            );
            advance(app, art, Instant::now(), 1. / 60.);
            frame(p, app, art);
            if ready(app, art) {
                settled += 1
            } else {
                settled = 0;
            }
        }
        let path = out.join(format!("{file}.png"));
        let dest = std::ffi::CString::new(path.to_string_lossy().as_bytes())?;
        // SAFETY: read the app's own framebuffer and release its CPU image.
        unsafe {
            let image = rl::LoadImageFromScreen();
            let ok = rl::ExportImage(image, dest.as_ptr());
            println!("{}  {} × {}", file, image.width, image.height);
            rl::UnloadImage(image);
            ensure!(ok, "Could not save {file}");
        }
        Ok(())
    };
    shot("shelf", app, art, |a, art| {
        [0, 1, a.shelf.len() - 1]
            .iter()
            .all(|i| art.ready(a.shelf[*i].id))
    })?;
    app.press(Down);
    shot("episodes", app, art, |a, _| {
        matches!(a.active(), Page::Episodes { .. })
    })?;
    for button in [Right, Left, Up, Up, Up, Up, Left, Up] {
        app.press(button);
    }
    shot("jump", app, art, |a, _| {
        matches!(a.active(), Page::Jump { number: 141, .. })
    })?;
    app.press(A);
    shot("deep", app, art, |a, _| {
        matches!(a.active(), Page::Episodes { row: 140, .. })
    })?;
    app.press(Left);
    app.press(A);
    shot("player", app, art, |a, _| {
        a.p.status == Status::Playing && a.p.ms > 500
    })?;
    app.p.seek(&mut app.profile, 92000);
    app.press(Select);
    app.press(Down);
    app.press(Down);
    app.press(Down);
    app.press(Down);
    app.press(A);
    shot("listening", app, art, |a, _| {
        a.p.ms > 92500 && a.toast.is_none()
    })?;
    app.press(Down);
    app.press(X);
    for c in "sgyy".chars() {
        app.input(c);
    }
    app.press(R1);
    shot("search", app, art, |_, _| true)?;
    app.press(B);
    app.press(X);
    app.press(B);
    app.press(B);
    shot("menu", app, art, |a, _| matches!(a.active(), Page::Menu(_)))?;
    for (w, h) in [(640, 480), (1280, 720)] {
        unsafe { rl::SetWindowSize(w, h) };
        app.press(B);
        shot(&format!("shelf-{w}"), app, art, |a, _| {
            matches!(a.active(), Page::Shelf)
        })?;
        app.press(Start);
        shot(&format!("player-{w}"), app, art, |a, _| {
            matches!(a.active(), Page::Playing)
        })?;
        app.press(B);
        app.press(Down);
        shot(&format!("episodes-{w}"), app, art, |a, _| {
            matches!(a.active(), Page::Episodes { .. })
        })?;
        app.press(B);
        app.press(B);
    }
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.first().is_some_and(|v| v == "--check-audio") {
        return check_audio(&args[1..]);
    }
    let shots = match args.as_slice() {
        [] => None,
        [cmd, dir] if cmd == "--capture" => Some(PathBuf::from(dir)),
        _ => anyhow::bail!("Use xmly [--capture OUTPUT | --check-audio [ALBUM_ID...]]"),
    };
    let root = profile::home();
    let zh = std::env::var("GIZLET_LANG").map_or(true, |s| s.is_empty() || s.starts_with("zh"));
    let quit = Arc::new(AtomicBool::new(false));
    signal_hook::flag::register(signal_hook::consts::SIGTERM, quit.clone())?;
    let _window = Window::open(shots.is_some())?;
    let data = if shots.is_some() {
        Ok(Profile::default())
    } else {
        Profile::load(&root)
    };
    let can_save = data.is_ok();
    let mut app = App::new(
        zh,
        data.unwrap_or_default(),
        Player::new(audio::start(shots.is_some())),
        Network::start(root.clone()),
    );
    if !can_save {
        app.say(
            "存档读取失败，本次不会覆盖原文件",
            "Could not read profile. Saving disabled.",
        );
    }
    let mut fonts = Fonts::new([
        "喜马拉雅随身听选集播放搜索收藏返回近期定时我的首页读书快进快退0123456789 ←→↑↓×…",
    ]);
    fonts.set_cache_dir(root.join("glyphs"));
    let mut p = Painter::new(fonts, Theme::default());
    let mut art = ui::Art::default();
    if let Some(out) = shots {
        return capture(&mut p, &mut app, &mut art, &out);
    }
    let saver = Saver::new(root.clone());
    let mut dock = media::Dock::default();
    let mut input = Input::default();
    let mut keys = Keys::default();
    let mut then = Instant::now();
    let mut last_input = then;
    let mut fps = 60;
    while !quit.load(Ordering::Relaxed) && !unsafe { rl::WindowShouldClose() } {
        let now = Instant::now();
        let dt = now.duration_since(then).as_secs_f32();
        then = now;
        let (t, hidden, focus) =
            unsafe { (rl::GetTime(), rl::IsWindowHidden(), rl::IsWindowFocused()) };
        app.changed |= dock.handle(&mut app.p, &mut app.profile);
        advance(&mut app, &mut art, now, dt);
        if matches!(app.active(), Page::Playing) && app.p.queue.is_none() {
            app.press(Button::Down);
        }
        let controls = input.read(t);
        for b in keys.read(&controls, t, !hidden && focus) {
            last_input = now;
            app.press(b);
        }
        loop {
            let c = unsafe { rl::GetCharPressed() };
            if c == 0 {
                break;
            }
            if !hidden
                && focus
                && !controls.keyboard_is_gamepad
                && let Some(ch) = char::from_u32(c as u32)
            {
                app.input(ch);
            }
        }
        if app.changed && can_save {
            saver.write(&app.profile);
            app.changed = false;
        }
        if saver.errors.try_recv().is_ok() {
            app.say("保存失败，请检查可用空间", "Could not save. Check storage.");
        }
        dock.update(
            &app.p,
            &root,
            zh,
            app.p.current().is_some_and(|id| art.ready(id)),
        );
        let target = if now.duration_since(last_input) < Duration::from_millis(700) {
            60
        } else if app.p.active()
            || matches!(
                app.active(),
                Page::Fetch { failed: false, .. } | Page::Lookup { failed: false, .. }
            )
        {
            30
        } else {
            20
        };
        if fps != target {
            fps = target;
            unsafe { rl::SetTargetFPS(fps) }
        }
        if hidden {
            unsafe {
                rl::BeginDrawing();
                rl::EndDrawing()
            }
        } else {
            frame(&mut p, &app, &mut art)
        }
    }
    app.p.stop(&mut app.profile);
    if can_save {
        saver.write(&app.profile);
    }
    saver.finish();
    Ok(())
}

/// Opt-in verification uses the real playback backend with a silent output.
fn check_audio(ids: &[String]) -> Result<()> {
    let service = catalog::Public::new();
    let catalog = if ids.is_empty() {
        catalog::selection()
    } else {
        ids.iter()
            .map(|id| id.parse().map(catalog::Show::numbered))
            .collect::<Result<Vec<_>, _>>()?
    };
    let mut p = Player::new(audio::start(true));
    let mut s = Profile::default();
    for show in catalog {
        let album = Arc::new(service.album(show.id)?);
        p.play(&mut s, album.clone(), 0, false);
        let start = Instant::now();
        let mut stage = 0;
        loop {
            p.tick(&mut s, Instant::now());
            ensure!(
                start.elapsed() < Duration::from_secs(38) && p.status != Status::Failed,
                "check failed for {} at stage {stage} {}",
                show.id,
                p.error
            );
            if stage == 0 && p.ms >= 600 && p.status == Status::Playing {
                p.pause(&mut s);
                p.seek(&mut s, 8500);
                p.speed(&mut s);
                stage = 1;
            }
            if stage == 1 && p.ms >= 8500 && start.elapsed() > Duration::from_millis(1900) {
                p.resume(&mut s);
                stage = 2;
            }
            if stage == 2 && p.ms >= 9250 && p.status == Status::Playing {
                println!(
                    "{} | {} episodes | {} ms | {}×",
                    album.show.name,
                    album.tracks.len(),
                    p.ms,
                    profile::SPEEDS[s.speed]
                );
                break;
            }
            std::thread::park_timeout(Duration::from_millis(40));
        }
    }
    Ok(())
}
#[test]
fn buttons_are_edge_triggered_and_ignore_background_input() {
    let mut f = Frame::default();
    let mut keys = Keys::default();
    f.mapped.buttons[Button::A as usize] = true;
    assert_eq!(keys.read(&f, 1., true), [Button::A]);
    assert!(keys.read(&f, 2., true).is_empty());
    f.mapped.buttons[Button::Down as usize] = true;
    assert!(keys.read(&f, 3., false).is_empty());
    assert!(keys.read(&f, 3.01, true).is_empty());
    assert_eq!(keys.read(&f, 3.42, true), [Button::Down]);
}
