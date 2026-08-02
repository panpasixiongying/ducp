#[cfg(windows)]
mod win32 {
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY,
    };

    use super::super::traits::{InjectedEventTag, InputPoster, PlatformError};

    pub struct Win32InputPoster;

    impl Win32InputPoster {
        fn post_control_key(&self, key: u16) -> Result<(), PlatformError> {
            let inputs = [
                keyboard_input(VIRTUAL_KEY(0x11), false),
                keyboard_input(VIRTUAL_KEY(key), false),
                keyboard_input(VIRTUAL_KEY(key), true),
                keyboard_input(VIRTUAL_KEY(0x11), true),
            ];
            let posted = unsafe { SendInput(&inputs, size_of::<INPUT>() as i32) };
            if posted != inputs.len() as u32 {
                return Err(PlatformError::UnexpectedWin32(unsafe {
                    windows::Win32::Foundation::GetLastError().0
                }));
            }
            Ok(())
        }
    }

    impl InputPoster for Win32InputPoster {
        fn post_copy(&self) -> Result<(), PlatformError> {
            self.post_control_key(0x43)
        }

        fn post_paste(&self) -> Result<(), PlatformError> {
            self.post_control_key(0x56)
        }
    }

    fn keyboard_input(key: VIRTUAL_KEY, key_up: bool) -> INPUT {
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: key,
                    wScan: 0,
                    dwFlags: if key_up {
                        KEYEVENTF_KEYUP
                    } else {
                        Default::default()
                    },
                    time: 0,
                    dwExtraInfo: InjectedEventTag::DUCP.0,
                },
            },
        }
    }

    use std::mem::size_of;
}

#[cfg(windows)]
pub use win32::Win32InputPoster;
