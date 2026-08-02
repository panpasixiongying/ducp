use std::path::Path;

use super::traits::{PlatformError, ProcessLauncher};

pub struct TerminalLauncher<P> {
    process: P,
}

impl<P> TerminalLauncher<P> {
    pub fn new(process: P) -> Self {
        Self { process }
    }

    pub fn open_at(&mut self, directory: &Path) -> Result<(), PlatformError>
    where
        P: ProcessLauncher,
    {
        if !directory.is_dir() {
            return Err(PlatformError::Unavailable);
        }
        if let Some(program) = self.process.find_windows_terminal() {
            let path = directory.to_string_lossy().into_owned();
            return self
                .process
                .launch(&program, &["-d".to_owned(), path], directory);
        }
        self.process.launch_powershell(directory)
    }

    pub fn into_inner(self) -> P {
        self.process
    }
}

#[cfg(windows)]
mod win32 {
    use std::mem::size_of;
    use std::os::windows::ffi::OsStrExt;
    use std::path::{Path, PathBuf};
    use std::process::Command;

    use windows::core::PCWSTR;
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Storage::FileSystem::SearchPathW;
    use windows::Win32::UI::Shell::{ShellExecuteExW, SEE_MASK_UNICODE, SHELLEXECUTEINFOW};
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

    use super::super::traits::{PlatformError, ProcessLauncher};

    pub struct Win32ProcessLauncher;

    impl ProcessLauncher for Win32ProcessLauncher {
        fn find_windows_terminal(&self) -> Option<PathBuf> {
            let name: Vec<u16> = "wt.exe".encode_utf16().chain(std::iter::once(0)).collect();
            let mut buffer = vec![0u16; 32_768];
            let length =
                unsafe { SearchPathW(None, PCWSTR(name.as_ptr()), None, Some(&mut buffer), None) };
            (length > 0 && (length as usize) < buffer.len())
                .then(|| PathBuf::from(String::from_utf16_lossy(&buffer[..length as usize])))
        }

        fn launch(
            &mut self,
            program: &Path,
            arguments: &[String],
            working_directory: &Path,
        ) -> Result<(), PlatformError> {
            Command::new(program)
                .args(arguments)
                .current_dir(working_directory)
                .spawn()
                .map(|_| ())
                .map_err(|_| PlatformError::Unavailable)
        }

        fn launch_powershell(&mut self, working_directory: &Path) -> Result<(), PlatformError> {
            let system_root = std::env::var_os("SystemRoot").ok_or(PlatformError::Unavailable)?;
            let program = PathBuf::from(system_root)
                .join("System32")
                .join("WindowsPowerShell")
                .join("v1.0")
                .join("powershell.exe");
            let file = wide_path(&program);
            let directory = wide_path(working_directory);
            let mut execute = SHELLEXECUTEINFOW {
                cbSize: size_of::<SHELLEXECUTEINFOW>() as u32,
                fMask: SEE_MASK_UNICODE,
                hwnd: HWND::default(),
                lpVerb: PCWSTR::null(),
                lpFile: PCWSTR(file.as_ptr()),
                lpParameters: PCWSTR::null(),
                lpDirectory: PCWSTR(directory.as_ptr()),
                nShow: SW_SHOWNORMAL.0,
                ..Default::default()
            };
            unsafe { ShellExecuteExW(&mut execute) }
                .map_err(|error| PlatformError::UnexpectedWin32(error.code().0 as u32))
        }
    }

    fn wide_path(path: &Path) -> Vec<u16> {
        path.as_os_str()
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }
}

#[cfg(windows)]
pub use win32::Win32ProcessLauncher;
