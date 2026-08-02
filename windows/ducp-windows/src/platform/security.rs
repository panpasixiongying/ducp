#[cfg(windows)]
mod win32 {
    use std::mem::size_of;

    use windows::core::PWSTR;
    use windows::Win32::Foundation::{CloseHandle, HANDLE, HWND};
    use windows::Win32::Security::{
        GetSidSubAuthority, GetSidSubAuthorityCount, GetTokenInformation, TokenIntegrityLevel,
        TOKEN_MANDATORY_LABEL, TOKEN_QUERY,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::System::RemoteDesktop::{
        ProcessIdToSessionId, WTSActive, WTSConnectState, WTSFreeMemory,
        WTSQuerySessionInformationW,
    };
    use windows::Win32::System::StationsAndDesktops::{
        CloseDesktop, GetUserObjectInformationW, OpenInputDesktop, DESKTOP_CONTROL_FLAGS,
        DESKTOP_READOBJECTS, UOI_NAME,
    };
    use windows::Win32::System::Threading::{
        GetCurrentProcess, OpenProcess, OpenProcessToken, PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::Accessibility::{CUIAutomation8, IUIAutomation};
    use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId};

    use super::super::traits::SecurityGate;

    pub struct Win32SecurityClient;

    impl SecurityGate for Win32SecurityClient {
        fn is_eligible(&self) -> bool {
            let foreground = unsafe { GetForegroundWindow() };
            if foreground.0.is_null() {
                return false;
            }
            if !active_session_is_safe()
                || !input_desktop_is_safe()
                || !target_integrity_is_safe(foreground)
            {
                return false;
            }
            !focused_control_is_password(foreground)
        }
    }

    fn active_session_is_safe() -> bool {
        let mut process_session = 0u32;
        if unsafe { ProcessIdToSessionId(std::process::id(), &mut process_session) }.is_err() {
            return false;
        }
        let mut state_buffer = PWSTR::null();
        let mut bytes_returned = 0u32;
        let queried = unsafe {
            WTSQuerySessionInformationW(
                None,
                process_session,
                WTSConnectState,
                &mut state_buffer,
                &mut bytes_returned,
            )
        };
        if queried.is_err() || state_buffer.is_null() {
            return false;
        }
        let state = unsafe {
            *(state_buffer
                .0
                .cast::<windows::Win32::System::RemoteDesktop::WTS_CONNECTSTATE_CLASS>())
        };
        unsafe { WTSFreeMemory(state_buffer.0.cast()) };
        state == WTSActive
    }

    fn input_desktop_is_safe() -> bool {
        let desktop =
            match unsafe { OpenInputDesktop(DESKTOP_CONTROL_FLAGS(0), false, DESKTOP_READOBJECTS) }
            {
                Ok(desktop) => desktop,
                Err(_) => return false,
            };
        let mut buffer = [0u16; 128];
        let mut needed = 0u32;
        let result = unsafe {
            GetUserObjectInformationW(
                HANDLE(desktop.0),
                UOI_NAME,
                Some(buffer.as_mut_ptr().cast()),
                (buffer.len() * size_of::<u16>()) as u32,
                Some(&mut needed),
            )
        };
        unsafe {
            let _ = CloseDesktop(desktop);
        }
        if result.is_err() {
            return false;
        }
        let end = buffer
            .iter()
            .position(|unit| *unit == 0)
            .unwrap_or(buffer.len());
        String::from_utf16_lossy(&buffer[..end]) == "Default"
    }

    fn target_integrity_is_safe(hwnd: HWND) -> bool {
        let mut pid = 0u32;
        let thread = unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
        if thread == 0 || pid == 0 {
            return false;
        }
        let current = match integrity_level(unsafe { GetCurrentProcess() }) {
            Some(level) => level,
            None => return false,
        };
        let process = match unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) } {
            Ok(process) => process,
            Err(_) => return false,
        };
        let target = integrity_level(process);
        unsafe {
            let _ = CloseHandle(process);
        }
        target.is_some_and(|level| level <= current)
    }

    fn integrity_level(process: HANDLE) -> Option<u32> {
        let mut token = HANDLE::default();
        unsafe { OpenProcessToken(process, TOKEN_QUERY, &mut token) }.ok()?;
        let mut required = 0u32;
        let _ = unsafe { GetTokenInformation(token, TokenIntegrityLevel, None, 0, &mut required) };
        if required == 0 {
            unsafe {
                let _ = CloseHandle(token);
            }
            return None;
        }
        let mut buffer = vec![0u8; required as usize];
        let result = unsafe {
            GetTokenInformation(
                token,
                TokenIntegrityLevel,
                Some(buffer.as_mut_ptr().cast()),
                required,
                &mut required,
            )
        };
        let level = if result.is_ok() {
            let label = unsafe { &*(buffer.as_ptr() as *const TOKEN_MANDATORY_LABEL) };
            let count_pointer = unsafe { GetSidSubAuthorityCount(label.Label.Sid) };
            if count_pointer.is_null() {
                None
            } else {
                let count = unsafe { *count_pointer };
                if count == 0 {
                    None
                } else {
                    let authority =
                        unsafe { GetSidSubAuthority(label.Label.Sid, u32::from(count - 1)) };
                    (!authority.is_null()).then(|| unsafe { *authority })
                }
            }
        } else {
            None
        };
        unsafe {
            let _ = CloseHandle(token);
        }
        level
    }

    fn focused_control_is_password(_foreground: HWND) -> bool {
        let initialized = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
        if initialized.is_err() {
            return true;
        }
        let result = (|| {
            let automation: IUIAutomation =
                unsafe { CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER) }.ok()?;
            let element = unsafe { automation.GetFocusedElement() }.ok()?;
            Some(unsafe { element.CurrentIsPassword() }.ok()?.as_bool())
        })();
        unsafe { CoUninitialize() };
        result.unwrap_or(true)
    }
}

#[cfg(windows)]
pub use win32::Win32SecurityClient;
