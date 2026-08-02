#[cfg(windows)]
mod win32 {
    use std::mem::ManuallyDrop;
    use std::path::PathBuf;

    use windows::core::{Interface, PCWSTR, PWSTR};
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_LOCAL_SERVER,
        COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::System::Variant::{VARIANT, VARIANT_0, VARIANT_0_0, VARIANT_0_0_0, VT_I4};
    use windows::Win32::UI::Shell::{
        IShellWindows, IWebBrowserApp, PathCreateFromUrlW, ShellWindows,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetClassNameW, GetForegroundWindow};

    use super::super::traits::{ExplorerFolderClient, PlatformError};

    pub struct Win32ExplorerFolderClient;

    impl ExplorerFolderClient for Win32ExplorerFolderClient {
        fn current_folder(&self) -> Result<PathBuf, PlatformError> {
            let foreground = unsafe { GetForegroundWindow() };
            if foreground.0.is_null() {
                return Err(PlatformError::UnavailableWindow);
            }
            if !is_explorer_window(foreground) {
                return Err(PlatformError::NotExplorer);
            }

            let initialized = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
            if initialized.is_err() {
                return Err(PlatformError::Unavailable);
            }
            let result = find_folder(foreground);
            unsafe { CoUninitialize() };
            result
        }
    }

    fn find_folder(foreground: HWND) -> Result<PathBuf, PlatformError> {
        let shell: IShellWindows = unsafe {
            CoCreateInstance(&ShellWindows, None, CLSCTX_LOCAL_SERVER).map_err(map_com_error)?
        };
        let count = unsafe { shell.Count() }.map_err(map_com_error)?;
        for index in 0..count {
            let variant = VARIANT {
                Anonymous: VARIANT_0 {
                    Anonymous: ManuallyDrop::new(VARIANT_0_0 {
                        vt: VT_I4,
                        wReserved1: 0,
                        wReserved2: 0,
                        wReserved3: 0,
                        Anonymous: VARIANT_0_0_0 { lVal: index },
                    }),
                },
            };
            let dispatch = unsafe { shell.Item(&variant) }.map_err(map_com_error)?;
            let browser: IWebBrowserApp = dispatch.cast().map_err(map_com_error)?;
            let browser_hwnd = unsafe { browser.HWND() }.map_err(map_com_error)?.0;
            if browser_hwnd != foreground.0 as isize {
                continue;
            }
            let url = unsafe { browser.LocationURL() }.map_err(map_com_error)?;
            return path_from_url(&url);
        }
        Err(PlatformError::Unavailable)
    }

    fn is_explorer_window(hwnd: HWND) -> bool {
        let mut buffer = [0u16; 64];
        let length = unsafe { GetClassNameW(hwnd, &mut buffer) };
        if length <= 0 {
            return false;
        }
        matches!(
            String::from_utf16_lossy(&buffer[..length as usize]).as_str(),
            "CabinetWClass" | "ExploreWClass"
        )
    }

    fn path_from_url(url: &windows::core::BSTR) -> Result<PathBuf, PlatformError> {
        let url_string = String::from_utf16_lossy(url);
        if !url_string.starts_with("file:") {
            return Err(PlatformError::Unavailable);
        }
        let url_wide: Vec<u16> = url_string
            .encode_utf16()
            .chain(std::iter::once(0))
            .collect();
        let mut buffer = vec![0u16; 32_768];
        let mut length = buffer.len() as u32;
        unsafe {
            PathCreateFromUrlW(
                PCWSTR(url_wide.as_ptr()),
                PWSTR(buffer.as_mut_ptr()),
                &mut length,
                0,
            )
            .map_err(map_com_error)?;
        }
        let end = buffer
            .iter()
            .position(|unit| *unit == 0)
            .unwrap_or(length as usize);
        let path = PathBuf::from(String::from_utf16_lossy(&buffer[..end]));
        if !path.is_dir() || std::fs::read_dir(&path).is_err() {
            return Err(PlatformError::Unavailable);
        }
        Ok(path)
    }

    fn map_com_error(error: windows::core::Error) -> PlatformError {
        PlatformError::UnexpectedWin32(error.code().0 as u32)
    }
}

#[cfg(windows)]
pub use win32::Win32ExplorerFolderClient;
