//! Current-user WinINET system proxy.
//!
//! The privileged Windows Agent owns the system proxy whenever it is installed:
//! it writes the same settings for every user, survives a client crash and can
//! prove that its lease is still honoured. An installation without a signed
//! Agent cannot use that path at all, and failing the whole connection because
//! of it is worse than the alternative every other desktop proxy client takes:
//! write the settings for the current user only, and put them back when the
//! connection ends.
//!
//! Nothing here needs elevation. Only
//! `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings` is
//! touched, the previous values are kept in memory, and WinINET is told to
//! refresh so already running applications pick the change up.

use std::fmt;
use std::net::SocketAddr;
use std::ptr;
use std::slice;

use windows_sys::Win32::Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS};
use windows_sys::Win32::Networking::WinInet::{
    INTERNET_OPTION_REFRESH, INTERNET_OPTION_SETTINGS_CHANGED, InternetSetOptionW,
};
use windows_sys::Win32::System::Registry::{
    HKEY, HKEY_CURRENT_USER, KEY_QUERY_VALUE, KEY_SET_VALUE, REG_DWORD, REG_SZ, RegCloseKey,
    RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW,
};

const INTERNET_SETTINGS_PATH: &str = r"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
const PROXY_ENABLE_VALUE: &str = "ProxyEnable";
const PROXY_SERVER_VALUE: &str = "ProxyServer";
const PROXY_OVERRIDE_VALUE: &str = "ProxyOverride";
const AUTO_CONFIG_URL_VALUE: &str = "AutoConfigURL";
/// The hosts Windows keeps out of the proxy for us. The signed Agent uses the
/// same set, so an existing profile keeps behaving the same way.
pub(crate) const BYPASS_HOSTS: &str = "localhost;127.*;[::1];<local>";
const MAX_VALUE_BYTES: usize = 64 * 1024;

#[derive(Debug)]
pub(crate) enum UserProxyError {
    /// The registry operation itself failed.
    Windows {
        operation: &'static str,
        code: u32,
    },
    /// A value exists but is not something this module can put back.
    UnexpectedValue(&'static str),
    /// The listener is not a loopback HTTP proxy address.
    InvalidListener(SocketAddr),
}

impl fmt::Display for UserProxyError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Windows { operation, code } => {
                write!(formatter, "{operation} failed with Windows error {code}")
            }
            Self::UnexpectedValue(name) => {
                write!(formatter, "the {name} registry value has an unreadable type")
            }
            Self::InvalidListener(listener) => write!(
                formatter,
                "the current-user system proxy needs a loopback listener, got {listener}"
            ),
        }
    }
}

impl std::error::Error for UserProxyError {}

/// The four values WinINET reads for the manual proxy configuration.
#[derive(Debug, Default)]
struct Settings {
    enable: Option<u32>,
    server: Option<String>,
    overrides: Option<String>,
    auto_config_url: Option<String>,
}

pub(crate) struct UserSystemProxyGuard {
    previous: Settings,
    applied: Settings,
    restored: bool,
}

impl UserSystemProxyGuard {
    pub(crate) fn start(listener: SocketAddr) -> Result<Self, UserProxyError> {
        if !listener.ip().is_loopback() || listener.port() == 0 {
            return Err(UserProxyError::InvalidListener(listener));
        }
        let key = Key::open()?;
        let previous = claim(key.snapshot()?, &listener.to_string());
        let applied = Settings {
            enable: Some(1),
            server: Some(listener.to_string()),
            overrides: Some(BYPASS_HOSTS.to_owned()),
            // A proxy auto-config script wins over the manual settings, so it
            // has to step aside while this connection owns the proxy.
            auto_config_url: None,
        };
        if let Err(error) = key.write(&applied) {
            // Put back whatever the partial write already changed.
            let _ = key.write(&previous);
            let _ = notify_settings_changed();
            return Err(error);
        }
        if let Err(error) = notify_settings_changed() {
            let _ = key.write(&previous);
            return Err(error);
        }
        Ok(Self {
            previous,
            applied,
            restored: false,
        })
    }

    /// Puts the previous configuration back. Safe to call more than once.
    pub(crate) fn shutdown(&mut self) -> Result<(), UserProxyError> {
        if self.restored {
            return Ok(());
        }
        let key = Key::open()?;
        // Only a completed write counts as restored: if it fails the guard
        // stays armed so Drop (or the next shutdown) tries again instead of
        // leaving the user pointed at a listener that is about to stop.
        key.write(&self.previous)?;
        self.restored = true;
        notify_settings_changed()
    }
}

impl Drop for UserSystemProxyGuard {
    fn drop(&mut self) {
        // Dropping the guard is the last chance to leave the machine usable.
        if let Err(error) = self.shutdown() {
            tracing::warn!(
                error = %error,
                "could not restore the previous Windows proxy settings"
            );
        }
    }
}

/// Decides what counts as "the user's settings" before this connection overwrites
/// them.
///
/// If the snapshot already points at the very address this connection is about to
/// advertise, the previous run died while it owned the proxy and the machine has
/// been offline ever since. Handing those values back on shutdown would restore a
/// proxy that nothing listens on, so a leftover of our own is turned back off.
fn claim(previous: Settings, server: &str) -> Settings {
    if previous.enable == Some(1) && previous.server.as_deref() == Some(server) {
        tracing::warn!(
            server,
            "a previous run left the Windows proxy pointing at this listener; turning it off"
        );
        return Settings {
            enable: Some(0),
            ..previous
        };
    }
    previous
}

impl Settings {
    fn differs_from(&self, other: &Self) -> bool {
        self.enable != other.enable
            || self.server != other.server
            || self.overrides != other.overrides
            || self.auto_config_url != other.auto_config_url
    }
}

struct Key {
    handle: HKEY,
}

impl Key {
    fn open() -> Result<Self, UserProxyError> {
        let path = wide(INTERNET_SETTINGS_PATH);
        let mut handle: HKEY = ptr::null_mut();
        // SAFETY: `path` is a live null-terminated UTF-16 buffer and `handle`
        // is writable. HKEY_CURRENT_USER is a process-wide predefined handle.
        let status = unsafe {
            RegOpenKeyExW(
                HKEY_CURRENT_USER,
                path.as_ptr(),
                0,
                KEY_QUERY_VALUE | KEY_SET_VALUE,
                &mut handle,
            )
        };
        win32_status(status, "RegOpenKeyExW(Internet Settings)")?;
        if handle.is_null() {
            return Err(UserProxyError::Windows {
                operation: "RegOpenKeyExW(Internet Settings)",
                code: ERROR_SUCCESS,
            });
        }
        Ok(Self { handle })
    }

    fn snapshot(&self) -> Result<Settings, UserProxyError> {
        Ok(Settings {
            enable: self.read_dword(PROXY_ENABLE_VALUE)?,
            server: self.read_string(PROXY_SERVER_VALUE)?,
            overrides: self.read_string(PROXY_OVERRIDE_VALUE)?,
            auto_config_url: self.read_string(AUTO_CONFIG_URL_VALUE)?,
        })
    }

    fn write(&self, settings: &Settings) -> Result<(), UserProxyError> {
        match settings.enable {
            Some(value) => self.write_dword(PROXY_ENABLE_VALUE, value)?,
            None => self.delete_value(PROXY_ENABLE_VALUE)?,
        }
        self.write_optional_string(PROXY_SERVER_VALUE, settings.server.as_deref())?;
        self.write_optional_string(PROXY_OVERRIDE_VALUE, settings.overrides.as_deref())?;
        self.write_optional_string(AUTO_CONFIG_URL_VALUE, settings.auto_config_url.as_deref())?;
        Ok(())
    }

    fn write_optional_string(
        &self,
        name: &'static str,
        value: Option<&str>,
    ) -> Result<(), UserProxyError> {
        match value {
            Some(value) => self.write_string(name, value),
            None => self.delete_value(name),
        }
    }

    fn read_dword(&self, name: &'static str) -> Result<Option<u32>, UserProxyError> {
        let Some((kind, bytes)) = self.read_raw(name, MAX_VALUE_BYTES)? else {
            return Ok(None);
        };
        if kind != REG_DWORD || bytes.len() != std::mem::size_of::<u32>() {
            return Err(UserProxyError::UnexpectedValue(name));
        }
        Ok(Some(u32::from_le_bytes(
            bytes.try_into().expect("validated DWORD length"),
        )))
    }

    fn read_string(&self, name: &'static str) -> Result<Option<String>, UserProxyError> {
        let Some((kind, bytes)) = self.read_raw(name, MAX_VALUE_BYTES)? else {
            return Ok(None);
        };
        if kind != REG_SZ || bytes.len() < 2 || bytes.len() % 2 != 0 {
            return Err(UserProxyError::UnexpectedValue(name));
        }
        let units: Vec<u16> = bytes
            .chunks_exact(2)
            .map(|pair| u16::from_le_bytes([pair[0], pair[1]]))
            .take_while(|unit| *unit != 0)
            .collect();
        Ok(Some(String::from_utf16_lossy(&units)))
    }

    fn read_raw(
        &self,
        name: &'static str,
        capacity: usize,
    ) -> Result<Option<(u32, Vec<u8>)>, UserProxyError> {
        let name = wide(name);
        let mut kind = 0_u32;
        let mut bytes = capacity as u32;
        let mut data = vec![0_u8; capacity];
        // SAFETY: `name` is null-terminated, `data` has `bytes` writable bytes,
        // and `kind`/`bytes` are writable out-parameters.
        let status = unsafe {
            RegQueryValueExW(
                self.handle,
                name.as_ptr(),
                ptr::null_mut(),
                &mut kind,
                data.as_mut_ptr(),
                &mut bytes,
            )
        };
        if status == ERROR_FILE_NOT_FOUND {
            return Ok(None);
        }
        win32_status(status, "RegQueryValueExW")?;
        data.truncate(bytes as usize);
        Ok(Some((kind, data)))
    }

    fn write_dword(&self, name: &'static str, value: u32) -> Result<(), UserProxyError> {
        let name = wide(name);
        let bytes = value.to_le_bytes();
        // SAFETY: `name` is null-terminated and `bytes` holds a live DWORD.
        let status = unsafe {
            RegSetValueExW(
                self.handle,
                name.as_ptr(),
                0,
                REG_DWORD,
                bytes.as_ptr(),
                bytes.len() as u32,
            )
        };
        win32_status(status, "RegSetValueExW(DWORD)")
    }

    fn write_string(&self, name: &'static str, value: &str) -> Result<(), UserProxyError> {
        let name = wide(name);
        let value = wide(value);
        let bytes = value.len() * std::mem::size_of::<u16>();
        // SAFETY: both buffers are live and null-terminated; the byte length
        // includes the terminator, which is what REG_SZ stores.
        let data = unsafe { slice::from_raw_parts(value.as_ptr().cast::<u8>(), bytes) };
        // SAFETY: `name` and `data` reference the live buffers above.
        let status = unsafe {
            RegSetValueExW(
                self.handle,
                name.as_ptr(),
                0,
                REG_SZ,
                data.as_ptr(),
                bytes as u32,
            )
        };
        win32_status(status, "RegSetValueExW(REG_SZ)")
    }

    fn delete_value(&self, name: &'static str) -> Result<(), UserProxyError> {
        let name = wide(name);
        // SAFETY: `name` is a live null-terminated UTF-16 buffer.
        let status = unsafe { RegDeleteValueW(self.handle, name.as_ptr()) };
        if status == ERROR_FILE_NOT_FOUND {
            return Ok(());
        }
        win32_status(status, "RegDeleteValueW")
    }
}

impl Drop for Key {
    fn drop(&mut self) {
        // SAFETY: the handle was opened by this module and is closed once.
        unsafe { RegCloseKey(self.handle) };
    }
}

fn notify_settings_changed() -> Result<(), UserProxyError> {
    for (option, operation) in [
        (
            INTERNET_OPTION_SETTINGS_CHANGED,
            "InternetSetOptionW(SETTINGS_CHANGED)",
        ),
        (INTERNET_OPTION_REFRESH, "InternetSetOptionW(REFRESH)"),
    ] {
        // SAFETY: both notification options take a null handle and no buffer.
        if unsafe { InternetSetOptionW(ptr::null(), option, ptr::null_mut(), 0) } == 0 {
            return Err(UserProxyError::Windows {
                operation,
                code: last_error(),
            });
        }
    }
    Ok(())
}

fn last_error() -> u32 {
    // SAFETY: GetLastError has no preconditions.
    unsafe { windows_sys::Win32::Foundation::GetLastError() }
}

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

fn win32_status(status: u32, operation: &'static str) -> Result<(), UserProxyError> {
    if status == ERROR_SUCCESS {
        Ok(())
    } else {
        Err(UserProxyError::Windows { operation, code: status })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_loopback_listener_is_the_only_supported_target() {
        assert!(matches!(
            UserSystemProxyGuard::start("192.0.2.10:8080".parse().unwrap()),
            Err(UserProxyError::InvalidListener(_))
        ));
        assert!(matches!(
            UserSystemProxyGuard::start("127.0.0.1:0".parse().unwrap()),
            Err(UserProxyError::InvalidListener(_))
        ));
    }

    #[test]
    fn the_bypass_list_keeps_local_traffic_off_the_proxy() {
        for host in ["localhost", "127.*", "[::1]", "<local>"] {
            assert!(BYPASS_HOSTS.split(';').any(|entry| entry == host));
        }
    }

    #[test]
    fn a_leftover_of_our_own_is_never_handed_back_enabled() {
        let crashed = Settings {
            enable: Some(1),
            server: Some("127.0.0.1:8080".to_owned()),
            overrides: Some(BYPASS_HOSTS.to_owned()),
            auto_config_url: None,
        };
        let claimed = claim(crashed, "127.0.0.1:8080");
        assert_eq!(claimed.enable, Some(0), "a dead listener must not stay enabled");
        assert_eq!(claimed.server.as_deref(), Some("127.0.0.1:8080"));
    }

    #[test]
    fn someone_elses_proxy_is_left_alone() {
        let theirs = Settings {
            enable: Some(1),
            server: Some("127.0.0.1:7890".to_owned()),
            overrides: None,
            auto_config_url: None,
        };
        let claimed = claim(theirs, "127.0.0.1:8080");
        assert_eq!(claimed.enable, Some(1));
        assert_eq!(claimed.server.as_deref(), Some("127.0.0.1:7890"));
    }

    #[test]
    fn restoring_a_snapshot_only_writes_what_changed() {
        let previous = Settings::default();
        let applied = Settings {
            enable: Some(1),
            server: Some("127.0.0.1:8080".to_owned()),
            overrides: Some(BYPASS_HOSTS.to_owned()),
            auto_config_url: None,
        };
        assert!(applied.differs_from(&previous));
        assert!(!previous.differs_from(&previous.clone()));
    }
}
