use windows::core::PCWSTR;
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::UI::Input::KeyboardAndMouse::GetKeyState;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, GetWindowLongPtrW, RegisterClassW,
    SetWindowLongPtrW, ShowWindow, CREATESTRUCTW, CW_USEDEFAULT, GWLP_USERDATA, HMENU, SW_HIDE,
    SW_SHOW, WINDOW_EX_STYLE, WINDOW_STYLE, WM_ACTIVATE, WM_CLOSE, WM_COMMAND, WM_KEYDOWN,
    WM_NCCREATE, WM_SYSKEYDOWN, WNDCLASSW, WS_OVERLAPPEDWINDOW, WS_VISIBLE,
};

use super::app_state::{LocalKeyEvent, ABOUT_COMMAND_ID, EXIT_COMMAND_ID};
use crate::Modifiers;

pub const TRAY_CALLBACK_MESSAGE: u32 = 0x8001;

#[derive(Clone, Debug)]
pub enum PopupEvent {
    About,
    Activate(bool),
    Close,
    Command(u16),
    Key(LocalKeyEvent),
    TrayActivate,
}

pub struct PopupWindow {
    hwnd: HWND,
    callback: Option<*mut CallbackState>,
}

struct CallbackState {
    callback: Box<dyn FnMut(PopupEvent)>,
}

impl PopupWindow {
    pub fn new(callback: Box<dyn FnMut(PopupEvent)>) -> Result<Self, crate::PlatformError> {
        let class_name = wide("ducp-popup-window");
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: HINSTANCE::default(),
            lpszClassName: PCWSTR(class_name.as_ptr()),
            ..Default::default()
        };
        unsafe { RegisterClassW(&class) };
        let state = Box::into_raw(Box::new(CallbackState { callback }));
        let hwnd = unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE(0),
                PCWSTR(class_name.as_ptr()),
                PCWSTR(wide("ducp").as_ptr()),
                WS_OVERLAPPEDWINDOW & !WS_VISIBLE,
                CW_USEDEFAULT,
                CW_USEDEFAULT,
                340,
                500,
                None,
                None,
                None,
                Some(state.cast()),
            )
            .map_err(|error| crate::PlatformError::UnexpectedWin32(error.code().0 as u32))?
        };
        create_controls(hwnd);
        Ok(Self {
            hwnd,
            callback: Some(state),
        })
    }

    pub const fn hwnd(&self) -> HWND {
        self.hwnd
    }

    pub fn show(&self) {
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_SHOW);
        }
    }

    pub fn hide(&self) {
        unsafe {
            let _ = ShowWindow(self.hwnd, SW_HIDE);
        }
    }
}

impl Drop for PopupWindow {
    fn drop(&mut self) {
        unsafe {
            let _ = DestroyWindow(self.hwnd);
            if let Some(state) = self.callback.take() {
                let _ = SetWindowLongPtrW(self.hwnd, GWLP_USERDATA, 0);
                drop(Box::from_raw(state));
            }
        }
    }
}

unsafe extern "system" fn window_proc(
    hwnd: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    if message == WM_NCCREATE {
        let create = lparam.0 as *const CREATESTRUCTW;
        if !create.is_null() {
            unsafe { SetWindowLongPtrW(hwnd, GWLP_USERDATA, (*create).lpCreateParams as isize) };
        }
    }
    let state = unsafe { GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut CallbackState };
    if !state.is_null() {
        let event = match message {
            WM_ACTIVATE => Some(PopupEvent::Activate((wparam.0 & 0xffff) != 0)),
            WM_CLOSE => {
                unsafe {
                    let _ = ShowWindow(hwnd, SW_HIDE);
                }
                Some(PopupEvent::Close)
            }
            WM_COMMAND => {
                let command = (wparam.0 & 0xffff) as u16;
                if command == ABOUT_COMMAND_ID {
                    Some(PopupEvent::About)
                } else {
                    Some(PopupEvent::Command(command))
                }
            }
            WM_KEYDOWN | WM_SYSKEYDOWN => Some(PopupEvent::Key(key_event(wparam.0 as u16))),
            TRAY_CALLBACK_MESSAGE if lparam.0 as u32 == 0x0202 => {
                unsafe {
                    let _ = ShowWindow(hwnd, SW_SHOW);
                }
                Some(PopupEvent::TrayActivate)
            }
            _ => None,
        };
        if let Some(event) = event {
            unsafe { ((*state).callback)(event) };
            return LRESULT(0);
        }
    }
    unsafe { DefWindowProcW(hwnd, message, wparam, lparam) }
}

fn create_controls(hwnd: HWND) {
    const CONTROLS: [(&str, u16); 14] = [
        ("启用 ducp", 100),
        ("下一次双击", 101),
        ("Shift + 双击", 102),
        ("立即粘贴", 103),
        ("确认后粘贴", 104),
        ("关键内容", 105),
        ("全部选区", 106),
        ("剪贴板历史", 107),
        ("录入快捷键", 108),
        ("复制文件夹路径", 109),
        ("在此处打开终端", 110),
        ("查看历史", 111),
        ("关于 ducp", ABOUT_COMMAND_ID),
        ("退出", EXIT_COMMAND_ID),
    ];
    for (index, (label, id)) in CONTROLS.iter().enumerate() {
        let text = wide(label);
        let _ = unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE(0),
                PCWSTR(wide("BUTTON").as_ptr()),
                PCWSTR(text.as_ptr()),
                WINDOW_STYLE(0x5000_0000),
                12,
                12 + index as i32 * 34,
                300,
                28,
                Some(hwnd),
                Some(HMENU(*id as usize as *mut std::ffi::c_void)),
                None,
                None,
            )
        };
    }
}

fn key_event(key_code: u16) -> LocalKeyEvent {
    if key_code == 0x1b {
        return LocalKeyEvent::escape();
    }
    let mut modifiers = Modifiers::empty();
    for (virtual_key, flag) in [
        (0x12, Modifiers::ALT),
        (0x11, Modifiers::CTRL),
        (0x10, Modifiers::SHIFT),
        (0x5b, Modifiers::WIN),
    ] {
        if unsafe { GetKeyState(virtual_key) } < 0 {
            modifiers = Modifiers::normalized(modifiers.bits() | flag.bits());
        }
    }
    let label = char::from_u32(u32::from(key_code))
        .unwrap_or('?')
        .to_string();
    LocalKeyEvent::new(key_code, modifiers, label)
}

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}
