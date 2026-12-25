use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

/// Tells threads to end. Hooks unblock the ones waiting in a system call.
#[derive(Clone, Default)]
pub struct Stop(Arc<Shared>);

#[derive(Default)]
struct Shared {
    state: Mutex<State>,
    changed: Condvar,
}

#[derive(Default)]
struct State {
    stopped: bool,
    next: u64,
    hooks: Vec<(u64, Box<dyn FnOnce() + Send>)>,
}

/// Forgets its hook when dropped.
pub struct Hook {
    stop: Stop,
    id: u64,
}

impl Stop {
    pub fn stop(&self) {
        let hooks = {
            let mut state = self.0.state.lock().unwrap();
            state.stopped = true;
            std::mem::take(&mut state.hooks)
        };
        self.0.changed.notify_all();
        for (_, hook) in hooks {
            hook();
        }
    }

    pub fn stopped(&self) -> bool {
        self.0.state.lock().unwrap().stopped
    }

    /// Returns true if stopped, at once when that happens during the wait.
    pub fn wait(&self, time: Duration) -> bool {
        let end = Instant::now() + time;
        let mut state = self.0.state.lock().unwrap();
        while !state.stopped {
            let left = end.saturating_duration_since(Instant::now());
            if left.is_zero() {
                break;
            }
            state = self.0.changed.wait_timeout(state, left).unwrap().0;
        }
        state.stopped
    }

    /// Runs `hook` on stop, or now if that already happened.
    pub fn on_stop(&self, hook: impl FnOnce() + Send + 'static) -> Hook {
        let mut state = self.0.state.lock().unwrap();
        let id = state.next;
        state.next += 1;
        if state.stopped {
            drop(state);
            hook();
        } else {
            state.hooks.push((id, Box::new(hook)));
        }
        Hook { stop: self.clone(), id }
    }
}

impl Drop for Hook {
    fn drop(&mut self) {
        self.stop.0.state.lock().unwrap().hooks.retain(|(id, _)| *id != self.id);
    }
}
