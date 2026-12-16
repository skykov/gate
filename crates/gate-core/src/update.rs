//! Release update discovery.
//!
//! Discovery is deliberately separate from download and installation. Two
//! sources are understood: the self-hosted `latest.json` manifest served from
//! the project update endpoint holds the authoritative version, artifact name,
//! size and SHA-256 digest. The GitHub release path is retained for tests and
//! for installations that still point at the upstream release feed.

use std::net::SocketAddr;
use std::sync::Arc;
use std::time::Duration;

use futures::StreamExt;
use reqwest::{
    Client, ClientBuilder, StatusCode,
    dns::{Addrs, Name, Resolve, Resolving},
    header::{ACCEPT, HeaderMap, HeaderValue, USER_AGENT},
    redirect::Policy,
};
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[allow(dead_code)]
const RELEASES_ENDPOINT: &str = "https://api.github.com/repos/skykov/gate-dist/releases/latest";
const RELEASE_URL_PREFIX: &str = "https://github.com/skykov/gate-dist/releases/";
const RELEASE_DOWNLOAD_PREFIX: &str = "https://github.com/skykov/gate-dist/releases/download/";
/// Self-hosted manifest. Served by the distribution host, which is reachable
/// without a browser session so the updater can poll it unattended.
const UPDATE_ENDPOINT: &str = "https://dl.903333.xyz/latest.json";
const UPDATE_NOTES_URL: &str = "https://dl.903333.xyz/notes/";
const UPDATE_HOST: &str = "dl.903333.xyz";
/// The same manifest, published as a release asset on the public mirror. The
/// `latest` alias resolves to the newest release, so the fallback tracks the
/// self-hosted file without anyone re-uploading it by hand.
const GITHUB_MANIFEST_ENDPOINT: &str =
    "https://github.com/skykov/gate-dist/releases/latest/download/latest.json";
const GITHUB_RELEASES_URL: &str = "https://github.com/skykov/gate-dist/releases/tag/";
const MAX_RELEASE_RESPONSE_BYTES: u64 = 512 * 1024;
const MAX_RELEASE_MANIFEST_BYTES: u64 = 64 * 1024;
const MAX_UPDATE_PACKAGE_BYTES: u64 = 512 * 1024 * 1024;
const RELEASE_MANIFEST_NAME: &str = "release-manifest.json";
/// One attempt has to answer inside this budget: a stalled TLS handshake is a
/// miss, not a reason to wait for the next attempt to start.
const UPDATE_CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
const UPDATE_REQUEST_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct UpdateInfo {
    pub available: bool,
    pub version: String,
    pub release_url: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub package: Option<UpdatePackage>,
}

impl UpdateInfo {
    pub fn current() -> Self {
        Self {
            available: false,
            version: String::new(),
            release_url: String::new(),
            package: None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct UpdatePackage {
    pub name: String,
    pub download_url: String,
    pub size: u64,
    pub sha256: String,
    pub platform: String,
    pub variant: String,
    #[serde(default)]
    pub install_format: String,
    #[serde(default)]
    pub signature_manifest: Vec<u8>,
    #[serde(default)]
    pub signature: Vec<u8>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct UpdateTarget {
    platform: &'static str,
    variant: &'static str,
    extension: &'static str,
}

#[cfg(target_os = "linux")]
fn current_update_target() -> Option<UpdateTarget> {
    let variant = crate::linux_release::host_architecture().ok()?;
    let extension = if std::env::var_os("APPIMAGE").is_some() {
        "AppImage"
    } else {
        let record = crate::linux_release::read_install_record().ok()??;
        if record.architecture != variant {
            return None;
        }
        match record.format.as_str() {
            "deb" => "deb",
            "rpm" => "rpm",
            _ => return None,
        }
    };
    Some(UpdateTarget {
        platform: "linux",
        variant,
        extension,
    })
}

#[cfg(not(target_os = "linux"))]
fn current_update_target() -> Option<UpdateTarget> {
    if cfg!(all(target_os = "windows", target_arch = "x86_64")) {
        return Some(UpdateTarget {
            platform: "windows",
            variant: "x64-v2",
            extension: "zip",
        });
    }
    if cfg!(all(target_os = "windows", target_arch = "aarch64")) {
        return Some(UpdateTarget {
            platform: "windows",
            variant: "arm64",
            extension: "zip",
        });
    }
    if cfg!(all(target_os = "android", target_arch = "aarch64")) {
        return Some(UpdateTarget {
            platform: "android",
            variant: "arm64-v8a",
            extension: "apk",
        });
    }
    if cfg!(all(target_os = "android", target_arch = "x86_64")) {
        return Some(UpdateTarget {
            platform: "android",
            variant: "x86_64",
            extension: "apk",
        });
    }
    if cfg!(all(target_os = "android", target_arch = "arm")) {
        return Some(UpdateTarget {
            platform: "android",
            variant: "armeabi-v7a",
            extension: "apk",
        });
    }
    None
}

#[derive(Debug, Clone)]
pub struct UpdateChecker {
    client: Client,
    proxy_client: Client,
    endpoint: String,
}

/// Resolves a host, asking for its IPv4 addresses first.
///
/// The distribution host sits behind an edge that completes the IPv6 TCP
/// handshake but stalls TLS on some residential networks. The connector's
/// Happy Eyeballs race (300 ms) hands the socket to IPv6 whenever that
/// connect wins, so the check times out on a host that answers over IPv4.
/// IPv6-only hosts still resolve normally when no IPv4 address exists.
struct Ipv4FirstResolver;

impl Resolve for Ipv4FirstResolver {
    fn resolve(&self, name: Name) -> Resolving {
        let host = name.as_str().to_owned();
        Box::pin(async move {
            let addrs: Vec<SocketAddr> =
                tokio::net::lookup_host((host.as_str(), 0)).await?.collect();
            let ipv4: Vec<SocketAddr> = addrs
                .iter()
                .copied()
                .filter(SocketAddr::is_ipv4)
                .collect();
            let chosen = if ipv4.is_empty() { addrs } else { ipv4 };
            Ok(Box::new(chosen.into_iter()) as Addrs)
        })
    }
}

impl UpdateChecker {
    pub fn new() -> Result<Self, UpdateError> {
        let mut headers = HeaderMap::new();
        headers.insert(
            USER_AGENT,
            HeaderValue::from_static(concat!("Gate/", env!("CARGO_PKG_VERSION"), " update-check")),
        );
        headers.insert(ACCEPT, HeaderValue::from_static("application/json"));
        // The manifest is fetched straight from the distribution host first.
        // An ambient HTTPS_PROXY/HTTP_PROXY variable (left behind by another
        // tool, or pointing at a port nothing listens on) must not turn a
        // reachable update endpoint into a network error. The VPN Gate
        // directory client makes the same choice.
        let client = update_client_builder(headers.clone())
            .no_proxy()
            .dns_resolver(Arc::new(Ipv4FirstResolver))
            .build()?;
        // When the direct path stalls, the proxy the machine already routes
        // through (an HTTPS_PROXY or the Windows system proxy) may still reach
        // the host. This second client is the same checker without `.no_proxy()`.
        let proxy_client = update_client_builder(headers).build()?;
        Ok(Self {
            client,
            proxy_client,
            endpoint: UPDATE_ENDPOINT.to_owned(),
        })
    }

    #[cfg(test)]
    fn with_endpoint(endpoint: String) -> Result<Self, UpdateError> {
        let mut checker = Self::new()?;
        checker.endpoint = endpoint;
        Ok(checker)
    }

    pub async fn check(&self, current_version: &str) -> Result<UpdateInfo, UpdateError> {
        let current = parse_version(current_version)?;
        if is_self_hosted(&self.endpoint) || is_manifest_asset(&self.endpoint) {
            return self.check_manifest(current).await;
        }
        let bytes = fetch_bounded(&self.client, &self.endpoint, MAX_RELEASE_RESPONSE_BYTES).await?;
        // Fetch one official release: historical notes and assets must not grow
        // this response past the bounded reader's limit as releases accumulate.
        let release: GitHubRelease = serde_json::from_slice(&bytes)?;
        let version = validate_stable_release(&release)?;
        if version <= current {
            return Ok(UpdateInfo::current());
        }
        let package = if let Some(target) = current_update_target() {
            resolve_release_package(&self.client, &release, target)
                .await
                .ok()
        } else {
            None
        };
        Ok(UpdateInfo {
            available: true,
            version: release.tag_name,
            release_url: release.html_url,
            package,
        })
    }

    /// Reads the release manifest and resolves the artifact for this build.
    ///
    /// The manifest is the only authority: an artifact is offered solely when a
    /// `platform`/`variant` entry matches this build and its URL, size and
    /// SHA-256 digest all pass `package_from_self_hosted`.
    ///
    /// The configured endpoint is read once with no mirror behind it, so a
    /// failed check reports the distribution host's own error.
    async fn check_manifest(
        &self,
        current: ComparableVersion,
    ) -> Result<UpdateInfo, UpdateError> {
        // The direct client is tried first (twice, see `fetch_manifest`). A
        // machine whose route to the host is blocked or flapping can still
        // reach it through the proxy it already exports, so one more attempt
        // goes through `proxy_client` before the direct error is reported.
        let bytes = match fetch_manifest(&self.client, &self.endpoint).await {
            Ok(bytes) => bytes,
            Err(direct) => match fetch_bounded(
                &self.proxy_client,
                &self.endpoint,
                MAX_RELEASE_MANIFEST_BYTES,
            )
            .await
            {
                Ok(bytes) => bytes,
                Err(_) => return Err(direct),
            },
        };
        let manifest: ServerManifest = serde_json::from_slice(&bytes)?;
        let version = parse_version(&manifest.version)?;
        if version <= current {
            return Ok(UpdateInfo::current());
        }
        let release_url = if manifest.notes_url.trim().is_empty() {
            default_notes_url(&self.endpoint, &manifest.version)
        } else {
            manifest.notes_url.clone()
        };
        let package = current_update_target().and_then(|target| {
            manifest
                .artifacts
                .iter()
                .find(|artifact| {
                    artifact.platform == target.platform && artifact.variant == target.variant
                })
                .and_then(|artifact| package_from_self_hosted(target, artifact).ok())
        });
        Ok(UpdateInfo {
            available: true,
            version: manifest.version,
            release_url,
            package,
        })
    }
}

/// The parts every update client shares: headers, the per-attempt timeouts
/// and the redirect policy that only follows approved update hosts.
fn update_client_builder(headers: HeaderMap) -> ClientBuilder {
    Client::builder()
        .default_headers(headers)
        .connect_timeout(UPDATE_CONNECT_TIMEOUT)
        .timeout(UPDATE_REQUEST_TIMEOUT)
        .redirect(Policy::custom(|attempt| {
            if attempt.previous().len() >= 5 {
                return attempt.error("the update request exceeded the redirect limit");
            }
            if approved_update_url(attempt.url()) {
                attempt.follow()
            } else {
                attempt.error("the update request redirected outside the approved update hosts")
            }
        }))
}

fn approved_update_url(url: &reqwest::Url) -> bool {
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return false;
    }
    let Some(host) = url.host_str() else {
        return false;
    };
    let host = host.to_ascii_lowercase();
    if host == UPDATE_HOST {
        return true;
    }
    matches!(
        host.as_str(),
        "api.github.com"
            | "github.com"
            | "release-assets.githubusercontent.com"
            | "objects.githubusercontent.com"
    ) || host.ends_with(".githubusercontent.com")
}

/// True when the checker points at the self-hosted manifest endpoint.
fn is_self_hosted(endpoint: &str) -> bool {
    reqwest::Url::parse(endpoint)
        .ok()
        .and_then(|url| {
            url.host_str()
                .map(|host| host.eq_ignore_ascii_case(UPDATE_HOST))
        })
        .unwrap_or(false)
}

/// True when the endpoint is the manifest published as a release asset.
fn is_manifest_asset(endpoint: &str) -> bool {
    endpoint.starts_with(GITHUB_MANIFEST_ENDPOINT)
}

/// Reads the manifest from the configured endpoint.
///
/// The distribution host is the only source of updates: a second host would
/// cost the user the sum of both timeouts whenever either one is unreachable,
/// and a mirror that lags behind the checklist can hand out an older build.
/// The same host is asked once more when the connection itself fails: an edge
/// that drops a TLS handshake answers the next attempt, and the manifest is a
/// tiny read-only document.
async fn fetch_manifest(client: &Client, endpoint: &str) -> Result<Vec<u8>, UpdateError> {
    match fetch_bounded(client, endpoint, MAX_RELEASE_MANIFEST_BYTES).await {
        Ok(bytes) => Ok(bytes),
        Err(UpdateError::Request(error))
            if error.is_connect() || error.is_timeout() || error.is_body() =>
        {
            fetch_bounded(client, endpoint, MAX_RELEASE_MANIFEST_BYTES).await
        }
        Err(error) => Err(error),
    }
}

/// Release notes link for a manifest that carries none of its own.
fn default_notes_url(endpoint: &str, version: &str) -> String {
    if is_self_hosted(endpoint) {
        return format!("{UPDATE_NOTES_URL}{version}");
    }
    // GitHub tags are `v1.0.15` while the manifest version is `1.0.15`.
    let tag = if version.starts_with('v') {
        version.to_owned()
    } else {
        format!("v{version}")
    };
    format!("{GITHUB_RELEASES_URL}{tag}")
}

async fn fetch_bounded(client: &Client, url: &str, maximum: u64) -> Result<Vec<u8>, UpdateError> {
    let response = client.get(url).send().await?;
    if response.status() == StatusCode::TOO_MANY_REQUESTS
        || (response.status() == StatusCode::FORBIDDEN
            && (response
                .headers()
                .get("x-ratelimit-remaining")
                .is_some_and(|value| value == "0")
                || response.headers().contains_key("retry-after")))
    {
        return Err(UpdateError::RateLimited);
    }
    if response.status() != StatusCode::OK {
        return Err(UpdateError::HttpStatus(response.status()));
    }
    let content_length = response.content_length();
    if content_length.unwrap_or_default() > maximum {
        return Err(UpdateError::ResponseTooLarge);
    }
    let capacity = usize::try_from(content_length.unwrap_or_default().min(maximum))
        .map_err(|_| UpdateError::ResponseTooLarge)?;
    let mut bytes = Vec::with_capacity(capacity);
    let mut stream = response.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let chunk = chunk?;
        let remaining = maximum.saturating_sub(bytes.len() as u64);
        if chunk.len() as u64 > remaining {
            return Err(UpdateError::ResponseTooLarge);
        }
        bytes.extend_from_slice(&chunk);
    }
    Ok(bytes)
}

#[derive(Debug, Deserialize)]
struct GitHubRelease {
    tag_name: String,
    html_url: String,
    draft: bool,
    #[serde(default)]
    prerelease: bool,
    #[serde(default)]
    assets: Vec<GitHubAsset>,
}

#[derive(Debug, Clone, Deserialize)]
struct GitHubAsset {
    name: String,
    browser_download_url: String,
    size: u64,
    #[serde(default)]
    digest: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ReleaseManifest {
    schema_version: u32,
    tag: String,
    artifacts: Vec<ManifestArtifact>,
}

#[derive(Debug, Deserialize)]
struct ManifestArtifact {
    name: String,
    platform: String,
    variant: String,
    sha256: String,
    size: u64,
}

/// Self-hosted update manifest served from `UPDATE_ENDPOINT`.
#[derive(Debug, Deserialize)]
struct ServerManifest {
    version: String,
    #[serde(default)]
    notes_url: String,
    #[serde(default)]
    artifacts: Vec<ServerArtifact>,
}

#[derive(Debug, Clone, Deserialize)]
struct ServerArtifact {
    platform: String,
    variant: String,
    name: String,
    url: String,
    size: u64,
    sha256: String,
}

fn validate_stable_release(release: &GitHubRelease) -> Result<ComparableVersion, UpdateError> {
    let version = parse_version(&release.tag_name)?;
    if release.draft
        || release.prerelease
        || !version.prerelease.is_empty()
        || release.html_url != format!("{RELEASE_URL_PREFIX}tag/{}", release.tag_name)
    {
        return Err(UpdateError::InvalidRelease);
    }
    Ok(version)
}

async fn resolve_release_package(
    client: &Client,
    release: &GitHubRelease,
    target: UpdateTarget,
) -> Result<UpdatePackage, UpdateError> {
    let expected_name = format!(
        "gate-{}-{}-{}.{}",
        release.tag_name, target.platform, target.variant, target.extension
    );
    let package_asset = unique_asset(&release.assets, &expected_name)?;
    validate_asset(package_asset, &release.tag_name, &expected_name)?;
    if package_asset.size == 0 || package_asset.size > MAX_UPDATE_PACKAGE_BYTES {
        return Err(UpdateError::InvalidManifest(
            "the selected update package has an invalid size".to_owned(),
        ));
    }

    if target.platform == "linux" {
        return resolve_linux_package(client, release, target, package_asset).await;
    }

    let manifest_asset = unique_asset(&release.assets, RELEASE_MANIFEST_NAME)?;
    validate_asset(manifest_asset, &release.tag_name, RELEASE_MANIFEST_NAME)?;
    if manifest_asset.size == 0 || manifest_asset.size > MAX_RELEASE_MANIFEST_BYTES {
        return Err(UpdateError::InvalidManifest(
            "the release manifest has an invalid size".to_owned(),
        ));
    }
    let manifest_bytes = fetch_bounded(
        client,
        &manifest_asset.browser_download_url,
        MAX_RELEASE_MANIFEST_BYTES,
    )
    .await?;
    if manifest_bytes.len() as u64 != manifest_asset.size {
        return Err(UpdateError::InvalidManifest(
            "the release manifest size did not match GitHub metadata".to_owned(),
        ));
    }
    if let Some(digest) = &manifest_asset.digest {
        validate_github_digest(digest, &sha256_hex(&manifest_bytes))?;
    }
    let manifest: ReleaseManifest = serde_json::from_slice(&manifest_bytes)?;
    if manifest.schema_version != 1 || manifest.tag != release.tag_name {
        return Err(UpdateError::InvalidManifest(
            "the release manifest schema or tag did not match the release".to_owned(),
        ));
    }
    package_from_manifest(target, &expected_name, package_asset, &manifest)
}

fn package_from_manifest(
    target: UpdateTarget,
    expected_name: &str,
    package_asset: &GitHubAsset,
    manifest: &ReleaseManifest,
) -> Result<UpdatePackage, UpdateError> {
    let matches = manifest
        .artifacts
        .iter()
        .filter(|artifact| artifact.name == expected_name)
        .collect::<Vec<_>>();
    let [artifact] = matches.as_slice() else {
        return Err(UpdateError::InvalidManifest(
            "the release manifest did not contain one selected package".to_owned(),
        ));
    };
    if artifact.platform != target.platform
        || artifact.variant != target.variant
        || artifact.size != package_asset.size
        || artifact.size == 0
        || artifact.size > MAX_UPDATE_PACKAGE_BYTES
        || !valid_sha256(&artifact.sha256)
    {
        return Err(UpdateError::InvalidManifest(
            "the selected package metadata did not match the release manifest".to_owned(),
        ));
    }
    if let Some(digest) = &package_asset.digest {
        validate_github_digest(digest, &artifact.sha256)?;
    }
    Ok(UpdatePackage {
        name: expected_name.to_owned(),
        download_url: package_asset.browser_download_url.clone(),
        size: artifact.size,
        sha256: artifact.sha256.to_ascii_lowercase(),
        platform: target.platform.to_owned(),
        variant: target.variant.to_owned(),
        install_format: String::new(),
        signature_manifest: Vec::new(),
        signature: Vec::new(),
    })
}

/// Validates one self-hosted artifact and turns it into an [`UpdatePackage`].
///
/// Rejecting here is the only defence between the updater and an arbitrary
/// download: the URL must stay on the update host, the digest must be a
/// well-formed SHA-256 and the declared size must be plausible.
fn package_from_self_hosted(
    target: UpdateTarget,
    artifact: &ServerArtifact,
) -> Result<UpdatePackage, UpdateError> {
    if artifact.name.is_empty() || artifact.name.len() > 200 || artifact.name.contains(['/', '\\'])
    {
        return Err(UpdateError::InvalidManifest(
            "the artifact name is not a bare file name".to_owned(),
        ));
    }
    // An artifact the updater cannot install must not become a download: the
    // desktop build ships as a portable archive while Windows installs only an
    // MSI, so publishing the archive has to leave `package` empty and send the
    // user to the release page instead of a download that always fails.
    let expected_suffix = format!(".{}", target.extension);
    if !artifact.name.ends_with(&expected_suffix) {
        return Err(UpdateError::InvalidManifest(
            "the artifact is not installable on this update target".to_owned(),
        ));
    }
    let url = reqwest::Url::parse(&artifact.url).map_err(|_| {
        UpdateError::InvalidManifest("the artifact download url is malformed".to_owned())
    })?;
    if !approved_update_url(&url) {
        return Err(UpdateError::InvalidManifest(
            "the artifact download url is outside the approved update host".to_owned(),
        ));
    }
    if !valid_sha256(&artifact.sha256) {
        return Err(UpdateError::InvalidManifest(
            "the artifact sha256 is malformed".to_owned(),
        ));
    }
    if artifact.size == 0 || artifact.size > MAX_UPDATE_PACKAGE_BYTES {
        return Err(UpdateError::InvalidManifest(
            "the artifact size is outside the accepted range".to_owned(),
        ));
    }
    Ok(UpdatePackage {
        name: artifact.name.clone(),
        download_url: artifact.url.clone(),
        size: artifact.size,
        sha256: artifact.sha256.to_ascii_lowercase(),
        platform: target.platform.to_owned(),
        variant: target.variant.to_owned(),
        install_format: target.extension.to_owned(),
        signature_manifest: Vec::new(),
        signature: Vec::new(),
    })
}

async fn resolve_linux_package(
    client: &Client,
    release: &GitHubRelease,
    target: UpdateTarget,
    package_asset: &GitHubAsset,
) -> Result<UpdatePackage, UpdateError> {
    let manifest_name = format!(
        "gate-{}-linux-{}.manifest.json",
        release.tag_name, target.variant
    );
    let signature_name = format!("{manifest_name}.sig");
    let manifest_asset = unique_asset(&release.assets, &manifest_name)?;
    let signature_asset = unique_asset(&release.assets, &signature_name)?;
    validate_asset(manifest_asset, &release.tag_name, &manifest_name)?;
    validate_asset(signature_asset, &release.tag_name, &signature_name)?;
    if manifest_asset.size == 0
        || manifest_asset.size > MAX_RELEASE_MANIFEST_BYTES
        || signature_asset.size != 64
    {
        return Err(UpdateError::InvalidManifest(
            "invalid Linux signature metadata".into(),
        ));
    }
    let bytes = fetch_bounded(
        client,
        &manifest_asset.browser_download_url,
        MAX_RELEASE_MANIFEST_BYTES,
    )
    .await?;
    let signature = fetch_bounded(client, &signature_asset.browser_download_url, 64).await?;
    if bytes.len() as u64 != manifest_asset.size {
        return Err(UpdateError::InvalidManifest(
            "Linux manifest length mismatch".into(),
        ));
    }
    let manifest = crate::linux_release::verify_manifest(
        &bytes,
        &signature,
        "packages",
        target.variant,
        env!("CARGO_PKG_VERSION"),
    )
    .map_err(|error| UpdateError::InvalidManifest(error.to_string()))?;
    if format!("v{}", manifest.version) != release.tag_name {
        return Err(UpdateError::InvalidManifest(
            "Linux signed version mismatch".into(),
        ));
    }
    let entry = manifest
        .entry(&package_asset.name)
        .map_err(|error| UpdateError::InvalidManifest(error.to_string()))?;
    if entry.size != package_asset.size {
        return Err(UpdateError::InvalidManifest(
            "Linux package length mismatch".into(),
        ));
    }
    if let Some(digest) = &package_asset.digest {
        validate_github_digest(digest, &entry.sha256)?;
    }
    Ok(UpdatePackage {
        name: entry.name.clone(),
        download_url: package_asset.browser_download_url.clone(),
        size: entry.size,
        sha256: entry.sha256.clone(),
        platform: "linux".into(),
        variant: target.variant.into(),
        install_format: target.extension.into(),
        signature_manifest: bytes,
        signature,
    })
}

fn unique_asset<'a>(assets: &'a [GitHubAsset], name: &str) -> Result<&'a GitHubAsset, UpdateError> {
    let matches = assets
        .iter()
        .filter(|asset| asset.name == name)
        .collect::<Vec<_>>();
    let [asset] = matches.as_slice() else {
        return Err(UpdateError::InvalidManifest(format!(
            "the release did not contain one {name} asset"
        )));
    };
    Ok(asset)
}

fn validate_asset(asset: &GitHubAsset, tag: &str, name: &str) -> Result<(), UpdateError> {
    let expected_url = format!("{RELEASE_DOWNLOAD_PREFIX}{tag}/{name}");
    if asset.browser_download_url != expected_url {
        return Err(UpdateError::InvalidManifest(format!(
            "the {name} download URL was not the expected repository release URL"
        )));
    }
    Ok(())
}

fn validate_github_digest(value: &str, expected: &str) -> Result<(), UpdateError> {
    if value != format!("sha256:{}", expected.to_ascii_lowercase()) {
        return Err(UpdateError::InvalidManifest(
            "GitHub's asset digest did not match the release manifest".to_owned(),
        ));
    }
    Ok(())
}

fn valid_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn sha256_hex(bytes: &[u8]) -> String {
    use sha2::{Digest, Sha256};

    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn parse_version(value: &str) -> Result<ComparableVersion, UpdateError> {
    ComparableVersion::parse(value).ok_or_else(|| UpdateError::InvalidVersion(value.to_owned()))
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ComparableVersion {
    major: u64,
    minor: u64,
    patch: u64,
    prerelease: Vec<PrereleaseIdentifier>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum PrereleaseIdentifier {
    Numeric(u64),
    Text(String),
}

impl ComparableVersion {
    fn parse(value: &str) -> Option<Self> {
        let value = value.trim().strip_prefix('v').unwrap_or(value.trim());
        let without_build = value.split_once('+').map_or(value, |(version, _)| version);
        let (core, prerelease) = without_build
            .split_once('-')
            .map_or((without_build, ""), |(core, prerelease)| (core, prerelease));
        let mut core = core.split('.');
        let major = parse_core_number(core.next()?)?;
        let minor = parse_core_number(core.next()?)?;
        let patch = parse_core_number(core.next()?)?;
        if core.next().is_some() {
            return None;
        }
        let prerelease = if prerelease.is_empty() {
            Vec::new()
        } else {
            prerelease
                .split('.')
                .map(|identifier| {
                    if identifier.is_empty()
                        || !identifier
                            .chars()
                            .all(|character| character.is_ascii_alphanumeric() || character == '-')
                    {
                        return None;
                    }
                    if identifier
                        .chars()
                        .all(|character| character.is_ascii_digit())
                    {
                        if identifier.len() > 1 && identifier.starts_with('0') {
                            return None;
                        }
                        Some(PrereleaseIdentifier::Numeric(identifier.parse().ok()?))
                    } else {
                        Some(PrereleaseIdentifier::Text(identifier.to_owned()))
                    }
                })
                .collect::<Option<Vec<_>>>()?
        };
        Some(Self {
            major,
            minor,
            patch,
            prerelease,
        })
    }
}

fn parse_core_number(value: &str) -> Option<u64> {
    if value.is_empty()
        || !value.chars().all(|character| character.is_ascii_digit())
        || (value.len() > 1 && value.starts_with('0'))
    {
        return None;
    }
    value.parse().ok()
}

impl PartialOrd for ComparableVersion {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for ComparableVersion {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.major
            .cmp(&other.major)
            .then_with(|| self.minor.cmp(&other.minor))
            .then_with(|| self.patch.cmp(&other.patch))
            .then_with(
                || match (self.prerelease.is_empty(), other.prerelease.is_empty()) {
                    (true, true) | (false, false) => {
                        compare_prerelease(&self.prerelease, &other.prerelease)
                    }
                    (true, false) => std::cmp::Ordering::Greater,
                    (false, true) => std::cmp::Ordering::Less,
                },
            )
    }
}

fn compare_prerelease(
    left: &[PrereleaseIdentifier],
    right: &[PrereleaseIdentifier],
) -> std::cmp::Ordering {
    for (left, right) in left.iter().zip(right) {
        let ordering = match (left, right) {
            (PrereleaseIdentifier::Numeric(left), PrereleaseIdentifier::Numeric(right)) => {
                left.cmp(right)
            }
            (PrereleaseIdentifier::Numeric(_), PrereleaseIdentifier::Text(_)) => {
                std::cmp::Ordering::Less
            }
            (PrereleaseIdentifier::Text(_), PrereleaseIdentifier::Numeric(_)) => {
                std::cmp::Ordering::Greater
            }
            (PrereleaseIdentifier::Text(left), PrereleaseIdentifier::Text(right)) => {
                left.cmp(right)
            }
        };
        if ordering != std::cmp::Ordering::Equal {
            return ordering;
        }
    }
    left.len().cmp(&right.len())
}

#[derive(Debug, Error)]
pub enum UpdateError {
    #[error("could not initialize or contact the GitHub update endpoint: {0}")]
    Request(#[from] reqwest::Error),
    #[error("the GitHub update endpoint returned HTTP {0}")]
    HttpStatus(StatusCode),
    #[error("the GitHub update endpoint rate limit was reached")]
    RateLimited,
    #[error("the GitHub update response exceeded 512 KiB")]
    ResponseTooLarge,
    #[error("the GitHub update response was invalid JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("the GitHub release manifest was invalid: {0}")]
    InvalidManifest(String),
    #[error("an application or release version was not valid SemVer: {0}")]
    InvalidVersion(String),
    #[error("the GitHub update endpoint did not return an official stable release")]
    InvalidRelease,
}

impl UpdateError {
    /// Fixed, non-sensitive codes shared by desktop IPC and Android JNI.
    pub fn code(&self) -> &'static str {
        match self {
            Self::Request(_) => "UPDATE_CHECK_NETWORK",
            Self::RateLimited => "UPDATE_CHECK_RATE_LIMITED",
            Self::HttpStatus(_) => "UPDATE_CHECK_UNAVAILABLE",
            Self::ResponseTooLarge => "UPDATE_CHECK_RESPONSE_TOO_LARGE",
            Self::Json(_)
            | Self::InvalidManifest(_)
            | Self::InvalidVersion(_)
            | Self::InvalidRelease => "UPDATE_CHECK_INVALID_RESPONSE",
        }
    }

    pub fn retryable(&self) -> bool {
        matches!(self, Self::Request(_) | Self::RateLimited)
            || matches!(self, Self::HttpStatus(status) if status.is_server_error())
    }
}

#[cfg(test)]
mod tests {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    use super::*;

    fn release_json(tag: &str) -> serde_json::Value {
        serde_json::json!({
            "tag_name": tag,
            "html_url": format!("{RELEASE_URL_PREFIX}tag/{tag}"),
            "draft": false,
            "prerelease": false,
            "assets": [],
        })
    }

    async fn check_response(
        status: &str,
        headers: &str,
        body: &str,
        current: &str,
    ) -> Result<UpdateInfo, UpdateError> {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let endpoint = format!("http://{}/releases/latest", listener.local_addr().unwrap());
        let response = format!(
            "HTTP/1.1 {status}\r\n{headers}Content-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let server = tokio::spawn(async move {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut request = [0_u8; 2048];
            let length = stream.read(&mut request).await.unwrap();
            assert!(
                String::from_utf8_lossy(&request[..length])
                    .starts_with("GET /releases/latest HTTP/1.1\r\n")
            );
            stream.write_all(response.as_bytes()).await.unwrap();
        });
        let result = UpdateChecker::with_endpoint(endpoint)
            .unwrap()
            .check(current)
            .await;
        server.await.unwrap();
        result
    }

    #[tokio::test]
    async fn latest_release_object_supports_updates_and_current_or_newer_installs() {
        assert!(RELEASES_ENDPOINT.ends_with("/releases/latest"));
        let body = release_json("v0.3.1").to_string();
        let update = check_response("200 OK", "", &body, "0.3.0").await.unwrap();
        assert!(update.available);
        assert_eq!(update.version, "v0.3.1");
        assert_eq!(
            update.release_url,
            format!("{RELEASE_URL_PREFIX}tag/v0.3.1")
        );
        // Discovery cannot manufacture a verified package from missing assets.
        assert!(update.package.is_none());
        for current in ["0.3.1", "0.3.2"] {
            assert_eq!(
                check_response("200 OK", "", &body, current).await.unwrap(),
                UpdateInfo::current()
            );
        }
        assert!(
            check_response("200 OK", "", &body, "0.3.1-beta.1")
                .await
                .unwrap()
                .available
        );
    }

    #[tokio::test]
    async fn rejects_drafts_prereleases_foreign_urls_and_malformed_latest_responses() {
        let mut invalid = Vec::new();
        for field in ["draft", "prerelease"] {
            let mut release = release_json("v0.3.1");
            release[field] = serde_json::json!(true);
            invalid.push(release);
        }
        invalid.push(release_json("v0.3.1-beta.1"));
        invalid.push(release_json("not-semver"));
        for url in [
            "https://attacker.invalid/release",
            "https://github.com/GeorgeXie2333/gate-app/releases/tag/v9.0.0",
        ] {
            let mut release = release_json("v0.3.1");
            release["html_url"] = serde_json::json!(url);
            invalid.push(release);
        }
        invalid.push(serde_json::json!([release_json("v0.3.1")]));
        invalid.push(serde_json::json!({}));
        for value in invalid {
            let error = check_response("200 OK", "", &value.to_string(), "0.3.0")
                .await
                .unwrap_err();
            assert_eq!(error.code(), "UPDATE_CHECK_INVALID_RESPONSE");
            assert!(!error.retryable());
        }
        assert!(matches!(
            check_response("200 OK", "", "not-json", "0.3.0").await,
            Err(UpdateError::Json(_))
        ));
    }

    #[tokio::test]
    async fn http_errors_preserve_rate_limit_and_unavailable_categories() {
        for (status, headers, code, retryable) in [
            (
                "429 Too Many Requests",
                "",
                "UPDATE_CHECK_RATE_LIMITED",
                true,
            ),
            (
                "403 Forbidden",
                "X-RateLimit-Remaining: 0\r\n",
                "UPDATE_CHECK_RATE_LIMITED",
                true,
            ),
            (
                "403 Forbidden",
                "Retry-After: 60\r\n",
                "UPDATE_CHECK_RATE_LIMITED",
                true,
            ),
            ("403 Forbidden", "", "UPDATE_CHECK_UNAVAILABLE", false),
            ("404 Not Found", "", "UPDATE_CHECK_UNAVAILABLE", false),
            (
                "503 Service Unavailable",
                "",
                "UPDATE_CHECK_UNAVAILABLE",
                true,
            ),
        ] {
            let error = check_response(status, headers, "{}", "0.3.0")
                .await
                .unwrap_err();
            assert_eq!(error.code(), code);
            assert_eq!(error.retryable(), retryable);
        }
        assert_eq!(
            UpdateError::ResponseTooLarge.code(),
            "UPDATE_CHECK_RESPONSE_TOO_LARGE"
        );
        assert!(!UpdateError::ResponseTooLarge.retryable());
        let request_error = Client::new().get("http://[").send().await.unwrap_err();
        assert_eq!(
            UpdateError::Request(request_error).code(),
            "UPDATE_CHECK_NETWORK"
        );
    }

    #[test]
    fn semver_prerelease_order_matches_the_release_contract() {
        let beta_1 = parse_version("v0.1.0-beta.1").unwrap();
        let beta_2 = parse_version("0.1.0-beta.2+build.9").unwrap();
        let stable = parse_version("0.1.0").unwrap();
        assert!(beta_1 < beta_2);
        assert!(beta_2 < stable);
        assert!(parse_version("0.01.0").is_err());
        assert!(parse_version("0.1").is_err());
    }

    #[test]
    fn package_manifest_must_match_size_digest_platform_and_variant() {
        let target = UpdateTarget {
            platform: "windows",
            variant: "x64-v2",
            extension: "msi",
        };
        let name = "gate-v0.2.2-windows-x64-v2.msi";
        let digest = "a5".repeat(32);
        let asset = GitHubAsset {
            name: name.to_owned(),
            browser_download_url: format!("{RELEASE_DOWNLOAD_PREFIX}v0.2.2/{name}"),
            size: 4096,
            digest: Some(format!("sha256:{digest}")),
        };
        let manifest = ReleaseManifest {
            schema_version: 1,
            tag: "v0.2.2".to_owned(),
            artifacts: vec![ManifestArtifact {
                name: name.to_owned(),
                platform: "windows".to_owned(),
                variant: "x64-v2".to_owned(),
                sha256: digest.clone(),
                size: 4096,
            }],
        };
        let package = package_from_manifest(target, name, &asset, &manifest).unwrap();
        assert_eq!(package.variant, "x64-v2");
        assert_eq!(package.sha256, digest);

        let mut wrong_size = manifest;
        wrong_size.artifacts[0].size = 4095;
        assert!(package_from_manifest(target, name, &asset, &wrong_size).is_err());
        wrong_size.artifacts[0].size = 4096;
        wrong_size.artifacts[0].variant = "arm64".to_owned();
        assert!(package_from_manifest(target, name, &asset, &wrong_size).is_err());
        wrong_size.artifacts[0].variant = target.variant.to_owned();
        wrong_size.artifacts[0].platform = "android".to_owned();
        assert!(package_from_manifest(target, name, &asset, &wrong_size).is_err());
        wrong_size.artifacts[0].platform = target.platform.to_owned();
        wrong_size.artifacts[0].sha256 = "b6".repeat(32);
        assert!(package_from_manifest(target, name, &asset, &wrong_size).is_err());
        wrong_size.artifacts[0].sha256 = "invalid".to_owned();
        assert!(package_from_manifest(target, name, &asset, &wrong_size).is_err());
    }

    #[test]
    fn appended_linux_metadata_preserves_windows_and_android_manifest_reads() {
        let manifest: ReleaseManifest = serde_json::from_value(serde_json::json!({
            "schema_version": 1,
            "tag": "v1.2.3",
            "signers": {"linux_ed25519_public_key": "a5".repeat(32)},
            "artifacts": [
                {"name": "gate-v1.2.3-linux-amd64.deb", "platform": "linux",
                 "variant": "amd64", "install_format": "deb", "size": 99,
                 "sha256": "b6".repeat(32)},
                {"name": "gate-v1.2.3-windows-x64-v2.msi", "platform": "windows",
                 "variant": "x64-v2", "size": 4096, "sha256": "a5".repeat(32)}
            ]
        }))
        .unwrap();
        let name = "gate-v1.2.3-windows-x64-v2.msi";
        let asset = GitHubAsset {
            name: name.into(),
            browser_download_url: format!("{RELEASE_DOWNLOAD_PREFIX}v1.2.3/{name}"),
            size: 4096,
            digest: Some(format!("sha256:{}", "a5".repeat(32))),
        };
        let target = UpdateTarget {
            platform: "windows",
            variant: "x64-v2",
            extension: "msi",
        };
        assert_eq!(manifest.schema_version, 1);
        assert_eq!(
            package_from_manifest(target, name, &asset, &manifest)
                .unwrap()
                .name,
            name
        );
    }

    #[test]
    fn self_hosted_archive_is_the_windows_install_package() {
        let target = UpdateTarget {
            platform: "windows",
            variant: "x64-v2",
            extension: "zip",
        };
        let archive = ServerArtifact {
            platform: "windows".to_owned(),
            variant: "x64-v2".to_owned(),
            name: "gate-1.0.2-windows-x64.zip".to_owned(),
            url: "https://dl.903333.xyz/files/gate-1.0.2-windows-x64.zip".to_owned(),
            size: 4096,
            sha256: "a5".repeat(32),
        };
        let package = package_from_self_hosted(target, &archive).unwrap();
        assert_eq!(package.name, archive.name);
        assert_eq!(package.install_format, "zip");
        // A channel file that Windows cannot install must stay undownloadable.
        let installer = ServerArtifact {
            name: "gate-1.0.2-windows-x64-v2.msi".to_owned(),
            url: "https://dl.903333.xyz/files/gate-1.0.2-windows-x64-v2.msi".to_owned(),
            ..archive
        };
        assert!(matches!(
            package_from_self_hosted(target, &installer),
            Err(UpdateError::InvalidManifest(_))
        ));
    }

    #[test]
    fn windows_update_selects_msi_when_bundle_assets_coexist() {
        let tag = concat!("v", env!("CARGO_PKG_VERSION"));
        let mut assets = Vec::new();
        let mut manifest = ReleaseManifest {
            schema_version: 1,
            tag: tag.to_owned(),
            artifacts: Vec::new(),
        };
        for variant in ["x64-v2", "arm64"] {
            for extension in ["exe", "msi"] {
                let name = format!("gate-{tag}-windows-{variant}.{extension}");
                let digest = if extension == "msi" { "a5" } else { "b6" }.repeat(32);
                assets.push(GitHubAsset {
                    name: name.clone(),
                    browser_download_url: format!("{RELEASE_DOWNLOAD_PREFIX}{tag}/{name}"),
                    size: 4096,
                    digest: Some(format!("sha256:{digest}")),
                });
                manifest.artifacts.push(ManifestArtifact {
                    name,
                    platform: "windows".to_owned(),
                    variant: variant.to_owned(),
                    sha256: digest,
                    size: 4096,
                });
            }
        }
        if let Some(target) = current_update_target()
            && target.platform == "windows"
        {
            assert_eq!(target.extension, "zip");
        }
        for variant in ["x64-v2", "arm64"] {
            let target = UpdateTarget {
                platform: "windows",
                variant,
                extension: "msi",
            };
            let name = format!("gate-{tag}-windows-{variant}.{}", target.extension);
            let asset = unique_asset(&assets, &name).unwrap();
            validate_asset(asset, tag, &name).unwrap();
            let package = package_from_manifest(target, &name, asset, &manifest).unwrap();
            assert_eq!(package.name, name);
            assert_eq!(package.variant, variant);
            assert_eq!(package.sha256, "a5".repeat(32));
            assert!(unique_asset(&[asset.clone(), asset.clone()], &name).is_err());
        }
        assets.retain(|asset| asset.name.ends_with(".exe"));
        for variant in ["x64-v2", "arm64"] {
            let name = format!("gate-{tag}-windows-{variant}.msi");
            assert!(unique_asset(&assets, &name).is_err());
        }
    }

    #[test]
    fn asset_selection_rejects_wrong_domains_duplicates_and_universal_fallbacks() {
        let selected = "gate-v0.2.2-android-arm64-v8a.apk";
        let universal = GitHubAsset {
            name: "gate-v0.2.2-android-universal.apk".to_owned(),
            browser_download_url: format!(
                "{RELEASE_DOWNLOAD_PREFIX}v0.2.2/gate-v0.2.2-android-universal.apk"
            ),
            size: 1,
            digest: None,
        };
        assert!(unique_asset(&[universal], selected).is_err());

        let attacker = GitHubAsset {
            name: selected.to_owned(),
            browser_download_url: format!("https://attacker.invalid/{selected}"),
            size: 1,
            digest: None,
        };
        assert!(validate_asset(&attacker, "v0.2.2", selected).is_err());

        let duplicate = GitHubAsset {
            name: selected.to_owned(),
            browser_download_url: format!("{RELEASE_DOWNLOAD_PREFIX}v0.2.2/{selected}"),
            size: 1,
            digest: None,
        };
        assert!(unique_asset(&[duplicate.clone(), duplicate], selected).is_err());
    }

    #[test]
    fn redirects_are_limited_to_approved_update_hosts() {
        assert!(approved_update_url(
            &reqwest::Url::parse("https://release-assets.githubusercontent.com/object").unwrap()
        ));
        assert!(approved_update_url(
            &reqwest::Url::parse("https://api.github.com/repos/example/releases").unwrap()
        ));
        assert!(approved_update_url(
            &reqwest::Url::parse("https://dl.903333.xyz/latest.json").unwrap()
        ));
        assert!(!approved_update_url(
            &reqwest::Url::parse("http://github.com/release").unwrap()
        ));
        assert!(!approved_update_url(
            &reqwest::Url::parse("https://github.com.attacker.invalid/release").unwrap()
        ));
    }

    #[tokio::test]
    async fn rejects_oversized_responses_before_json_parsing() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let endpoint = format!("http://{}/releases", listener.local_addr().unwrap());
        let server = tokio::spawn(async move {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut request = [0_u8; 2048];
            let _ = stream.read(&mut request).await.unwrap();
            stream
                .write_all(
                    b"HTTP/1.1 200 OK\r\nContent-Length: 524289\r\nConnection: close\r\n\r\n",
                )
                .await
                .unwrap();
        });
        let checker = UpdateChecker::with_endpoint(endpoint).unwrap();
        assert!(matches!(
            checker.check("0.1.0-beta.1").await,
            Err(UpdateError::ResponseTooLarge)
        ));
        server.await.unwrap();
    }

    #[tokio::test]
    async fn rejects_streamed_responses_without_content_length_at_the_limit() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let endpoint = format!("http://{}/releases", listener.local_addr().unwrap());
        let server = tokio::spawn(async move {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut request = [0_u8; 2048];
            let _ = stream.read(&mut request).await.unwrap();
            stream
                .write_all(b"HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n")
                .await
                .unwrap();
            let oversized = vec![b'x'; MAX_RELEASE_RESPONSE_BYTES as usize + 1];
            let _ = stream.write_all(&oversized).await;
        });
        let checker = UpdateChecker::with_endpoint(endpoint).unwrap();
        assert!(matches!(
            checker.check("0.1.0-beta.1").await,
            Err(UpdateError::ResponseTooLarge)
        ));
        server.await.unwrap();
    }

    #[test]
    fn updates_are_read_from_one_endpoint_only() {
        // A second host would add its timeout to every check and could serve a
        // manifest that lags the distribution host, so the checker reads one.
        assert!(is_self_hosted(UPDATE_ENDPOINT));
        assert_eq!(UPDATE_HOST, "dl.903333.xyz");
        assert!(UPDATE_ENDPOINT.starts_with("https://dl.903333.xyz/"));
    }

    #[test]
    fn the_release_asset_manifest_is_read_as_a_manifest_not_a_github_release() {
        assert!(is_manifest_asset(GITHUB_MANIFEST_ENDPOINT));
        assert!(is_self_hosted(UPDATE_ENDPOINT));
        // The repository API description is a `GitHubRelease`, not a manifest.
        assert!(!is_manifest_asset(RELEASES_ENDPOINT));
        assert!(!is_self_hosted(RELEASES_ENDPOINT));
    }

    #[test]
    fn a_manifest_without_notes_links_the_page_it_was_published_from() {
        assert_eq!(
            default_notes_url(UPDATE_ENDPOINT, "1.0.15"),
            "https://dl.903333.xyz/notes/1.0.15"
        );
        assert_eq!(
            default_notes_url(GITHUB_MANIFEST_ENDPOINT, "1.0.15"),
            "https://github.com/skykov/gate-dist/releases/tag/v1.0.15"
        );
        // A version that already carries the tag prefix is not prefixed twice.
        assert_eq!(
            default_notes_url(GITHUB_MANIFEST_ENDPOINT, "v1.0.15"),
            "https://github.com/skykov/gate-dist/releases/tag/v1.0.15"
        );
    }
}
