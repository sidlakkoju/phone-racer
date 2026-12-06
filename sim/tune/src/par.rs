use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::Duration;

pub struct Control {
    threads: AtomicUsize,
    cancel: AtomicBool,
    pause: AtomicBool,
    done: AtomicUsize,
    background: AtomicBool,
}

impl Control {
    pub fn new(threads: usize) -> Control {
        Control { threads: AtomicUsize::new(threads.max(1)), cancel: AtomicBool::new(false), pause: AtomicBool::new(false), done: AtomicUsize::new(0), background: AtomicBool::new(false) }
    }

    pub fn threads(&self) -> usize {
        self.threads.load(Ordering::Relaxed)
    }

    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }

    pub fn cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }

    pub fn set_paused(&self, on: bool) {
        self.pause.store(on, Ordering::Relaxed);
    }

    pub fn done(&self) -> usize {
        self.done.load(Ordering::Relaxed)
    }

    pub fn set_background(&self, on: bool) {
        self.background.store(on, Ordering::Relaxed);
    }

    fn lower_priority(&self) {
        #[cfg(target_os = "macos")]
        if self.background.load(Ordering::Relaxed) {
            unsafe {
                libc::pthread_set_qos_class_self_np(libc::qos_class_t::QOS_CLASS_UTILITY, 0);
            }
        }
        // Linux niceness is per thread, so this only lowers the calling worker.
        #[cfg(target_os = "linux")]
        if self.background.load(Ordering::Relaxed) {
            unsafe {
                libc::setpriority(libc::PRIO_PROCESS, libc::gettid() as libc::id_t, 10);
            }
        }
    }

    fn wait_if_paused(&self) {
        while self.pause.load(Ordering::Relaxed) && !self.cancelled() {
            std::thread::sleep(Duration::from_millis(50));
        }
    }
}

pub fn map<T, R, F>(control: &Control, items: &[T], f: F) -> Option<Vec<R>>
where
    T: Sync,
    R: Send,
    F: Fn(&T) -> R + Sync,
{
    let n = items.len();
    let next = AtomicUsize::new(0);
    let out: Mutex<Vec<Option<R>>> = Mutex::new((0..n).map(|_| None).collect());
    let workers = control.threads().min(n.max(1));
    std::thread::scope(|s| {
        for _ in 0..workers {
            s.spawn(|| {
                control.lower_priority();
                loop {
                control.wait_if_paused();
                if control.cancelled() {
                    break;
                }
                let i = next.fetch_add(1, Ordering::Relaxed);
                if i >= n {
                    break;
                }
                let r = f(&items[i]);
                out.lock().unwrap()[i] = Some(r);
                control.done.fetch_add(1, Ordering::Relaxed);
                }
            });
        }
    });
    if control.cancelled() {
        return None;
    }
    out.into_inner().unwrap().into_iter().collect()
}
