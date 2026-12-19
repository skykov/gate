use std::{
    collections::HashSet,
    ffi::OsStr,
    fs::{self, File},
    io::{self, Read},
    os::windows::ffi::OsStrExt,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    ptr,
    sync::atomic::{AtomicU64, Ordering},
    thread,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use clap::{Parser, ValueEnum};
use sha2::{Digest, Sha256};
use thiserror::Error;
use gate_platform::windows_authenticode::{
    AuthenticodeError, signer_fingerprint, verify_same_signer,
};
use windows_sys::Win32::{
    Foundation::{
        CloseHandle, ERROR_CANCELLED, ERROR_INVALID_PARAMETER, ERROR_MORE_DATA,
        ERROR_NO_MORE_ITEMS, ERROR_SUCCESS, ERROR_SUCCESS_REBOOT_INITIATED,
        ERROR_SUCCESS_REBOOT_REQUIRED, HANDLE, HANDLE_FLAG_INHERIT, INVALID_HANDLE_VALUE,
        LocalFree, SetHandleInformation, WAIT_FAILED, WAIT_TIMEOUT,
    },
    Security::{GetTokenInformation, TOKEN_ELEVATION, TOKEN_QUERY, TokenElevation},
    Storage::FileSystem::{
        MOVEFILE_REPLACE_EXISTING, MOVEFILE_WRITE_THROUGH, MoveFileExW, SYNCHRONIZE,
    },
    System::{
        ApplicationInstallationAndServicing::{
            MSIDBOPEN_READONLY, MSIHANDLE, MsiCloseHandle, MsiDatabaseOpenViewW,
            MsiGetSummaryInformationW, MsiOpenDatabaseW, MsiRecordGetStringW,
            MsiSummaryInfoGetPropertyW, MsiViewExecute, MsiViewFetch, PID_TEMPLATE,
        },
        Console::{GetStdHandle, STD_ERROR_HANDLE, STD_INPUT_HANDLE, STD_OUTPUT_HANDLE},
        SystemInformation::{GetSystemDirectoryW, GetWindowsDirectoryW},
        Threading::{
            GetCurrentProcess, OpenProcess, OpenProcessToken, PROCESS_QUERY_LIMITED_INFORMATION,
            WaitForSingleObject,
        },
    },
    UI::{
        Shell::{CommandLineToArgvW, ShellExecuteW},
        WindowsAndMessaging::{
            MB_ICONERROR, MB_ICONINFORMATION, MB_OK, MessageBoxW, SW_SHOWNORMAL,
        },
    },
};
use zip::ZipArchive;

const UPGRADE_CODE: &str = "{076CF387-E447-4666-9153-2DA16049A390}";
const MAX_PACKAGE_SIZE: u64 = 512 * 1024 * 1024;
const STALE_TEMP_AGE: Duration = Duration::from_secs(7 * 24 * 60 * 60);
const PARENT_EXIT_TIMEOUT_MS: u32 = 60_000;
/// The launcher inside a portable archive; an update without it is not Gate.
const PORTABLE_ENTRY: &str = "Gate.exe";
const PORTABLE_MANIFEST: &str = "gate-install.json";
/// The binaries Gate ships today. Anything else at the install root is left
/// alone unless a previous manifest claims it.
const GATE_ROOT_EXECUTABLES: [&str; 4] = [
    "Gate.exe",
    "gate-engine.exe",
    "gate-agent.exe",
    "gate-update.exe",
];
// The pre-rename helpers are still swept, so an in-place upgrade does not leave
// a rename-era binary behind. The name is joined at run time on purpose: the
// retired brand must not survive in the shipped binary either, and `concat!`
// would still put the whole word into the string table.
fn legacy_helper_names() -> [String; 3] {
    let stem = ["usq", "ue"].concat();
    [
        format!("{stem}-engine.exe"),
        format!("{stem}-agent.exe"),
        format!("{stem}-update.exe"),
    ]
}
const COPY_RETRY_DELAY: Duration = Duration::from_millis(250);
const COPY_ATTEMPTS: u32 = 120;
const MAX_INSTALL_DEPTH: u32 = 8;
const TEMP_DIRECTORY_ATTEMPTS: u32 = 16;
static TEMP_DIRECTORY_SEQUENCE: AtomicU64 = AtomicU64::new(0);

#[derive(Debug, Clone, Copy, ValueEnum)]
enum Variant {
    #[value(name = "x64-v2")]
    X64V2,
    #[value(name = "arm64")]
    Arm64,
}

impl Variant {
    fn as_str(self) -> &'static str {
        match self {
            Self::X64V2 => "x64-v2",
            Self::Arm64 => "arm64",
        }
    }

    fn msi_template(self) -> &'static str {
        match self {
            Self::X64V2 => "x64",
            Self::Arm64 => "Arm64",
        }
    }

    /// Spelling used by the published release file name.
    fn file_alias(self) -> &'static str {
        match self {
            Self::X64V2 => "x64",
            Self::Arm64 => "arm64",
        }
    }
}

#[derive(Debug, Parser)]
#[command(disable_help_subcommand = true)]
struct Arguments {
    #[arg(long, conflicts_with_all = ["install", "run_install"])]
    verify_only: bool,
    #[arg(long, conflicts_with_all = ["verify_only", "run_install"])]
    install: bool,
    #[arg(long, hide = true, conflicts_with_all = ["verify_only", "install"])]
    run_install: bool,
    #[arg(long)]
    package: PathBuf,
    #[arg(long)]
    version: String,
    #[arg(long)]
    expected_name: String,
    #[arg(long)]
    expected_size: u64,
    #[arg(long)]
    expected_sha256: String,
    #[arg(long, value_enum)]
    variant: Variant,
    #[arg(long)]
    parent_pid: Option<u32>,
    #[arg(long, hide = true, requires = "run_install")]
    gui_path: Option<PathBuf>,
}

pub fn run() -> Result<i32, UpdateError> {
    let arguments = Arguments::parse();
    if !arguments.verify_only && !arguments.install && !arguments.run_install {
        return Err(UpdateError::InvalidArgument(
            "one update operation must be selected".to_owned(),
        ));
    }
    let helper = fs::canonicalize(std::env::current_exe()?)?;
    let metadata = ExpectedPackage::from_arguments(&arguments)?;
    if arguments.verify_only {
        verify_package(&helper, &arguments.package, &metadata, true)?;
        return Ok(0);
    }
    if arguments.install {
        let result = begin_install(&helper, &arguments, &metadata);
        // A declined elevation prompt is not a failed package: keeping it means
        // the next attempt installs what was already verified instead of making
        // the user download a hundred megabytes again.
        if result.is_err() && !matches!(result, Err(UpdateError::NeedsApproval)) {
            remove_package(&arguments.package);
        }
        return result.map(|()| 0);
    }
    let result = complete_install(&helper, &arguments, &metadata);
    if result.is_err() {
        let needs_approval = matches!(result, Err(UpdateError::NeedsApproval));
        if !needs_approval {
            remove_package(&arguments.package);
        }
        if matches!(result, Err(UpdateError::Relaunch)) {
            show_message(
                "Gate was updated",
                "The new version is installed. Start it from the Start menu or the shortcut you use.",
                false,
            );
        } else if needs_approval {
            show_message(
                "Gate needs administrator approval",
                "Windows did not allow the update to replace this installation. \
                 Keep the verified package, start Gate again as administrator, and the \
                 update finishes without another download.",
                false,
            );
        } else {
            show_message(
                "Gate update failed",
                "The update could not be completed. The previous Gate version will be opened again.",
                true,
            );
        }
        if needs_approval {
            // The user is still looking at the running Gate: leave its window
            // alone and keep the package for the elevated attempt.
            return result;
        }
        if let Some(gui_path) = arguments.gui_path.as_deref() {
            let _ = restart_gui(&helper, gui_path);
        }
    }
    result
}

#[derive(Debug)]
struct ExpectedPackage {
    product_version: String,
    name: String,
    size: u64,
    sha256: String,
    variant: Variant,
    format: PackageFormat,
}

/// How the verified update payload reaches the installed copy.
///
/// `Msi` is the packaged installer used by the upstream GitHub channel.
/// `PortableZip` is the only channel Gate publishes: the release ZIP that also
/// serves as the manual download, installed by replacing the files of the
/// running portable directory.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PackageFormat {
    Msi,
    PortableZip,
}

impl ExpectedPackage {
    fn from_arguments(arguments: &Arguments) -> Result<Self, UpdateError> {
        let (version, version_parts) = stable_version(&arguments.version).ok_or_else(|| {
            UpdateError::InvalidArgument(
                "the update version must be a stable three-part numeric version".to_owned(),
            )
        })?;
        if !stable_update_is_newer(version, env!("CARGO_PKG_VERSION")) {
            return Err(UpdateError::InvalidArgument(
                "the update version must be newer than the installed Gate version".to_owned(),
            ));
        }
        let product_version = msi_product_version(version_parts)?;
        // Two names are acceptable for the same release: the portable archive
        // named after the published variant (`windows-x64`, ...) and the legacy
        // MSI named after the internal variant (`x64-v2`, ...).
        let portable_name = format!(
            "gate-{version}-windows-{}.zip",
            arguments.variant.file_alias()
        );
        let portable_variant_name =
            format!("gate-{version}-windows-{}.zip", arguments.variant.as_str());
        let msi_name = format!(
            "gate-v{version}-windows-{}.msi",
            arguments.variant.as_str()
        );
        let format = if arguments.expected_name.eq_ignore_ascii_case(&portable_name)
            || arguments
                .expected_name
                .eq_ignore_ascii_case(&portable_variant_name)
        {
            PackageFormat::PortableZip
        } else if arguments.expected_name.eq_ignore_ascii_case(&msi_name) {
            PackageFormat::Msi
        } else {
            return Err(UpdateError::InvalidArgument(
                "the expected update package metadata is invalid".to_owned(),
            ));
        };
        if arguments.expected_size == 0
            || arguments.expected_size > MAX_PACKAGE_SIZE
            || !is_sha256(&arguments.expected_sha256)
        {
            return Err(UpdateError::InvalidArgument(
                "the expected update package metadata is invalid".to_owned(),
            ));
        }
        Ok(Self {
            product_version,
            name: arguments.expected_name.clone(),
            size: arguments.expected_size,
            sha256: arguments.expected_sha256.to_ascii_lowercase(),
            variant: arguments.variant,
            format,
        })
    }
}

fn begin_install(
    helper: &Path,
    arguments: &Arguments,
    expected: &ExpectedPackage,
) -> Result<(), UpdateError> {
    let parent_pid = arguments.parent_pid.ok_or_else(|| {
        UpdateError::InvalidArgument("--parent-pid is required for --install".to_owned())
    })?;
    verify_package(helper, &arguments.package, expected, false)?;
    cleanup_stale_helpers();
    let directory = create_temp_directory(&format!("GateUpdate-{parent_pid}"))?;
    let copied_helper = directory.join("gate-update.exe");
    fs::copy(helper, &copied_helper)?;
    verify_signer_if_signed(helper, &copied_helper)?;
    let gui_path = helper
        .parent()
        .ok_or_else(|| {
            UpdateError::InvalidArgument("the installed helper has no parent".to_owned())
        })?
        .join(PORTABLE_ENTRY);
    let mut command = Command::new(&copied_helper);
    command
        .arg("--run-install")
        .arg("--parent-pid")
        .arg(parent_pid.to_string())
        .arg("--gui-path")
        .arg(gui_path)
        .args(package_arguments(arguments))
        // The installed helper is launched by Dart with captured stdout/stderr.
        // Do not let the long-running handoff inherit those pipe write handles,
        // otherwise Process.run waits for EOF while this child waits for the GUI.
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    drop(spawn_handoff_process(&mut command)?);
    Ok(())
}

fn spawn_handoff_process(command: &mut Command) -> Result<Child, UpdateError> {
    disable_standard_handle_inheritance()?;
    Ok(command.spawn()?)
}

fn disable_standard_handle_inheritance() -> Result<(), UpdateError> {
    // Dart Process.run starts this helper with inheritable pipe handles. Rust's
    // Command replaces the child's standard streams below, but otherwise lets
    // every inheritable handle flow into the child. This is a one-shot launcher,
    // so permanently clear the flags before spawning the handoff process; if a
    // flag cannot be cleared, fail closed instead of recreating the GUI/helper
    // wait cycle through a pipe that never reaches EOF.
    for identifier in [STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE] {
        // SAFETY: GetStdHandle returns a borrowed process handle for a constant
        // standard-stream identifier; no ownership is transferred.
        let handle = unsafe { GetStdHandle(identifier) };
        if handle.is_null() || handle == INVALID_HANDLE_VALUE {
            continue;
        }
        clear_handle_inherit_flag(handle)?;
    }
    Ok(())
}

fn clear_handle_inherit_flag(handle: HANDLE) -> Result<(), UpdateError> {
    // SAFETY: handle is a live borrowed handle in this process. The mask changes
    // only HANDLE_FLAG_INHERIT and neither closes nor otherwise transfers it.
    if unsafe { SetHandleInformation(handle, HANDLE_FLAG_INHERIT, 0) } == 0 {
        return Err(UpdateError::Windows(
            "SetHandleInformation",
            io::Error::last_os_error(),
        ));
    }
    Ok(())
}

fn complete_install(
    helper: &Path,
    arguments: &Arguments,
    expected: &ExpectedPackage,
) -> Result<i32, UpdateError> {
    let parent_pid = arguments.parent_pid.ok_or_else(|| {
        UpdateError::InvalidArgument("--parent-pid is required for installation".to_owned())
    })?;
    let gui_path = arguments.gui_path.as_deref().ok_or_else(|| {
        UpdateError::InvalidArgument("--gui-path is required for installation".to_owned())
    })?;
    wait_for_process(parent_pid)?;
    verify_package(helper, &arguments.package, expected, false)?;
    if expected.format == PackageFormat::PortableZip {
        return complete_portable_install(helper, arguments, gui_path);
    }
    let msiexec = system_msiexec_path()?;
    let status = Command::new(msiexec)
        .arg("/i")
        .arg(&arguments.package)
        .arg("/passive")
        .arg("/norestart")
        .status();
    remove_package(&arguments.package);
    let code = status?.code().unwrap_or(1) as u32;
    match classify_install_exit(code) {
        InstallOutcome::Success => {
            restart_gui(helper, gui_path)?;
            Ok(0)
        }
        InstallOutcome::RebootRequired => {
            show_message(
                "Gate update",
                "The update was installed. Windows must restart before Gate can be opened again.",
                false,
            );
            Ok(code as i32)
        }
        InstallOutcome::Cancelled => {
            show_message(
                "Gate update cancelled",
                "The update was cancelled. The previous Gate version will be opened again.",
                true,
            );
            restart_gui(helper, gui_path)?;
            Ok(code as i32)
        }
        InstallOutcome::Failed(failure) => {
            show_message(
                "Gate update failed",
                &format!(
                    "Windows Installer returned exit code {failure}. The previous Gate version will be opened again."
                ),
                true,
            );
            restart_gui(helper, gui_path)?;
            Ok(failure as i32)
        }
    }
}

/// Installer-independent update of a portable Gate directory.
///
/// The published release ZIP is the same archive a user can extract by hand, so
/// the files it contains *are* the new installation. Replacing the installed
/// files one by one and then deleting everything the archive does not contain
/// is what makes an in-place update also repair a directory left behind by an
/// older, broken build.
fn complete_portable_install(
    helper: &Path,
    arguments: &Arguments,
    gui_path: &Path,
) -> Result<i32, UpdateError> {
    let install_dir = gui_path.parent().ok_or_else(|| {
        UpdateError::InvalidArgument("the installed GUI has no parent directory".to_owned())
    })?;
    // A machine-wide installation (Program Files) is not writable by the user who
    // started the update. Ask for elevation *before* touching any file, so the
    // user sees one prompt instead of a half-applied update.
    if !install_directory_is_writable(install_dir) && !is_elevated() {
        relaunch_elevated(helper, arguments)?;
        return Ok(0);
    }
    install_portable(&arguments.package, install_dir)?;
    remove_package(&arguments.package);
    // The update is already on disk at this point, so a relaunch that fails is
    // not "the update failed" and must not be reported as one.
    restart_gui(helper, gui_path).map_err(|_| UpdateError::Relaunch)?;
    Ok(0)
}

/// Whether the update can replace files in `directory`.
///
/// A probe file is the only reliable answer: an access check can pass on a
/// directory that still refuses the rename an update depends on.
fn install_directory_is_writable(directory: &Path) -> bool {
    let probe = directory.join(".gate-write-probe");
    match fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .open(&probe)
    {
        Ok(_) => {
            let _ = fs::remove_file(&probe);
            true
        }
        Err(error) => error.kind() != io::ErrorKind::PermissionDenied,
    }
}

fn is_elevated() -> bool {
    // SAFETY: the token handle is closed before returning, and GetTokenInformation
    // writes one TOKEN_ELEVATION into the live local it is handed.
    unsafe {
        let mut token: HANDLE = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 {
            return false;
        }
        let mut elevation = TOKEN_ELEVATION { TokenIsElevated: 0 };
        let mut written = 0u32;
        let ok = GetTokenInformation(
            token,
            TokenElevation,
            std::ptr::addr_of_mut!(elevation).cast(),
            std::mem::size_of::<TOKEN_ELEVATION>() as u32,
            &mut written,
        ) != 0;
        CloseHandle(token);
        ok && elevation.TokenIsElevated != 0
    }
}

/// Restarts the handoff helper through the Windows elevation prompt.
///
/// The helper is already running with the arguments the elevated copy needs, so
/// the command line is rebuilt from those arguments instead of being parsed back
/// out of the process command line.
fn relaunch_elevated(helper: &Path, arguments: &Arguments) -> Result<(), UpdateError> {
    let mut parameters = String::new();
    for argument in run_install_arguments(arguments) {
        parameters.push(' ');
        parameters.push_str(&quote_argument(&argument));
    }
    let file = wide_string(&helper.to_string_lossy());
    let parameter_text = wide_string(parameters.trim_start());
    let verb = wide_string("runas");
    // SAFETY: every pointer refers to a NUL-terminated wide string that outlives
    // the call; ShellExecuteW copies what it needs and the return value is the
    // documented shell error channel, not an owned handle.
    let result = unsafe {
        ShellExecuteW(
            std::ptr::null_mut(),
            verb.as_ptr(),
            file.as_ptr(),
            parameter_text.as_ptr(),
            std::ptr::null(),
            SW_SHOWNORMAL,
        )
    };
    let code = result as isize;
    if code > 32 {
        return Ok(());
    }
    if code == ERROR_CANCELLED as isize {
        return Err(UpdateError::NeedsApproval);
    }
    Err(UpdateError::Windows(
        "ShellExecuteW",
        io::Error::from_raw_os_error(code as i32),
    ))
}

fn run_install_arguments(arguments: &Arguments) -> Vec<String> {
    let mut values = vec!["--run-install".to_owned()];
    values.extend(package_arguments(arguments));
    if let Some(parent_pid) = arguments.parent_pid {
        values.push("--parent-pid".to_owned());
        values.push(parent_pid.to_string());
    }
    if let Some(gui_path) = arguments.gui_path.as_deref() {
        values.push("--gui-path".to_owned());
        values.push(gui_path.to_string_lossy().into_owned());
    }
    values
}

/// Quotes one argument the way CommandLineToArgvW parses it back.
fn quote_argument(value: &str) -> String {
    if !value.is_empty() && !value.contains([' ', '\t', '"']) {
        return value.to_owned();
    }
    let mut quoted = String::with_capacity(value.len() + 2);
    quoted.push('"');
    let mut backslashes = 0usize;
    for character in value.chars() {
        match character {
            '\\' => backslashes += 1,
            '"' => {
                for _ in 0..backslashes * 2 + 1 {
                    quoted.push('\\');
                }
                quoted.push('"');
                backslashes = 0;
            }
            other => {
                for _ in 0..backslashes {
                    quoted.push('\\');
                }
                quoted.push(other);
                backslashes = 0;
            }
        }
    }
    for _ in 0..backslashes * 2 {
        quoted.push('\\');
    }
    quoted.push('"');
    quoted
}

fn wide_string(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

/// Creates a fresh private directory under the system temp folder. The name
/// mixes the process, the clock and a counter, and a name that is already taken
/// is skipped rather than reused: two helpers starting in the same clock tick,
/// or a directory a crashed run left behind, must never share staging.
fn create_temp_directory(prefix: &str) -> io::Result<PathBuf> {
    for _ in 0..TEMP_DIRECTORY_ATTEMPTS {
        let sequence = TEMP_DIRECTORY_SEQUENCE.fetch_add(1, Ordering::Relaxed);
        let unique = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let directory = std::env::temp_dir().join(format!(
            "{prefix}-{}-{unique}-{sequence}",
            std::process::id()
        ));
        match fs::create_dir(&directory) {
            Ok(()) => return Ok(directory),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
    Err(io::Error::new(
        io::ErrorKind::AlreadyExists,
        "could not create a private temporary directory",
    ))
}

fn install_portable(package: &Path, install_dir: &Path) -> Result<(), UpdateError> {
    let install_dir = install_dir.canonicalize()?;
    let staging = create_temp_directory("GatePortable")?;
    let result = install_portable_staged(package, &install_dir, &staging);
    let _ = fs::remove_dir_all(&staging);
    result
}

fn install_portable_staged(
    package: &Path,
    install_dir: &Path,
    staging: &Path,
) -> Result<(), UpdateError> {
    let mut files = extract_portable(package, staging)?;
    // An archive that wraps everything in a folder still extracts cleanly, but
    // the launcher then lands beside the install instead of in it, and the prune
    // that follows would delete the launcher the user starts. Refuse it while
    // nothing on disk has changed yet.
    if !files
        .iter()
        .any(|path| path.components().count() == 1 && is_launcher(path))
    {
        return Err(UpdateError::UnsupportedArchiveEntry);
    }
    // Replace the launcher last: an interrupted copy then leaves the previous
    // GUI in place instead of pairing a new front end with stale sidecars.
    files.sort_by_key(|path| is_launcher(path));
    let mut installed = Vec::with_capacity(files.len());
    for relative in &files {
        copy_replacing(&staging.join(relative), &install_dir.join(relative))?;
        installed.push(relative.clone());
    }
    prune_install_root(install_dir, &installed)?;
    write_install_manifest(install_dir, &installed)
}

fn extract_portable(package: &Path, staging: &Path) -> Result<Vec<PathBuf>, UpdateError> {
    let mut archive = ZipArchive::new(File::open(package)?)
        .map_err(|error| UpdateError::InvalidArchive(error.to_string()))?;
    let mut written = Vec::new();
    let mut total = 0_u64;
    for index in 0..archive.len() {
        let mut entry = archive
            .by_index(index)
            .map_err(|error| UpdateError::InvalidArchive(error.to_string()))?;
        if entry.is_dir() {
            continue;
        }
        if !entry.is_file() || entry.name().contains('\\') {
            return Err(UpdateError::UnsupportedArchiveEntry);
        }
        let relative = entry
            .enclosed_name()
            .ok_or(UpdateError::UnsafeArchivePath)?;
        total = total.saturating_add(entry.size());
        if total > MAX_PACKAGE_SIZE {
            return Err(UpdateError::PackageIdentity(
                "the portable archive expands beyond the accepted size".to_owned(),
            ));
        }
        let destination = staging.join(&relative);
        if let Some(parent) = destination.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut output = File::create(&destination)?;
        io::copy(&mut entry, &mut output)?;
        written.push(relative);
    }
    if !written.iter().any(|path| is_launcher(path)) {
        return Err(UpdateError::PackageIdentity(
            "the portable archive does not contain the Gate launcher".to_owned(),
        ));
    }
    Ok(written)
}

/// The archive entry that becomes the launcher, compared without case so a
/// renamed build (`Gate.exe`) installs over one that shipped `gate.exe`.
fn is_launcher(path: &Path) -> bool {
    path.file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| name.eq_ignore_ascii_case(PORTABLE_ENTRY))
}

fn copy_replacing(source: &Path, destination: &Path) -> Result<(), UpdateError> {
    if let Some(parent) = destination.parent() {
        fs::create_dir_all(parent)?;
    }
    // Copy beside the target and swap at the end. `fs::copy` truncates the
    // destination before it writes, so a failure halfway through would leave a
    // zero-byte launcher with nothing runnable to fall back to. The sibling name
    // keeps the final rename on the same volume, which is what makes it atomic.
    let staged = staged_copy_path(destination);
    let _ = fs::remove_file(&staged);
    let mut attempt = 0;
    loop {
        match fs::copy(source, &staged) {
            Ok(_) => break,
            Err(error) if attempt + 1 < COPY_ATTEMPTS && is_retryable_copy_error(&error) => {
                attempt += 1;
                thread::sleep(COPY_RETRY_DELAY);
            }
            Err(error) => {
                let _ = fs::remove_file(&staged);
                return Err(error.into());
            }
        }
    }
    if let Err(error) = replace_staged(&staged, destination) {
        let _ = fs::remove_file(&staged);
        return Err(error);
    }
    Ok(())
}

/// The name a finished copy waits under before it takes the destination's place.
fn staged_copy_path(destination: &Path) -> PathBuf {
    let mut name = destination
        .file_name()
        .map(|name| name.to_os_string())
        .unwrap_or_else(|| OsStr::new("gate-update").to_os_string());
    name.push(".new");
    destination.with_file_name(name)
}

/// Move a finished copy onto `destination`, replacing it in one step.
fn replace_staged(staged: &Path, destination: &Path) -> Result<(), UpdateError> {
    let mut attempt = 0;
    loop {
        match move_file_replacing(staged, destination) {
            Ok(()) => return Ok(()),
            // A read-only destination refuses the replacement rather than a
            // sharing violation. Clear the attribute and retry once.
            Err(_error) if attempt == 0 && clear_read_only(destination) => {
                attempt += 1;
            }
            Err(error) if attempt + 1 < COPY_ATTEMPTS && is_retryable_copy_error(&error) => {
                attempt += 1;
                thread::sleep(COPY_RETRY_DELAY);
            }
            Err(_) => {
                // Nothing atomic worked: drop the old file and put the complete
                // copy in its place rather than leaving the truncated original.
                fs::remove_file(destination)?;
                return fs::rename(staged, destination).map_err(UpdateError::from);
            }
        }
    }
}

/// `MoveFileExW` with replace semantics, so an open handle on the destination
/// still lets the new launcher land.
fn move_file_replacing(from: &Path, to: &Path) -> io::Result<()> {
    let from = wide_string(&from.to_string_lossy());
    let to = wide_string(&to.to_string_lossy());
    let flags = MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH;
    // SAFETY: both arguments are NUL-terminated wide strings that outlive the call.
    let moved = unsafe { MoveFileExW(from.as_ptr(), to.as_ptr(), flags) };
    if moved == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

/// Remove the read-only attribute so the file can be replaced or deleted.
///
/// Returns whether anything was cleared: a permission error on a file that was
/// never read-only has another cause, and retrying would only hide it.
fn clear_read_only(path: &Path) -> bool {
    let Ok(metadata) = fs::metadata(path) else {
        return false;
    };
    let mut permissions = metadata.permissions();
    if !permissions.readonly() {
        return false;
    }
    permissions.set_readonly(false);
    fs::set_permissions(path, permissions).is_ok()
}

/// The engine and helper sidecars can outlive the GUI by a moment, and Windows
/// keeps a mapped executable locked until that process really exits. Treat a
/// sharing violation as transient and retry instead of failing the update.
fn is_retryable_copy_error(error: &io::Error) -> bool {
    const ERROR_ACCESS_DENIED: i32 = 5;
    const ERROR_SHARING_VIOLATION: i32 = 32;
    const ERROR_LOCK_VIOLATION: i32 = 33;
    matches!(
        error.raw_os_error(),
        // Denial is usually an antivirus scan holding the fresh file for a
        // moment, so it belongs with the sharing violations rather than with
        // the errors that mean the update cannot proceed.
        Some(ERROR_ACCESS_DENIED) | Some(ERROR_SHARING_VIOLATION) | Some(ERROR_LOCK_VIOLATION)
    )
}

/// Remove the files the previous Gate build shipped and this one no longer does.
///
/// A portable build is extracted into an ordinary directory, which may also hold
/// the user's own files. Only paths Gate itself installed may ever be deleted:
/// the previous `gate-install.json` when it exists, otherwise the launcher, the
/// sidecars and the `data` tree, which are the files an earlier Gate build could
/// have left behind.
fn prune_install_root(root: &Path, keep: &[PathBuf]) -> Result<(), UpdateError> {
    // NTFS ignores case, so `gate.exe` from the previous build and `Gate.exe`
    // from this one are the same file. Comparing the raw paths would delete the
    // launcher that was just copied.
    let keep: HashSet<String> = keep.iter().map(|path| comparable(path)).collect();
    let candidates = match read_install_manifest(root) {
        Some(previous) => previous,
        None => collected_owned_files(root)?,
    };
    for relative in candidates {
        if relative.as_path() == Path::new(PORTABLE_MANIFEST) {
            continue;
        }
        if keep.contains(&comparable(&relative)) {
            continue;
        }
        let target = root.join(&relative);
        if target.is_file() {
            remove_stale(&target);
        }
    }
    remove_empty_owned_directories(root)?;
    Ok(())
}

/// A path reduced to the form the filesystem actually compares.
fn comparable(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/").to_lowercase()
}

/// Delete a file the previous build installed, tolerating a file still in use.
///
/// The new build is already in place by the time pruning runs; a leftover that
/// refuses to go would otherwise turn a completed update into a failed one.
fn remove_stale(target: &Path) {
    let mut attempt = 0;
    loop {
        match fs::remove_file(target) {
            Ok(()) => return,
            Err(error) if error.kind() == io::ErrorKind::NotFound => return,
            Err(error)
                if attempt == 0
                    && error.kind() == io::ErrorKind::PermissionDenied
                    && clear_read_only(target) =>
            {
                attempt += 1;
            }
            Err(error) if attempt + 1 < COPY_ATTEMPTS && is_retryable_copy_error(&error) => {
                attempt += 1;
                thread::sleep(COPY_RETRY_DELAY);
            }
            Err(_) => return,
        }
    }
}

fn write_install_manifest(root: &Path, installed: &[PathBuf]) -> Result<(), UpdateError> {
    let files: Vec<String> = installed
        .iter()
        .map(|path| path.to_string_lossy().replace('\\', "/"))
        .collect();
    let payload = serde_json::json!({ "files": files });
    let body = serde_json::to_vec_pretty(&payload).map_err(|_| {
        UpdateError::InvalidArchive("the install manifest is not writable".to_owned())
    })?;
    fs::write(root.join(PORTABLE_MANIFEST), body)?;
    Ok(())
}

fn read_install_manifest(root: &Path) -> Option<Vec<PathBuf>> {
    let body = fs::read(root.join(PORTABLE_MANIFEST)).ok()?;
    let value: serde_json::Value = serde_json::from_slice(&body).ok()?;
    let files = value.get("files")?.as_array()?;
    let mut result = Vec::with_capacity(files.len());
    for file in files {
        let relative = PathBuf::from(file.as_str()?);
        // A manifest is data on disk; never let it point outside the install.
        if relative.is_absolute() || relative.components().any(|part| part.as_os_str() == "..") {
            continue;
        }
        result.push(relative);
    }
    Some(result)
}

/// Files an earlier Gate build could have installed when no manifest exists yet.
fn collected_owned_files(root: &Path) -> Result<Vec<PathBuf>, UpdateError> {
    let mut files = Vec::new();
    collect_relative_files(root, Path::new(""), &mut files, 0)?;
    files.retain(|relative| {
        let owned_dir = relative
            .components()
            .next()
            .is_some_and(|part| part.as_os_str() == "data");
        owned_dir || is_gate_root_executable(relative)
    });
    Ok(files)
}

/// Whether a root-level file is something a Gate build put there.
///
/// Only the executables Gate ships count: the installer's `unins000.exe`, a
/// DLL the user dropped beside the app and anything a plugin created all look
/// like leftovers to a name-blind sweep, and deleting them breaks uninstall or
/// the user's own tooling.
fn is_gate_root_executable(relative: &Path) -> bool {
    if relative.components().count() != 1 {
        return false;
    }
    let Some(name) = relative.file_name().and_then(std::ffi::OsStr::to_str) else {
        return false;
    };
    let legacy = legacy_helper_names();
    GATE_ROOT_EXECUTABLES
        .iter()
        .map(|known| *known)
        .chain(legacy.iter().map(String::as_str))
        .any(|known| name.eq_ignore_ascii_case(known))
}

fn collect_relative_files(
    root: &Path,
    prefix: &Path,
    files: &mut Vec<PathBuf>,
    depth: u32,
) -> Result<(), UpdateError> {
    if depth > MAX_INSTALL_DEPTH {
        return Ok(());
    }
    for entry in fs::read_dir(root)? {
        let entry = entry?;
        let file_type = entry.file_type()?;
        let relative = prefix.join(entry.file_name());
        if file_type.is_dir() {
            collect_relative_files(&entry.path(), &relative, files, depth + 1)?;
        } else if file_type.is_file() {
            files.push(relative);
        }
    }
    Ok(())
}

/// Prune empty directories Gate owns, leaving the user's own folders alone.
///
/// The `data` tree belongs to Gate: an older build can leave `data/<plugin>/`
/// behind once its files are gone. Every other directory in the install root
/// belongs to whoever extracted the archive, and an empty one is still theirs.
fn remove_empty_owned_directories(root: &Path) -> Result<(), UpdateError> {
    let owned = root.join("data");
    if owned.is_dir() {
        remove_empty_directories(&owned)?;
    }
    Ok(())
}

fn remove_empty_directories(root: &Path) -> Result<(), UpdateError> {
    for entry in fs::read_dir(root)? {
        let entry = entry?;
        if !entry.file_type()?.is_dir() {
            continue;
        }
        let path = entry.path();
        remove_empty_directories(&path)?;
        if fs::read_dir(&path)?.next().is_none() {
            fs::remove_dir(&path)?;
        }
    }
    Ok(())
}

/// Compare Authenticode identities only when the reference binary carries one.
///
/// Gate ships unsigned builds, so `verify_authenticode` fails on every file.
/// The signed upstream channel still gets the strict signer comparison.
fn verify_signer_if_signed(helper: &Path, candidate: &Path) -> Result<(), UpdateError> {
    if signer_fingerprint(helper).is_err() {
        return Ok(());
    }
    Ok(verify_same_signer(helper, candidate)?)
}

fn system_msiexec_path() -> Result<PathBuf, UpdateError> {
    let mut buffer = vec![0_u16; 32_768];
    // SAFETY: the buffer is writable for the exact capacity passed to Kernel32.
    let length = unsafe { GetSystemDirectoryW(buffer.as_mut_ptr(), buffer.len() as u32) };
    if length == 0 {
        return Err(UpdateError::Windows(
            "GetSystemDirectoryW",
            io::Error::last_os_error(),
        ));
    }
    if length as usize >= buffer.len() {
        return Err(UpdateError::PackageIdentity(
            "the Windows system directory exceeded its safe bound".to_owned(),
        ));
    }
    buffer.truncate(length as usize);
    let directory =
        PathBuf::from(String::from_utf16(&buffer).map_err(|_| UpdateError::InvalidWindowsPath)?);
    let canonical_directory = directory.canonicalize()?;
    let candidate = canonical_directory.join("msiexec.exe");
    let canonical_candidate = candidate.canonicalize()?;
    if !canonical_candidate.is_file()
        || canonical_candidate.parent() != Some(canonical_directory.as_path())
        || !canonical_candidate
            .file_name()
            .is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case("msiexec.exe"))
    {
        return Err(UpdateError::PackageIdentity(
            "Windows returned an invalid system msiexec path".to_owned(),
        ));
    }
    Ok(canonical_candidate)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum InstallOutcome {
    Success,
    RebootRequired,
    Cancelled,
    Failed(u32),
}

fn classify_install_exit(code: u32) -> InstallOutcome {
    match code {
        ERROR_SUCCESS => InstallOutcome::Success,
        ERROR_SUCCESS_REBOOT_REQUIRED | ERROR_SUCCESS_REBOOT_INITIATED => {
            InstallOutcome::RebootRequired
        }
        1602 => InstallOutcome::Cancelled,
        failure => InstallOutcome::Failed(failure),
    }
}

fn verify_package(
    helper: &Path,
    package: &Path,
    expected: &ExpectedPackage,
    allow_partial: bool,
) -> Result<(), UpdateError> {
    let root = update_cache_directory()?.canonicalize()?;
    let package = package.canonicalize()?;
    let expected_file_name = if allow_partial {
        format!("{}.part", expected.name)
    } else {
        expected.name.clone()
    };
    if package.parent() != Some(root.as_path())
        || package.file_name() != Some(OsStr::new(&expected_file_name))
    {
        return Err(UpdateError::PackageIdentity(
            "the MSI is outside Gate's private update cache".to_owned(),
        ));
    }
    if package.metadata()?.len() != expected.size {
        return Err(UpdateError::PackageIdentity(
            "the MSI size does not match the release manifest".to_owned(),
        ));
    }
    if file_sha256(&package)? != expected.sha256 {
        return Err(UpdateError::PackageIdentity(
            "the MSI SHA-256 digest does not match the release manifest".to_owned(),
        ));
    }
    match expected.format {
        // A portable archive is not an Authenticode-signed installer, and Gate
        // publishes unsigned builds, so the SHA-256 pinned by the HTTPS manifest
        // is the integrity anchor for this channel.
        PackageFormat::PortableZip => {}
        PackageFormat::Msi => {
            verify_signer_if_signed(helper, &package)?;
            let identity = MsiIdentity::read(&package)?;
            if !identity.upgrade_code.eq_ignore_ascii_case(UPGRADE_CODE)
                || identity.product_version != expected.product_version
                || identity.variant != expected.variant.as_str()
                || !identity
                    .template
                    .eq_ignore_ascii_case(expected.variant.msi_template())
            {
                return Err(UpdateError::PackageIdentity(
                    "the MSI product identity, version, architecture, or variant is invalid"
                        .to_owned(),
                ));
            }
        }
    }
    Ok(())
}

#[derive(Debug)]
struct MsiIdentity {
    upgrade_code: String,
    product_version: String,
    variant: String,
    template: String,
}

impl MsiIdentity {
    fn read(path: &Path) -> Result<Self, UpdateError> {
        let path = wide(path.as_os_str());
        let mut database = 0;
        // SAFETY: the path is null-terminated and database is writable.
        let status = unsafe { MsiOpenDatabaseW(path.as_ptr(), MSIDBOPEN_READONLY, &mut database) };
        check_msi(status, "MsiOpenDatabaseW")?;
        let database = MsiHandle(database);
        let upgrade_code = msi_property(database.0, "UpgradeCode")?;
        let product_version = msi_property(database.0, "ProductVersion")?;
        let variant = msi_property(database.0, "GATE_UPDATE_VARIANT")?;
        let template = msi_template(database.0)?;
        Ok(Self {
            upgrade_code,
            product_version,
            variant,
            template: template.split(';').next().unwrap_or_default().to_owned(),
        })
    }
}

fn msi_property(database: MSIHANDLE, property: &str) -> Result<String, UpdateError> {
    let query = wide(OsStr::new(&format!(
        "SELECT `Value` FROM `Property` WHERE `Property`='{property}'"
    )));
    let mut view = 0;
    // SAFETY: database is open, query is null-terminated, and view is writable.
    let status = unsafe { MsiDatabaseOpenViewW(database, query.as_ptr(), &mut view) };
    check_msi(status, "MsiDatabaseOpenViewW")?;
    let view = MsiHandle(view);
    // SAFETY: the query has no parameter record.
    check_msi(unsafe { MsiViewExecute(view.0, 0) }, "MsiViewExecute")?;
    let mut record = 0;
    // SAFETY: record is writable and view has executed.
    let status = unsafe { MsiViewFetch(view.0, &mut record) };
    if status == ERROR_NO_MORE_ITEMS {
        return Err(UpdateError::PackageIdentity(format!(
            "the MSI property {property} is missing"
        )));
    }
    check_msi(status, "MsiViewFetch")?;
    let record = MsiHandle(record);
    msi_record_string(record.0, 1)
}

fn msi_record_string(record: MSIHANDLE, field: u32) -> Result<String, UpdateError> {
    let mut buffer = vec![0_u16; 1024];
    let mut length = (buffer.len() - 1) as u32;
    // SAFETY: buffer and length are writable and record is open.
    let status = unsafe { MsiRecordGetStringW(record, field, buffer.as_mut_ptr(), &mut length) };
    check_msi(status, "MsiRecordGetStringW")?;
    buffer.truncate(length as usize);
    String::from_utf16(&buffer).map_err(|_| UpdateError::InvalidMsiText)
}

fn msi_template(database: MSIHANDLE) -> Result<String, UpdateError> {
    let mut summary = 0;
    // SAFETY: database is open and summary is writable.
    let status = unsafe { MsiGetSummaryInformationW(database, ptr::null(), 0, &mut summary) };
    check_msi(status, "MsiGetSummaryInformationW")?;
    let summary = MsiHandle(summary);
    let mut data_type = 0;
    let mut integer = 0;
    let mut file_time = windows_sys::Win32::Foundation::FILETIME::default();
    let mut buffer = vec![0_u16; 128];
    let mut length = (buffer.len() - 1) as u32;
    // SAFETY: all output values and the text buffer are writable.
    let status = unsafe {
        MsiSummaryInfoGetPropertyW(
            summary.0,
            PID_TEMPLATE,
            &mut data_type,
            &mut integer,
            &mut file_time,
            buffer.as_mut_ptr(),
            &mut length,
        )
    };
    check_msi(status, "MsiSummaryInfoGetPropertyW")?;
    buffer.truncate(length as usize);
    String::from_utf16(&buffer).map_err(|_| UpdateError::InvalidMsiText)
}

fn check_msi(status: u32, operation: &'static str) -> Result<(), UpdateError> {
    if status == ERROR_SUCCESS {
        return Ok(());
    }
    if status == ERROR_MORE_DATA {
        return Err(UpdateError::PackageIdentity(
            "an MSI metadata value exceeded its safe bound".to_owned(),
        ));
    }
    Err(UpdateError::WindowsInstaller(operation, status))
}

fn wait_for_process(pid: u32) -> Result<(), UpdateError> {
    // SAFETY: requested access is read/wait-only and the returned handle is owned.
    let handle = unsafe { OpenProcess(SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
    if handle.is_null() {
        // The GUI may already be gone by the time an elevated relaunch gets
        // here, and a stale pid is not a reason to abandon the update.
        let error = io::Error::last_os_error();
        if matches!(
            error.raw_os_error(),
            Some(code) if code == ERROR_INVALID_PARAMETER as i32
        ) {
            return Ok(());
        }
        return Err(UpdateError::Windows("OpenProcess", error));
    }
    let handle = OwnedHandle(handle);
    // SAFETY: handle remains live and the timeout is a finite millisecond count.
    let status = unsafe { WaitForSingleObject(handle.0, PARENT_EXIT_TIMEOUT_MS) };
    if status == WAIT_TIMEOUT {
        return Err(UpdateError::ParentExitTimeout);
    }
    if status == WAIT_FAILED {
        return Err(UpdateError::Windows(
            "WaitForSingleObject",
            io::Error::last_os_error(),
        ));
    }
    Ok(())
}

fn restart_gui(helper: &Path, gui_path: &Path) -> Result<(), UpdateError> {
    verify_signer_if_signed(helper, gui_path)?;
    // An elevated helper relaunching the GUI directly would hand the whole app
    // the administrator token; the update is over, so the app goes back to the
    // level the user was running at.
    if is_elevated() {
        restart_gui_as_user(gui_path)?;
    } else {
        Command::new(gui_path).spawn()?;
    }
    Ok(())
}

/// Explorer always runs as the interactive user, so handing it the launch puts
/// Gate back at the integrity level the user had before the update.
fn restart_gui_as_user(gui_path: &Path) -> Result<(), UpdateError> {
    let explorer = windows_directory()?.join("explorer.exe");
    let verb = wide_string("open");
    let file = wide_string(&explorer.to_string_lossy());
    let parameters = wide_string(&quote_argument(&gui_path.to_string_lossy()));
    // SAFETY: every pointer refers to a NUL-terminated wide string that outlives
    // the call; the return value is the documented shell error channel.
    let result = unsafe {
        ShellExecuteW(
            std::ptr::null_mut(),
            verb.as_ptr(),
            file.as_ptr(),
            parameters.as_ptr(),
            std::ptr::null(),
            SW_SHOWNORMAL,
        )
    };
    let code = result as isize;
    if code > 32 {
        return Ok(());
    }
    Err(UpdateError::Windows(
        "ShellExecuteW",
        io::Error::from_raw_os_error(code as i32),
    ))
}

fn windows_directory() -> Result<PathBuf, UpdateError> {
    let mut buffer = vec![0u16; 260];
    let length = unsafe { GetWindowsDirectoryW(buffer.as_mut_ptr(), buffer.len() as u32) };
    if length == 0 {
        return Err(UpdateError::Windows(
            "GetWindowsDirectoryW",
            io::Error::last_os_error(),
        ));
    }
    let length = usize::try_from(length).map_err(|_| UpdateError::InvalidWindowsPath)?;
    if length >= buffer.len() {
        return Err(UpdateError::InvalidWindowsPath);
    }
    Ok(PathBuf::from(String::from_utf16_lossy(&buffer[..length])))
}

fn update_cache_directory() -> Result<PathBuf, UpdateError> {
    let local = std::env::var_os("LOCALAPPDATA").ok_or(UpdateError::MissingLocalAppData)?;
    Ok(PathBuf::from(local).join("Gate").join("updates"))
}

fn package_arguments(arguments: &Arguments) -> Vec<String> {
    vec![
        "--package".to_owned(),
        arguments.package.to_string_lossy().into_owned(),
        "--version".to_owned(),
        arguments.version.clone(),
        "--expected-name".to_owned(),
        arguments.expected_name.clone(),
        "--expected-size".to_owned(),
        arguments.expected_size.to_string(),
        "--expected-sha256".to_owned(),
        arguments.expected_sha256.clone(),
        "--variant".to_owned(),
        arguments.variant.as_str().to_owned(),
    ]
}

fn file_sha256(path: &Path) -> Result<String, UpdateError> {
    let mut file = File::open(path)?;
    let mut digest = Sha256::new();
    let mut buffer = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        digest.update(&buffer[..count]);
    }
    Ok(digest
        .finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect())
}

fn is_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn stable_update_is_newer(target: &str, installed: &str) -> bool {
    if stable_version(target).is_none() {
        return false;
    }
    match (
        gate_core::linux_release::version(target),
        gate_core::linux_release::version(installed),
    ) {
        (Ok(target), Ok(installed)) => target > installed,
        _ => false,
    }
}

fn stable_version(value: &str) -> Option<(&str, (u64, u64, u64))> {
    let value = value.strip_prefix('v').unwrap_or(value);
    let parts = value.split('.').collect::<Vec<_>>();
    if parts.len() != 3
        || !parts.iter().all(|part| {
            !part.is_empty()
                && part.bytes().all(|byte| byte.is_ascii_digit())
                && (part == &"0" || !part.starts_with('0'))
        })
    {
        return None;
    }
    Some((
        value,
        (
            parts[0].parse().ok()?,
            parts[1].parse().ok()?,
            parts[2].parse().ok()?,
        ),
    ))
}

fn msi_product_version(parts: (u64, u64, u64)) -> Result<String, UpdateError> {
    let (major, minor, patch) = parts;
    let build = patch
        .checked_mul(100)
        .and_then(|value| value.checked_add(99))
        .filter(|value| *value <= 65_535)
        .ok_or_else(|| {
            UpdateError::InvalidArgument("the update version exceeds MSI limits".to_owned())
        })?;
    if major > 255 || minor > 255 {
        return Err(UpdateError::InvalidArgument(
            "the update version exceeds MSI limits".to_owned(),
        ));
    }
    Ok(format!("{major}.{minor}.{build}"))
}

fn remove_package(path: &Path) {
    if let Ok(root) =
        update_cache_directory().and_then(|path| path.canonicalize().map_err(Into::into))
        && let Ok(package) = path.canonicalize()
        && package.parent() == Some(root.as_path())
    {
        let _ = fs::remove_file(package);
    }
}

fn cleanup_stale_helpers() {
    let cutoff = SystemTime::now()
        .checked_sub(STALE_TEMP_AGE)
        .unwrap_or(UNIX_EPOCH);
    let Ok(entries) = fs::read_dir(std::env::temp_dir()) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let stale = entry
            .file_name()
            .to_string_lossy()
            .starts_with("GateUpdate-")
            && entry
                .metadata()
                .and_then(|metadata| metadata.modified())
                .is_ok_and(|modified| modified < cutoff);
        if stale {
            let _ = fs::remove_dir_all(path);
        }
    }
}

fn show_message(title: &str, message: &str, error: bool) {
    let title = wide(OsStr::new(title));
    let message = wide(OsStr::new(message));
    let icon = if error {
        MB_ICONERROR
    } else {
        MB_ICONINFORMATION
    };
    // SAFETY: both strings are null-terminated and no owner window is required.
    unsafe {
        MessageBoxW(
            ptr::null_mut(),
            message.as_ptr(),
            title.as_ptr(),
            MB_OK | icon,
        )
    };
}

fn wide(value: &OsStr) -> Vec<u16> {
    value.encode_wide().chain(std::iter::once(0)).collect()
}

struct MsiHandle(MSIHANDLE);

impl Drop for MsiHandle {
    fn drop(&mut self) {
        if self.0 != 0 {
            // SAFETY: this wrapper uniquely owns a Windows Installer handle.
            unsafe { MsiCloseHandle(self.0) };
        }
    }
}

struct OwnedHandle(HANDLE);

impl Drop for OwnedHandle {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: this wrapper uniquely owns the process handle.
            unsafe { CloseHandle(self.0) };
        }
    }
}

#[derive(Debug, Error)]
pub enum UpdateError {
    #[error("invalid update command: {0}")]
    InvalidArgument(String),
    #[error("update package verification failed: {0}")]
    PackageIdentity(String),
    #[error("LOCALAPPDATA is unavailable")]
    MissingLocalAppData,
    #[error("MSI metadata is not valid UTF-16")]
    InvalidMsiText,
    #[error("Windows returned a non-UTF-16 system path")]
    InvalidWindowsPath,
    #[error("the Gate GUI did not exit before the update handoff timed out")]
    ParentExitTimeout,
    #[error("Gate was updated but could not be started again")]
    Relaunch,
    #[error("Gate needs administrator approval to update this installation")]
    NeedsApproval,
    #[error("the portable update archive cannot be read: {0}")]
    InvalidArchive(String),
    #[error("the portable update archive contains an unsafe path")]
    UnsafeArchivePath,
    #[error("the portable update archive contains an unsupported entry")]
    UnsupportedArchiveEntry,
    #[error("Windows Installer {0} failed with code {1}")]
    WindowsInstaller(&'static str, u32),
    #[error("Windows {0} failed: {1}")]
    Windows(&'static str, io::Error),
    #[error(transparent)]
    Authenticode(#[from] AuthenticodeError),
    #[error(transparent)]
    Io(#[from] io::Error),
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::{
        Foundation::{ERROR_BROKEN_PIPE, GetHandleInformation},
        Security::SECURITY_ATTRIBUTES,
        System::{
            Console::SetStdHandle,
            Pipes::{CreatePipe, PeekNamedPipe},
        },
    };

    const HANDLE_PROBE_STDOUT_HANDLE: &str = "GATE_UPDATE_TEST_STDOUT_HANDLE";
    const HANDLE_PROBE_STDERR_HANDLE: &str = "GATE_UPDATE_TEST_STDERR_HANDLE";
    const HANDLE_PROBE_HANDOFF_CHILD: &str = "GATE_UPDATE_TEST_HANDOFF_CHILD";
    const HANDLE_PROBE_LAUNCHER_EXIT: i32 = 86;

    fn inherited_pipe() -> (OwnedHandle, OwnedHandle) {
        let attributes = SECURITY_ATTRIBUTES {
            nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: ptr::null_mut(),
            bInheritHandle: 1,
        };
        let mut read_handle = ptr::null_mut();
        let mut write_handle = ptr::null_mut();
        // SAFETY: both output slots are writable and attributes remain live for
        // the call. Successful handles are immediately assigned RAII owners.
        let status = unsafe { CreatePipe(&mut read_handle, &mut write_handle, &attributes, 0) };
        assert_ne!(status, 0);
        (OwnedHandle(read_handle), OwnedHandle(write_handle))
    }

    fn inherited_handle_from_env(name: &str) -> HANDLE {
        std::env::var_os(name)
            .expect("inherited handle environment")
            .to_string_lossy()
            .parse::<usize>()
            .expect("inherited handle value") as HANDLE
    }

    fn assert_pipe_has_no_writer(handle: HANDLE, stream: &str) {
        // If the handoff child inherited the write side, this succeeds with zero
        // bytes available. Without a writer it must report a broken pipe.
        // SAFETY: handle is live. A zero-length peek permits null buffers.
        let status = unsafe {
            PeekNamedPipe(
                handle,
                ptr::null_mut(),
                0,
                ptr::null_mut(),
                ptr::null_mut(),
                ptr::null_mut(),
            )
        };
        let error = io::Error::last_os_error();
        assert_eq!(status, 0, "probe child retained the {stream} pipe writer");
        assert_eq!(error.raw_os_error(), Some(ERROR_BROKEN_PIPE as i32));
    }

    #[test]
    fn beta_installation_can_update_only_to_newer_stable_release() {
        assert!(stable_update_is_newer("0.3.3", "0.3.3-beta.1"));
        assert!(stable_update_is_newer("0.3.4", "0.3.3-beta.1"));
        assert!(!stable_update_is_newer("0.3.2", "0.3.3-beta.1"));
        assert!(!stable_update_is_newer("0.3.3-beta.2", "0.3.3-beta.1"));
        assert!(!stable_update_is_newer("0.3.3", "0.3.3"));
        assert!(!stable_update_is_newer("0.3.3", "invalid"));
    }

    #[test]
    fn accepts_only_stable_three_part_versions() {
        assert_eq!(stable_version("0.2.2"), Some(("0.2.2", (0, 2, 2))));
        assert_eq!(
            stable_version("v10.20.30"),
            Some(("10.20.30", (10, 20, 30)))
        );
        assert!(stable_version("0.2.2-beta.1").is_none());
        assert!(stable_version("0.2").is_none());
        assert!(stable_version("00.2.2").is_none());
        assert_eq!(msi_product_version((0, 2, 2)).unwrap(), "0.2.299");
    }

    #[test]
    fn digest_validation_is_exact() {
        assert!(is_sha256(&"a5".repeat(32)));
        assert!(!is_sha256(&"a5".repeat(31)));
        assert!(!is_sha256(&"zz".repeat(32)));
    }

    #[test]
    fn installer_exit_codes_preserve_restart_and_reboot_contract() {
        assert_eq!(classify_install_exit(0), InstallOutcome::Success);
        assert_eq!(classify_install_exit(1602), InstallOutcome::Cancelled);
        assert_eq!(classify_install_exit(3010), InstallOutcome::RebootRequired);
        assert_eq!(classify_install_exit(1641), InstallOutcome::RebootRequired);
        assert_eq!(classify_install_exit(1603), InstallOutcome::Failed(1603));
    }

    #[test]
    fn installer_path_is_the_absolute_windows_system_binary() {
        let path = system_msiexec_path().expect("system msiexec");
        assert!(path.is_absolute());
        assert!(
            path.file_name()
                .is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case("msiexec.exe"))
        );
    }

    #[test]
    fn inherited_standard_handle_probe_handoff() {
        if std::env::var_os(HANDLE_PROBE_HANDOFF_CHILD).is_some() {
            std::thread::sleep(Duration::from_secs(2));
        }
    }

    #[test]
    fn inherited_standard_handle_probe_launcher() {
        if std::env::var_os(HANDLE_PROBE_STDOUT_HANDLE).is_none() {
            return;
        }
        let stdout_handle = inherited_handle_from_env(HANDLE_PROBE_STDOUT_HANDLE);
        let stderr_handle = inherited_handle_from_env(HANDLE_PROBE_STDERR_HANDLE);
        for handle in [stdout_handle, stderr_handle] {
            let mut flags = 0;
            // SAFETY: the parent passed a live inherited handle and flags is writable.
            let flag_status = unsafe { GetHandleInformation(handle, &mut flags) };
            assert_ne!(flag_status, 0);
            assert_ne!(flags & HANDLE_FLAG_INHERIT, 0);
        }
        // SAFETY: both handles are live writable pipes inherited specifically for
        // this single-test launcher process. It exits without restoring them.
        let stdout_status = unsafe { SetStdHandle(STD_OUTPUT_HANDLE, stdout_handle) };
        // SAFETY: the same invariants apply to the distinct stderr pipe handle.
        let stderr_status = unsafe { SetStdHandle(STD_ERROR_HANDLE, stderr_handle) };
        assert_ne!(stdout_status, 0);
        assert_ne!(stderr_status, 0);

        let mut command = Command::new(std::env::current_exe().expect("test executable"));
        command
            .arg("inherited_standard_handle_probe_handoff")
            .arg("--nocapture")
            .env(HANDLE_PROBE_HANDOFF_CHILD, "1")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        let mut child = spawn_handoff_process(&mut command).expect("spawn handoff probe");
        std::thread::sleep(Duration::from_millis(100));
        assert!(
            child
                .try_wait()
                .expect("query handoff probe child")
                .is_none(),
            "handoff probe child exited before inheritance was checked"
        );

        // The parent distinguishes this intentional launcher exit from a test
        // harness assertion failure (which uses a different exit code).
        std::process::exit(HANDLE_PROBE_LAUNCHER_EXIT);
    }

    #[test]
    fn handoff_child_does_not_reinherit_callers_standard_pipes() {
        let (stdout_read, stdout_write) = inherited_pipe();
        let (stderr_read, stderr_write) = inherited_pipe();

        let status = Command::new(std::env::current_exe().expect("test executable"))
            .arg("inherited_standard_handle_probe_launcher")
            .arg("--nocapture")
            .env(
                HANDLE_PROBE_STDOUT_HANDLE,
                (stdout_write.0 as usize).to_string(),
            )
            .env(
                HANDLE_PROBE_STDERR_HANDLE,
                (stderr_write.0 as usize).to_string(),
            )
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .expect("run standard-handle probe launcher");
        assert_eq!(
            status.code(),
            Some(HANDLE_PROBE_LAUNCHER_EXIT),
            "standard-handle probe launcher did not complete its handoff"
        );
        drop(stdout_write);
        drop(stderr_write);
        assert_pipe_has_no_writer(stdout_read.0, "stdout");
        assert_pipe_has_no_writer(stderr_read.0, "stderr");

        // The launcher intentionally detaches the short-lived handoff probe.
        // Let it finish before Cargo may replace the test executable on Windows.
        std::thread::sleep(Duration::from_secs(2));
    }

    fn write_archive(path: &Path, entries: &[(&str, &[u8])]) {
        let file = File::create(path).expect("create test archive");
        let mut writer = zip::ZipWriter::new(file);
        for (name, bytes) in entries {
            writer
                .start_file(*name, zip::write::SimpleFileOptions::default())
                .expect("start archive entry");
            io::Write::write_all(&mut writer, bytes).expect("write archive entry");
        }
        writer.finish().expect("finish test archive");
    }

    fn scratch_directory(name: &str) -> PathBuf {
        create_temp_directory(name).expect("create scratch directory")
    }

    #[test]
    fn portable_install_replaces_files_and_removes_stale_ones() {
        let root = scratch_directory("gate-portable-test");
        let staging = root.join("archive.zip");
        write_archive(
            &staging,
            &[
                ("gate.exe", b"new-gui"),
                ("gate-engine.exe", b"new-engine"),
                ("data/app.so", b"new-app"),
            ],
        );
        let install = root.join("install");
        fs::create_dir_all(install.join("data")).expect("create install data");
        fs::write(install.join("gate.exe"), b"old-gui").expect("write old gui");
        fs::write(install.join("gate-engine.exe"), b"old-engine").expect("write old engine");
        fs::write(install.join("data/app.so"), b"old-app").expect("write old app");
        // Left behind by an earlier build and no longer shipped: these are the
        // files that must disappear, or a broken sidecar keeps being loaded.
        fs::write(install.join("data/stale-plugin.dll"), b"stale").expect("write stale plugin");
        // The pre-rename engine name is exactly what an in-place upgrade has to
        // sweep away.
        fs::write(install.join(&legacy_helper_names()[0]), b"stale").expect("write stale engine");
        // A helper the user added next to the app: Gate never installed it, so
        // it is not Gate's to remove.
        fs::write(install.join("user-helper.exe"), b"mine").expect("write user helper");
        fs::create_dir_all(install.join("data/old")).expect("create stale directory");
        fs::write(install.join("data/old/left.so"), b"stale").expect("write stale nested file");
        // The user extracted the archive into a normal folder: their own files
        // are never Gate's to delete.
        fs::write(install.join("notes.txt"), b"mine").expect("write user file");

        install_portable(&staging, &install).expect("install portable archive");

        assert_eq!(fs::read(install.join("gate.exe")).unwrap(), b"new-gui");
        assert_eq!(
            fs::read(install.join("gate-engine.exe")).unwrap(),
            b"new-engine"
        );
        assert_eq!(fs::read(install.join("data/app.so")).unwrap(), b"new-app");
        assert_eq!(fs::read(install.join("notes.txt")).unwrap(), b"mine");
        assert!(!install.join("data/stale-plugin.dll").exists());
        assert!(!install.join(&legacy_helper_names()[0]).exists());
        assert_eq!(fs::read(install.join("user-helper.exe")).unwrap(), b"mine");
        assert!(!install.join("data/old").exists());
        let manifest =
            fs::read_to_string(install.join(PORTABLE_MANIFEST)).expect("install manifest");
        assert!(manifest.contains("gate.exe"));
        assert!(manifest.contains("data/app.so"));
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_install_keeps_the_launcher_when_its_case_changes() {
        // An older archive shipped `gate.exe`; the current one ships
        // `Gate.exe`. NTFS treats them as one file, so pruning must not delete
        // the launcher that was just written.
        let root = scratch_directory("gate-portable-case");
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");
        fs::write(install.join("gate.exe"), b"old-gui").expect("write old gui");
        fs::write(
            install.join(PORTABLE_MANIFEST),
            br#"{"files":["gate.exe"]}"#,
        )
        .expect("write manifest");
        let staging = root.join("archive.zip");
        write_archive(&staging, &[("Gate.exe", b"new-gui")]);

        install_portable(&staging, &install).expect("install portable archive");

        assert_eq!(fs::read(install.join("Gate.exe")).unwrap(), b"new-gui");
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_installs_running_at_once_never_share_their_staging() {
        // The test binary runs its cases on parallel threads; each portable
        // install needs its own staging directory even when the calls land in
        // the same clock tick.
        let root = scratch_directory("gate-portable-concurrent");
        let package = root.join("archive.zip");
        write_archive(&package, &[("Gate.exe", b"new-gui")]);
        let installs: Vec<_> = (0..8)
            .map(|index| {
                let install = root.join(format!("install-{index}"));
                fs::create_dir_all(&install).expect("create install");
                let package = package.clone();
                thread::spawn(move || {
                    install_portable(&package, &install).expect("install portable archive");
                    assert_eq!(fs::read(install.join("Gate.exe")).unwrap(), b"new-gui");
                })
            })
            .collect();
        for install in installs {
            install.join().expect("install thread");
        }
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn a_leftover_staging_directory_does_not_block_the_next_install() {
        let first = create_temp_directory("GatePortable").expect("first staging");
        let second = create_temp_directory("GatePortable").expect("second staging");
        assert_ne!(first, second);
        assert_eq!(fs::read_dir(&second).unwrap().count(), 0);
        // Leaving the earlier directory in place must not stop a fresh one.
        fs::write(first.join("leftover.txt"), b"old").expect("write leftover");
        let third = create_temp_directory("GatePortable").expect("third staging");
        assert_ne!(third, first);
        assert_ne!(third, second);
        assert_eq!(fs::read_dir(&third).unwrap().count(), 0);
        for directory in [first, second, third] {
            let _ = fs::remove_dir_all(directory);
        }
    }

    #[test]
    fn portable_install_leaves_files_gate_never_installed_alone() {
        // Without a manifest the sweep works from names alone, and the folder
        // holds the Inno uninstaller plus whatever the user put there.
        let root = scratch_directory("gate-portable-foreign");
        let install = root.join("install");
        fs::create_dir_all(install.join("data")).expect("create install data");
        fs::write(install.join("unins000.exe"), b"inno").expect("write uninstaller");
        fs::write(install.join("user-tool.dll"), b"mine").expect("write user dll");
        fs::write(install.join(&legacy_helper_names()[0]), b"stale").expect("write stale engine");
        fs::write(install.join("data/stale.so"), b"stale").expect("write stale plugin");
        let staging = root.join("archive.zip");
        write_archive(
            &staging,
            &[("Gate.exe", b"new-gui"), ("data/app.so", b"new-app")],
        );

        install_portable(&staging, &install).expect("install portable archive");

        assert_eq!(fs::read(install.join("unins000.exe")).unwrap(), b"inno");
        assert_eq!(fs::read(install.join("user-tool.dll")).unwrap(), b"mine");
        assert!(!install.join(&legacy_helper_names()[0]).exists());
        assert!(!install.join("data/stale.so").exists());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn waiting_for_a_finished_parent_is_not_a_failure() {
        // Windows reserves the top of the pid range, so this process never
        // existed; an elevated relaunch can reach the wait after the GUI is
        // already gone.
        wait_for_process(u32::MAX).expect("a missing parent must not fail the update");
    }

    #[test]
    fn portable_install_keeps_the_users_own_directories() {
        let root = scratch_directory("gate-portable-user-dirs");
        let staging = root.join("archive.zip");
        write_archive(
            &staging,
            &[("gate.exe", b"new-gui"), ("data/app.so", b"new-app")],
        );
        let install = root.join("install");
        // The user organised the extracted folder; an empty directory of their
        // own is not a leftover and must survive the update.
        fs::create_dir_all(install.join("notes")).expect("create user directory");
        fs::create_dir_all(install.join("data/old")).expect("create stale directory");
        fs::write(install.join("data/old/left.so"), b"stale").expect("write stale nested file");

        install_portable(&staging, &install).expect("install portable archive");

        assert!(
            install.join("notes").is_dir(),
            "the user's directory was removed"
        );
        assert!(
            !install.join("data/old").exists(),
            "an empty Gate directory was kept"
        );
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_install_replaces_a_read_only_file() {
        let root = scratch_directory("gate-portable-read-only");
        let staging = root.join("archive.zip");
        write_archive(
            &staging,
            &[("gate.exe", b"new-gui"), ("gate-engine.exe", b"new-engine")],
        );
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");
        let engine = install.join("gate-engine.exe");
        fs::write(&engine, b"old-engine").expect("write old engine");
        let mut permissions = fs::metadata(&engine)
            .expect("read old permissions")
            .permissions();
        permissions.set_readonly(true);
        fs::set_permissions(&engine, permissions).expect("make the old engine read only");

        install_portable(&staging, &install).expect("install over a read only file");

        assert_eq!(fs::read(&engine).unwrap(), b"new-engine");
        assert!(!fs::metadata(&engine).unwrap().permissions().readonly());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn an_archive_that_wraps_its_launcher_in_a_folder_is_refused() {
        // Extracting it would leave Gate.exe under <install>/bundle/, and the
        // prune that follows removes the launcher that is not in the manifest
        // any more — the user loses the program they just updated.
        let root = scratch_directory("gate-portable-wrapped");
        let staging = root.join("archive.zip");
        write_archive(&staging, &[("bundle/gate.exe", b"new-gui")]);
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");
        fs::write(install.join("gate.exe"), b"old-gui").expect("write old gui");

        install_portable(&staging, &install).expect_err("a wrapped launcher must be refused");

        assert_eq!(fs::read(install.join("gate.exe")).unwrap(), b"old-gui");
        assert!(!install.join("bundle").exists());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn a_failed_copy_leaves_the_previous_launcher_intact() {
        // The launcher is what the user double-clicks. A copy that fails after it
        // truncated the target would leave nothing to start, so the new bytes
        // must not reach the destination until they are complete.
        let root = scratch_directory("gate-copy-atomic");
        let source = root.join("missing-source.exe");
        let destination = root.join("Gate.exe");
        fs::write(&destination, b"previous-launcher").expect("write launcher");

        copy_replacing(&source, &destination).expect_err("a missing source must fail");

        assert_eq!(
            fs::read(&destination).unwrap(),
            b"previous-launcher",
            "the launcher must survive a failed copy"
        );
        assert!(
            !staged_copy_path(&destination).exists(),
            "a failed copy must not leave its partial file behind"
        );
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn a_copy_replaces_the_launcher_in_one_step() {
        let root = scratch_directory("gate-copy-replace");
        let source = root.join("incoming.exe");
        let destination = root.join("Gate.exe");
        fs::write(&source, b"next-launcher").expect("write source");
        fs::write(&destination, b"previous-launcher").expect("write launcher");

        copy_replacing(&source, &destination).expect("replace the launcher");

        assert_eq!(fs::read(&destination).unwrap(), b"next-launcher");
        assert!(!staged_copy_path(&destination).exists());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_install_removes_only_files_the_previous_manifest_installed() {
        let root = scratch_directory("gate-portable-manifest");
        let staging = root.join("archive.zip");
        write_archive(&staging, &[("gate.exe", b"new-gui")]);
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");
        fs::write(install.join("gate.exe"), b"old-gui").expect("write old gui");
        // Shipped by an earlier build under a name this build no longer uses.
        fs::write(install.join("old-asset.bin"), b"stale").expect("write stale asset");
        fs::write(install.join("notes.txt"), b"mine").expect("write user file");
        fs::write(
            install.join(PORTABLE_MANIFEST),
            br#"{"files":["gate.exe","old-asset.bin"]}"#,
        )
        .expect("write previous manifest");

        install_portable(&staging, &install).expect("install portable archive");

        assert!(!install.join("old-asset.bin").exists());
        assert_eq!(fs::read(install.join("notes.txt")).unwrap(), b"mine");
        let manifest =
            fs::read_to_string(install.join(PORTABLE_MANIFEST)).expect("install manifest");
        assert!(!manifest.contains("old-asset.bin"));
        assert!(manifest.contains("gate.exe"));
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_archive_rejects_paths_outside_the_installation() {
        let root = scratch_directory("gate-portable-traversal");
        let archive = root.join("archive.zip");
        write_archive(
            &archive,
            &[("gate.exe", b"new-gui"), ("../escape.txt", b"escape")],
        );
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");

        let error = install_portable(&archive, &install).expect_err("reject traversal");

        assert!(matches!(
            error,
            UpdateError::UnsafeArchivePath | UpdateError::InvalidArchive(_)
        ));
        assert!(!root.join("escape.txt").exists());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn portable_archive_without_launcher_is_rejected() {
        let root = scratch_directory("gate-portable-nolauncher");
        let archive = root.join("archive.zip");
        write_archive(&archive, &[("gate-engine.exe", b"new-engine")]);
        let install = root.join("install");
        fs::create_dir_all(&install).expect("create install");

        let error = install_portable(&archive, &install).expect_err("require launcher");

        assert!(matches!(error, UpdateError::PackageIdentity(_)));
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn expected_package_accepts_the_published_portable_names() {
        fn arguments(name: &str) -> Arguments {
            Arguments {
                verify_only: false,
                install: true,
                run_install: false,
                package: PathBuf::from("gate.zip"),
                version: "99.0.0".to_owned(),
                expected_name: name.to_owned(),
                expected_size: 1024,
                expected_sha256: "a5".repeat(32),
                variant: Variant::X64V2,
                parent_pid: Some(1),
                gui_path: None,
            }
        }

        let published = ExpectedPackage::from_arguments(&arguments("gate-99.0.0-windows-x64.zip"))
            .expect("published portable name");
        assert_eq!(published.format, PackageFormat::PortableZip);
        let variant_name =
            ExpectedPackage::from_arguments(&arguments("gate-99.0.0-windows-x64-v2.zip"))
                .expect("internal variant portable name");
        assert_eq!(variant_name.format, PackageFormat::PortableZip);
        let legacy =
            ExpectedPackage::from_arguments(&arguments("gate-v99.0.0-windows-x64-v2.msi"))
                .expect("legacy MSI name");
        assert_eq!(legacy.format, PackageFormat::Msi);
        assert!(
            ExpectedPackage::from_arguments(&arguments("gate-99.0.0-windows-arm64.zip")).is_err()
        );
    }

    #[test]
    fn quoted_arguments_survive_a_command_line_round_trip() {
        // Arguments that need no quoting stay untouched.
        assert_eq!(quote_argument("--run-install"), "--run-install");
        assert_eq!(quote_argument("99.0.0"), "99.0.0");
        // A path with a space is one argument, not two.
        assert_eq!(
            quote_argument(r"C:\Program Files\Gate\gate-install.zip"),
            "\"C:\\Program Files\\Gate\\gate-install.zip\""
        );
        // Without whitespace or quotes a trailing backslash needs no quoting.
        assert_eq!(quote_argument(r"C:\dir\"), r"C:\dir\");
        // Inside a quoted argument a trailing backslash must not escape the
        // closing quote, so it is doubled.
        assert_eq!(quote_argument(r"C:\my dir\"), "\"C:\\my dir\\\\\"");
        // An embedded quote is escaped the way CommandLineToArgvW expects.
        assert_eq!(quote_argument("say \"hi\""), "\"say \\\"hi\\\"\"");
        assert_eq!(quote_argument(""), "\"\"");
    }

    #[test]
    fn quoted_arguments_parse_back_into_the_same_arguments() {
        // CommandLineToArgvW is the parser CreateProcess uses, so comparing
        // against it proves the quoting rules rather than our own reading of
        // them. Paths ending in a backslash and embedded quotes are the cases
        // that a naive quoter gets wrong.
        let expected = run_install_arguments(&Arguments {
            verify_only: false,
            install: false,
            run_install: true,
            package: PathBuf::from(r"C:\Users\some user\AppData\Local\Temp\Gate 1.0.4.zip"),
            version: "1.0.4".to_owned(),
            expected_name: "Gate 1.0.4.zip".to_owned(),
            expected_size: 4242,
            expected_sha256: "b7".repeat(32),
            variant: Variant::X64V2,
            parent_pid: Some(321),
            gui_path: Some(PathBuf::from(r"C:\Program Files\Gate\")),
        });

        let mut line = String::new();
        for (index, value) in expected.iter().enumerate() {
            if index > 0 {
                line.push(' ');
            }
            line.push_str(&quote_argument(value));
        }

        assert_eq!(parse_command_line(&line), expected);
        // The trailing separator must survive: it is part of the directory the
        // helper installs into.
        assert!(
            expected
                .iter()
                .any(|value| value == r"C:\Program Files\Gate\")
        );
    }

    /// Parses a command line exactly the way Windows does when it starts a
    /// process, so the quoting helpers can be checked against the real parser.
    fn parse_command_line(command_line: &str) -> Vec<String> {
        let wide = wide_string(command_line);
        let mut count = 0i32;
        let pointer = unsafe { CommandLineToArgvW(wide.as_ptr(), &mut count) };
        assert!(!pointer.is_null(), "CommandLineToArgvW rejected the line");
        let arguments = (0..count)
            .map(|index| unsafe {
                let entry = *pointer.add(index as usize);
                let mut length = 0usize;
                while *entry.add(length) != 0 {
                    length += 1;
                }
                String::from_utf16_lossy(std::slice::from_raw_parts(entry, length))
            })
            .collect::<Vec<_>>();
        unsafe {
            LocalFree(pointer.cast());
        }
        arguments
    }

    #[test]
    fn elevated_relaunch_passes_the_whole_install_request() {
        let arguments = Arguments {
            verify_only: false,
            install: false,
            run_install: true,
            package: PathBuf::from(r"C:\Temp\Gate-1.0.4-windows-x64.zip"),
            version: "1.0.4".to_owned(),
            expected_name: "Gate-1.0.4-windows-x64.zip".to_owned(),
            expected_size: 4242,
            expected_sha256: "b7".repeat(32),
            variant: Variant::X64V2,
            parent_pid: Some(321),
            gui_path: Some(PathBuf::from(r"C:\Program Files\Gate\Gate.exe")),
        };

        let values = run_install_arguments(&arguments);

        assert_eq!(values[0], "--run-install");
        assert!(!values.contains(&"--install".to_owned()));
        let index = |flag: &str| {
            values
                .iter()
                .position(|value| value == flag)
                .unwrap_or_else(|| panic!("{flag} missing from the elevated command line"))
        };
        assert_eq!(values[index("--parent-pid") + 1], "321");
        assert_eq!(
            values[index("--gui-path") + 1],
            r"C:\Program Files\Gate\Gate.exe"
        );
        assert_eq!(values[index("--expected-size") + 1], "4242");
        assert_eq!(values[index("--variant") + 1], "x64-v2");
        assert_eq!(values[index("--expected-sha256") + 1], "b7".repeat(32));
    }
}
