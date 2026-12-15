use super::{
    CatalogueStore, DirectoryError, MAX_CONFIG_JSON_BYTES, MAX_DIRECTORY_BYTES, MAX_INDEX_BYTES,
    NodeProgress,
};
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::{Mutex, watch};
use tokio_util::sync::CancellationToken;

/// The pool Gate publishes for itself. Every byte the client shows comes from
/// here: the index, the two directories and each configuration, the latter two
/// pinned to the `data_commit` the index names.
pub const ORIGIN: &str = "https://dl.903333.xyz/vpngate/";
pub const RAW_URL: &str = "https://dl.903333.xyz/vpngate/pool/latest.json";
/// Our own content-addressed mirror of the same tree, used when the origin is
/// unreachable from the network the user is on.
pub const MIRROR_REPO: &str = "skykov/gate-pool";
/// Prefix on the mirror's tag for each state it copies. GitHub rejects a ref
/// whose name is exactly a commit hash, so the tag cannot be the plain digest.
pub const TAG_PREFIX: &str = "pool-";
pub const CDN_HOSTS: [&str; 5] = [
    "cdn.jsdelivr.net",
    "fastly.jsdelivr.net",
    "gcore.jsdelivr.net",
    "testingcf.jsdelivr.net",
    "quantil.jsdelivr.net",
];
pub const CDN_PATH: &str = "/gh/skykov/gate-pool@latest/pool/latest.json";
/// Sent on every pool request. The origin sits behind a CDN that treats a
/// request with no agent at all as a bot, and an identifiable caller is the
/// polite side of the same coin.
pub const USER_AGENT: &str = concat!("Gate/", env!("CARGO_PKG_VERSION"));

pub const RESPONSE_TIMEOUT: Duration = Duration::from_secs(15);
pub const CONNECT_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum DownloadStage {
    #[default]
    Idle,
    PrimaryRaw,
    PrimaryCdn,
    PreparingWarp,
    WarpRaw,
    WarpCdn,
    Complete,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct StageFailure {
    pub stage: DownloadStage,
    pub source_url: Option<String>,
    pub error: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct DownloadProgress {
    pub stage: DownloadStage,
    pub failures: Vec<StageFailure>,
    pub source_url: Option<String>,
    pub fetched_at_unix_ms: Option<u64>,
}

/// Implementations return the complete HTTP entity, bounded before allocation
/// can grow past the limit. Tunnel implementations must use an internal dialer.
#[async_trait]
pub trait CatalogueHttp: Send + Sync {
    async fn get(
        &self,
        url: &str,
        cancellation: &CancellationToken,
    ) -> Result<Vec<u8>, DirectoryError>;
    /// Close an owned temporary WARP session; borrowed active sessions do nothing.
    async fn close(&self) {}
}

#[async_trait]
pub trait WarpCatalogueSource: Send + Sync {
    async fn open(
        &self,
        cancellation: &CancellationToken,
    ) -> Result<Arc<dyn CatalogueHttp>, DirectoryError>;
}

pub struct DirectCatalogueHttp {
    client: reqwest::Client,
}
impl DirectCatalogueHttp {
    pub fn new() -> Result<Self, DirectoryError> {
        let client = reqwest::Client::builder()
            .no_proxy()
            .user_agent(USER_AGENT)
            .connect_timeout(CONNECT_TIMEOUT)
            .timeout(RESPONSE_TIMEOUT)
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| DirectoryError::Request)?;
        Ok(Self { client })
    }
}
#[async_trait]
impl CatalogueHttp for DirectCatalogueHttp {
    async fn get(
        &self,
        url: &str,
        cancellation: &CancellationToken,
    ) -> Result<Vec<u8>, DirectoryError> {
        if !approved_url(url) {
            return Err(DirectoryError::Request);
        }
        let limit = response_limit(url);
        let request = async {
            // All supported sources accept identity encoding. This keeps the
            // response budget independent of compressed HTTP representations.
            let mut response = self
                .client
                .get(url)
                .header(reqwest::header::ACCEPT_ENCODING, "identity")
                .send()
                .await
                .map_err(request_error)?;
            if response.status() != reqwest::StatusCode::OK {
                return Err(DirectoryError::Request);
            }
            if response.content_length().is_some_and(|n| n > limit as u64) {
                return Err(DirectoryError::SizeLimit);
            }
            if response
                .headers()
                .get(reqwest::header::CONTENT_ENCODING)
                .is_some_and(|v| v != "identity")
            {
                return Err(DirectoryError::InvalidDirectory);
            }
            let mut bytes = Vec::new();
            while let Some(chunk) = response.chunk().await.map_err(request_error)? {
                if chunk.len() > limit.saturating_sub(bytes.len()) {
                    return Err(DirectoryError::SizeLimit);
                }
                bytes.extend_from_slice(&chunk);
            }
            Ok(bytes)
        };
        tokio::select! {
            biased;
            _ = cancellation.cancelled() => Err(DirectoryError::Cancelled),
            result = request => result,
        }
    }
}
fn request_error(error: reqwest::Error) -> DirectoryError {
    if error.is_timeout() {
        DirectoryError::Timeout
    } else {
        DirectoryError::Request
    }
}

pub fn approved_url(url: &str) -> bool {
    url == RAW_URL
        || CDN_HOSTS
            .iter()
            .any(|host| url == format!("https://{host}{CDN_PATH}"))
        || pinned_path(url).is_some()
        // A mirror copy may hold the default branch and no tag at all, because
        // the scheduler that would create one does not run in these
        // repositories. The URL then names no digest, so the only thing keeping
        // it honest is the digest check on the bytes themselves; the host and
        // the path are still ours to name.
        || unversioned_mirror_path(url).is_some()
}

fn unversioned_mirror_path(url: &str) -> Option<&str> {
    let path = CDN_HOSTS.iter().find_map(|host| {
        url.strip_prefix(&format!("https://{host}/gh/{MIRROR_REPO}/"))
    })?;
    if matches!(path, "pool/servers.json" | "pool/countries.json") {
        Some(path)
    } else {
        None
    }
}
pub(super) fn legacy_cache_url(url: &str) -> bool {
    approved_url(url)
        || url
            == "https://raw.githubusercontent.com/GeorgeXie2333/vpngate-list-mirror/refs/heads/main/data/servers.json"
        || CDN_HOSTS.iter().any(|host| {
            url == format!(
                "https://{host}/gh/GeorgeXie2333/vpngate-list-mirror@latest/data/servers.json"
            )
        })
}

fn pinned_path(url: &str) -> Option<&str> {
    let rest = url
        .strip_prefix(ORIGIN)
        .or_else(|| {
            url.strip_prefix(&format!("https://raw.githubusercontent.com/{MIRROR_REPO}/"))
        })
        .or_else(|| {
            CDN_HOSTS.iter().find_map(|host| {
                url.strip_prefix(&format!("https://{host}/gh/{MIRROR_REPO}@"))
            })
        })?;
    let (reference, path) = rest.split_once('/')?;
    // A CDN ref is a tag name, and GitHub refuses a ref whose name is exactly a
    // commit hash, so the mirror prefixes the digest it is tagging.
    let commit = reference.strip_prefix(TAG_PREFIX).unwrap_or(reference);
    if !super::pool::valid_commit(commit) {
        return None;
    }
    if matches!(path, "pool/servers.json" | "pool/countries.json")
        || path
            .strip_prefix("pool/configs/")
            .and_then(|s| s.strip_suffix(".json"))
            .is_some_and(super::valid_hash)
    {
        Some(path)
    } else {
        None
    }
}
pub fn response_limit(url: &str) -> usize {
    match pinned_path(url) {
        Some(path) if path.starts_with("pool/configs/") => MAX_CONFIG_JSON_BYTES,
        Some(_) => MAX_DIRECTORY_BYTES,
        None => MAX_INDEX_BYTES,
    }
}
pub(super) fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
        .try_into()
        .unwrap_or(u64::MAX)
}

struct RefreshResult {
    generation: u64,
    result: Result<DownloadProgress, DirectoryError>,
}

/// Shared by desktop and Android. Overlapping requests reuse one refresh result;
/// replacing a cache is the final operation after complete validation.
pub struct DirectoryDownloader {
    pub(super) store: CatalogueStore,
    generation: AtomicU64,
    refresh: Mutex<RefreshResult>,
    pub(super) progress: watch::Sender<DownloadProgress>,
    cancel: std::sync::Mutex<CancellationToken>,
    pub(super) node_progress: watch::Sender<NodeProgress>,
    pub(super) node_cancel: std::sync::Mutex<CancellationToken>,
    pub(super) prepared_operation: std::sync::Mutex<Option<(String, super::Selection)>>,
}
impl DirectoryDownloader {
    pub fn new(store: CatalogueStore) -> Self {
        let (progress, _) = watch::channel(DownloadProgress::default());
        Self {
            store,
            generation: AtomicU64::new(0),
            refresh: Mutex::new(RefreshResult {
                generation: 0,
                result: Err(DirectoryError::Unavailable),
            }),
            progress,
            cancel: std::sync::Mutex::new(CancellationToken::new()),
            node_progress: watch::channel(NodeProgress::default()).0,
            node_cancel: std::sync::Mutex::new(CancellationToken::new()),
            prepared_operation: std::sync::Mutex::new(None),
        }
    }
    pub fn subscribe(&self) -> watch::Receiver<DownloadProgress> {
        self.progress.subscribe()
    }
    pub fn progress(&self) -> DownloadProgress {
        self.progress.borrow().clone()
    }
    pub fn cancel(&self) {
        self.cancel
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .cancel();
    }
    pub async fn refresh(
        &self,
        primary: Arc<dyn CatalogueHttp>,
        warp: &dyn WarpCatalogueSource,
        parent: &CancellationToken,
    ) -> Result<DownloadProgress, DirectoryError> {
        let observed = self.generation.load(Ordering::Acquire);
        let mut refresh = tokio::select! {
            _ = parent.cancelled() => return Err(DirectoryError::Cancelled),
            guard = self.refresh.lock() => guard,
        };
        if refresh.generation != observed {
            return refresh.result.clone();
        }
        let cancellation = parent.child_token();
        *self.cancel.lock().unwrap_or_else(|e| e.into_inner()) = cancellation.clone();
        self.progress.send_replace(DownloadProgress::default());
        let result = self.run_pool(primary, warp, &cancellation).await;
        self.progress.send_modify(|p| {
            p.stage = match &result {
                Ok(_) => DownloadStage::Complete,
                Err(DirectoryError::Cancelled) => DownloadStage::Cancelled,
                Err(_) => DownloadStage::Failed,
            }
        });
        let result = result.map(|()| self.progress());
        refresh.generation = self.generation.fetch_add(1, Ordering::AcqRel) + 1;
        refresh.result = result.clone();
        result
    }

    pub(super) fn set_stage(&self, stage: DownloadStage) {
        self.progress.send_modify(|p| p.stage = stage);
    }
    pub(super) fn failure(
        &self,
        stage: DownloadStage,
        source_url: Option<String>,
        error: &DirectoryError,
    ) {
        self.progress.send_modify(|p| {
            if p.failures.len() == 16 {
                p.failures.remove(0);
            }
            p.failures.push(StageFailure {
                stage,
                source_url,
                error: error.to_string(),
            })
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::vpngate::pool_tests::{COMMIT, Fixture, node_request};
    use crate::vpngate::{Catalogue, NodeAction, NodeRequest};
    use std::collections::BTreeMap;
    use std::sync::Mutex as StdMutex;
    use std::sync::atomic::AtomicUsize;

    struct Reply {
        delay: Duration,
        body: Result<Vec<u8>, DirectoryError>,
    }
    #[derive(Default)]
    struct MockHttp {
        replies: BTreeMap<String, Reply>,
        calls: StdMutex<Vec<String>>,
        closed: AtomicUsize,
        active: AtomicUsize,
    }
    struct Active<'a>(&'a AtomicUsize);
    impl Drop for Active<'_> {
        fn drop(&mut self) {
            self.0.fetch_sub(1, Ordering::SeqCst);
        }
    }
    #[async_trait]
    impl CatalogueHttp for MockHttp {
        async fn get(
            &self,
            url: &str,
            cancel: &CancellationToken,
        ) -> Result<Vec<u8>, DirectoryError> {
            self.calls.lock().unwrap().push(url.into());
            self.active.fetch_add(1, Ordering::SeqCst);
            let _active = Active(&self.active);
            let Some(reply) = self.replies.get(url) else {
                return Err(DirectoryError::Request);
            };
            tokio::select! {
                _ = cancel.cancelled() => Err(DirectoryError::Cancelled),
                _ = tokio::time::sleep(reply.delay) => reply.body.clone(),
            }
        }
        async fn close(&self) {
            self.closed.fetch_add(1, Ordering::SeqCst);
        }
    }
    struct Warp {
        http: Arc<MockHttp>,
        opens: AtomicUsize,
    }
    #[async_trait]
    impl WarpCatalogueSource for Warp {
        async fn open(
            &self,
            _: &CancellationToken,
        ) -> Result<Arc<dyn CatalogueHttp>, DirectoryError> {
            self.opens.fetch_add(1, Ordering::SeqCst);
            Ok(self.http.clone())
        }
    }
    fn reply(delay: u64, body: Result<Vec<u8>, DirectoryError>) -> Reply {
        Reply {
            delay: Duration::from_millis(delay),
            body,
        }
    }
    fn warp() -> Warp {
        Warp {
            http: Arc::new(MockHttp::default()),
            opens: AtomicUsize::new(0),
        }
    }
    fn fixture() -> Vec<u8> {
        Fixture::new().index
    }

    fn with_assets(mut replies: BTreeMap<String, Reply>) -> BTreeMap<String, Reply> {
        let fixture = Fixture::new();
        for (path, bytes) in [
            ("pool/servers.json", fixture.servers),
            ("pool/countries.json", fixture.countries),
        ] {
            replies.insert(format!("{ORIGIN}{COMMIT}/{path}"), reply(1, Ok(bytes.clone())));
            for host in CDN_HOSTS {
                replies.insert(
                    format!("https://{host}/gh/{MIRROR_REPO}@{TAG_PREFIX}{COMMIT}/{path}"),
                    reply(1, Ok(bytes.clone())),
                );
            }
        }
        replies
    }
    #[tokio::test(start_paused = true)]
    async fn raw_success_does_not_start_cdn_or_warp() {
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let http = Arc::new(MockHttp {
            replies: with_assets([(RAW_URL.into(), reply(5, Ok(fixture())))].into()),
            ..Default::default()
        });
        let warp = warp();
        let progress = downloader
            .refresh(http.clone(), &warp, &CancellationToken::new())
            .await
            .unwrap();
        assert_eq!(progress.source_url.as_deref(), Some(RAW_URL));
        assert_eq!(progress.stage, DownloadStage::Complete);
        assert_eq!(http.calls.lock().unwrap().len(), 3);
        assert_eq!(warp.opens.load(Ordering::SeqCst), 0);
    }

    #[tokio::test(start_paused = true)]
    async fn a_pinned_file_also_arrives_from_the_mirror_tag() {
        // The mirror tags every state it copies with the digest the index names,
        // and jsdelivr resolves that tag. Without the tag a pinned read has only
        // the origin, which defeats the reason for keeping a mirror at all.
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let fixture = Fixture::new();
        let tag_pinned = format!(
            "https://{}/gh/{MIRROR_REPO}@{TAG_PREFIX}{COMMIT}/pool/servers.json",
            CDN_HOSTS[0]
        );
        let origin_pinned = format!("{ORIGIN}{COMMIT}/pool/servers.json");
        let countries = format!("{ORIGIN}{COMMIT}/pool/countries.json");
        let mut replies = BTreeMap::from([(RAW_URL.into(), reply(1, Ok(fixture.index)))]);
        for (i, host) in CDN_HOSTS.into_iter().enumerate() {
            replies.insert(
                format!("https://{host}/gh/{MIRROR_REPO}@{TAG_PREFIX}{COMMIT}/pool/servers.json"),
                if i == 0 {
                    reply(1, Ok(fixture.servers.clone()))
                } else {
                    reply(10_000, Ok(fixture.servers.clone()))
                },
            );
        }
        replies.insert(countries, reply(1, Ok(fixture.countries)));
        let http = Arc::new(MockHttp {
            replies,
            ..Default::default()
        });
        let progress = downloader
            .refresh(http.clone(), &warp(), &CancellationToken::new())
            .await
            .unwrap();
        let calls = http.calls.lock().unwrap().clone();
        assert!(
            calls.iter().any(|url| url == &origin_pinned),
            "the origin was never asked for the pinned file first"
        );
        assert!(
            calls.iter().any(|url| url == &tag_pinned),
            "the mirror tag was never asked"
        );
        assert!(approved_url(&tag_pinned));
        assert!(
            !calls.iter().any(|url| url.contains("raw.githubusercontent.com")),
            "a raw-host path cannot serve the origin's digest"
        );
    }

    #[tokio::test(start_paused = true)]
    async fn a_pinned_file_still_arrives_when_the_mirror_has_no_tag_yet() {
        // The mirror copies on a timer that these repositories do not get, so it
        // may hold the default branch and no tag at all. The branch form is the
        // second candidate; the bytes still have to match the manifest digest,
        // which is what keeps a trailing mirror from serving the wrong state.
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let fixture = Fixture::new();
        let branch_pinned = format!(
            "https://{}/gh/{MIRROR_REPO}/pool/servers.json",
            CDN_HOSTS[0]
        );
        let mut replies = BTreeMap::from([
            (RAW_URL.into(), reply(1, Ok(fixture.index))),
            (
                format!("https://{}/gh/{MIRROR_REPO}/pool/servers.json", CDN_HOSTS[0]),
                reply(1, Ok(fixture.servers.clone())),
            ),
            (
                format!("https://{}/gh/{MIRROR_REPO}/pool/countries.json", CDN_HOSTS[0]),
                reply(1, Ok(fixture.countries.clone())),
            ),
            (
                format!("{ORIGIN}{COMMIT}/pool/countries.json"),
                reply(1, Ok(fixture.countries)),
            ),
        ]);
        replies.remove(&format!("{ORIGIN}{COMMIT}/pool/servers.json"));
        let http = Arc::new(MockHttp {
            replies,
            ..Default::default()
        });
        let progress = downloader
            .refresh(http.clone(), &warp(), &CancellationToken::new())
            .await
            .unwrap();
        let calls = http.calls.lock().unwrap().clone();
        assert!(
            calls.iter().any(|url| url == &branch_pinned),
            "the mirror branch was never asked: {calls:?}"
        );
        assert_eq!(progress.stage, DownloadStage::Complete);
        assert!(approved_url(&branch_pinned), "a branch read must be approved");
    }

    #[tokio::test(start_paused = true)]
    async fn a_pinned_refresh_leaves_the_mirror_branch_alone_when_the_tag_answers() {
        // The branch form exists for the case where no tag was pushed. Asking it
        // alongside the tag would double every refresh's requests for a rare
        // fallback, so it stays a second phase.
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let fixture = Fixture::new();
        let mut replies = BTreeMap::from([(RAW_URL.into(), reply(1, Ok(fixture.index)))]);
        replies.insert(
            format!("{ORIGIN}{COMMIT}/pool/servers.json"),
            reply(1, Ok(fixture.servers.clone())),
        );
        replies.insert(
            format!("{ORIGIN}{COMMIT}/pool/countries.json"),
            reply(1, Ok(fixture.countries.clone())),
        );
        let http = Arc::new(MockHttp {
            replies,
            ..Default::default()
        });
        downloader
            .refresh(http.clone(), &warp(), &CancellationToken::new())
            .await
            .unwrap();
        let calls = http.calls.lock().unwrap().clone();
        assert!(
            !calls.iter().any(|url| url.ends_with("/pool/servers.json")
                && url.contains(&format!("/gh/{MIRROR_REPO}/"))),
            "the branch form was asked even though the origin answered: {calls:?}"
        );
    }

    #[tokio::test(start_paused = true)]
    async fn raw_timeout_then_first_complete_valid_cdn_wins_and_losers_drop() {
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let mut replies = BTreeMap::from([(RAW_URL.into(), reply(20_000, Ok(fixture())))]);
        for (i, host) in CDN_HOSTS.into_iter().enumerate() {
            replies.insert(
                format!("https://{host}{CDN_PATH}"),
                if i == 0 {
                    reply(1, Ok(b"{invalid}".to_vec()))
                } else if i == 1 {
                    reply(10, Ok(fixture()))
                } else {
                    reply(1_000, Ok(fixture()))
                },
            );
        }
        let http = Arc::new(MockHttp {
            replies: with_assets(replies),
            ..Default::default()
        });
        let warp = warp();
        let progress = downloader
            .refresh(http.clone(), &warp, &CancellationToken::new())
            .await
            .unwrap();
        assert_eq!(
            progress.source_url,
            Some(format!("https://{}{CDN_PATH}", CDN_HOSTS[1]))
        );
        // How many candidates a race touches depends on how quickly the winner
        // answers, so the count is not a contract. What is: every URL is asked at
        // most once, which is what dropping the losers buys.
        let calls = http.calls.lock().unwrap().clone();
        assert!(calls.len() >= 3, "the race never fanned out: {calls:?}");
        let mut unique = std::collections::HashSet::new();
        for url in &calls {
            assert!(unique.insert(url.clone()), "a host was asked twice: {url}");
        }
        assert_eq!(http.active.load(Ordering::SeqCst), 0);
        assert_eq!(progress.failures.len(), 2);
        assert_eq!(
            progress.failures[0].error,
            DirectoryError::Timeout.to_string()
        );
        assert_eq!(warp.opens.load(Ordering::SeqCst), 0);
    }

    #[tokio::test(start_paused = true)]
    async fn only_after_all_primary_sources_fail_warp_repeats_once_and_closes() {
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let http = Arc::new(MockHttp::default());
        let warp = Warp {
            http: Arc::new(MockHttp {
                replies: with_assets([(RAW_URL.into(), reply(1, Ok(fixture())))].into()),
                ..Default::default()
            }),
            opens: AtomicUsize::new(0),
        };
        let progress = downloader
            .refresh(http.clone(), &warp, &CancellationToken::new())
            .await
            .unwrap();
        assert_eq!(progress.failures.len(), 6);
        assert_eq!(http.calls.lock().unwrap().len(), 6);
        assert_eq!(warp.http.calls.lock().unwrap().len(), 3);
        assert_eq!(warp.http.closed.load(Ordering::SeqCst), 1);
        assert_eq!(warp.opens.load(Ordering::SeqCst), 1);
    }

    #[tokio::test(start_paused = true)]
    async fn total_failure_preserves_cache_and_concurrent_refreshes_share_result() {
        let directory = tempfile::tempdir().unwrap();
        let store = CatalogueStore::new(directory.path());
        store
            .save(
                &Catalogue::parse(&super::super::tests::fixture()).unwrap(),
                42,
                RAW_URL,
            )
            .unwrap();
        let downloader = DirectoryDownloader::new(store.clone());
        let http = Arc::new(MockHttp {
            replies: [(RAW_URL.into(), reply(1, Err(DirectoryError::Request)))].into(),
            ..Default::default()
        });
        let warp = warp();
        let cancel = CancellationToken::new();
        let (first, second) = tokio::join!(
            downloader.refresh(http.clone(), &warp, &cancel),
            downloader.refresh(http.clone(), &warp, &cancel)
        );
        assert_eq!(first, Err(DirectoryError::Unavailable));
        assert_eq!(first, second);
        assert_eq!(http.calls.lock().unwrap().len(), 6);
        assert_eq!(warp.http.calls.lock().unwrap().len(), 6);
        assert_eq!(warp.http.closed.load(Ordering::SeqCst), 1);
        assert_eq!(
            store.list(&Default::default()).unwrap().fetched_at_unix_ms,
            Some(42)
        );
    }

    #[tokio::test(start_paused = true)]
    async fn cancelling_warp_download_closes_temporary_session_and_keeps_cache() {
        let directory = tempfile::tempdir().unwrap();
        let store = CatalogueStore::new(directory.path());
        let downloader = DirectoryDownloader::new(store.clone());
        let warp = Warp {
            http: Arc::new(MockHttp {
                replies: [(RAW_URL.into(), reply(100_000, Ok(fixture())))].into(),
                ..Default::default()
            }),
            opens: AtomicUsize::new(0),
        };
        let parent = CancellationToken::new();
        let cancel = async {
            tokio::time::sleep(Duration::from_millis(10)).await;
            downloader.cancel();
        };
        let (result, ()) = tokio::join!(
            downloader.refresh(Arc::new(MockHttp::default()), &warp, &parent),
            cancel
        );
        assert_eq!(result, Err(DirectoryError::Cancelled));
        assert_eq!(warp.http.closed.load(Ordering::SeqCst), 1);
        assert_eq!(warp.http.active.load(Ordering::SeqCst), 0);
        assert!(store.load().unwrap().is_none());
    }

    #[tokio::test(start_paused = true)]
    async fn raw_timeout_skips_raw_in_warp_and_lazy_configuration_but_resets_next_refresh() {
        let directory = tempfile::tempdir().unwrap();
        let store = CatalogueStore::new(directory.path());
        let downloader = DirectoryDownloader::new(store.clone());
        let http = Arc::new(MockHttp {
            replies: [(RAW_URL.into(), reply(1, Err(DirectoryError::Timeout)))].into(),
            ..Default::default()
        });
        let source = Warp {
            http: Arc::new(MockHttp {
                replies: with_assets(
                    [(
                        format!("https://{}{CDN_PATH}", CDN_HOSTS[0]),
                        reply(1, Ok(fixture())),
                    )]
                    .into(),
                ),
                ..Default::default()
            }),
            opens: AtomicUsize::new(0),
        };
        downloader
            .refresh(http.clone(), &source, &CancellationToken::new())
            .await
            .unwrap();
        assert!(
            source
                .http
                .calls
                .lock()
                .unwrap()
                .iter()
                .all(|url| !url.contains("raw.githubusercontent.com"))
        );
        assert_eq!(source.http.closed.load(Ordering::SeqCst), 1);
        let server = store.list(&Default::default()).unwrap().servers.remove(0);
        let request =
            super::super::pool_tests::node_request(&server, super::super::NodeAction::Prepare);
        let f = Fixture::new();
        let replies = f
            .configs
            .iter()
            .map(|(path, bytes)| {
                (
                    format!(
                        "https://{}/gh/{MIRROR_REPO}@{TAG_PREFIX}{COMMIT}/{path}",
                        CDN_HOSTS[0]
                    ),
                    reply(1, Ok(bytes.clone())),
                )
            })
            .collect();
        let configs = Arc::new(MockHttp {
            replies,
            ..Default::default()
        });
        downloader.begin_node(&request);
        downloader
            .node_operation(
                &request,
                configs.clone(),
                &warp(),
                &CancellationToken::new(),
            )
            .await
            .unwrap();
        assert!(
            configs
                .calls
                .lock()
                .unwrap()
                .iter()
                .all(|url| !url.contains("raw.githubusercontent.com"))
        );
        assert!(store.load_selection(&request.selection()).is_ok());
        downloader
            .refresh(http.clone(), &source, &CancellationToken::new())
            .await
            .unwrap();
        assert_eq!(
            http.calls
                .lock()
                .unwrap()
                .iter()
                .filter(|url| url.as_str() == RAW_URL)
                .count(),
            2
        );
    }

    #[tokio::test(start_paused = true)]
    async fn warp_retries_only_missing_files_at_the_already_chosen_commit() {
        let directory = tempfile::tempdir().unwrap();
        let downloader = DirectoryDownloader::new(CatalogueStore::new(directory.path()));
        let f = Fixture::new();
        let servers = format!("{ORIGIN}{COMMIT}/pool/servers.json");
        let countries = format!("{ORIGIN}{COMMIT}/pool/countries.json");
        let http = Arc::new(MockHttp {
            replies: [
                (RAW_URL.into(), reply(1, Ok(f.index))),
                (servers, reply(1, Ok(f.servers))),
            ]
            .into(),
            ..Default::default()
        });
        let source = Warp {
            http: Arc::new(MockHttp {
                replies: [(countries.clone(), reply(1, Ok(f.countries)))].into(),
                ..Default::default()
            }),
            opens: AtomicUsize::new(0),
        };
        downloader
            .refresh(http, &source, &CancellationToken::new())
            .await
            .unwrap();
        assert_eq!(*source.http.calls.lock().unwrap(), vec![countries]);
    }

    #[tokio::test(start_paused = true)]
    async fn favorite_cycles_failures_and_cancellation_preserve_the_prepared_draft() {
        let directory = tempfile::tempdir().unwrap();
        let store = CatalogueStore::new(directory.path());
        store
            .save(
                &Catalogue::parse(&crate::vpngate::tests::fixture()).unwrap(),
                42,
                RAW_URL,
            )
            .unwrap();
        let server = store.list(&Default::default()).unwrap().servers.remove(0);
        let downloader = DirectoryDownloader::new(store.clone());
        let parent = CancellationToken::new();
        let favorite = node_request(&server, NodeAction::Favorite);
        run_local_node(&downloader, &favorite, &parent)
            .await
            .unwrap();
        let prepare = node_request(&server, NodeAction::Prepare);
        run_local_node(&downloader, &prepare, &parent)
            .await
            .unwrap();
        let selection = prepare.selection();
        let before = store
            .load_selection(&selection)
            .unwrap()
            .1
            .content()
            .to_owned();
        // The pool may no longer contain this configuration. From this point
        // only local references can keep the user's exact draft usable.
        std::fs::remove_file(directory.path().join("vpngate/directory.json")).unwrap();
        let mut remove = node_request(&server, NodeAction::RemoveFavorite);
        remove.expected_favorite_hash = server.config_sha256.clone();
        store.remove_favorite(&remove, &[]).unwrap();

        let second_favorite = node_request(&server, NodeAction::Favorite);
        run_local_node(&downloader, &second_favorite, &parent)
            .await
            .unwrap();
        // Cancelling a completed favorite must not release an earlier Prepare.
        downloader.cancel_node(&second_favorite.operation_id);
        let duplicate = node_request(&server, NodeAction::Favorite);
        assert_eq!(
            run_local_node(&downloader, &duplicate, &parent).await,
            Err(DirectoryError::FavoriteChanged)
        );
        store.remove_favorite(&remove, &[]).unwrap();
        let cancelled = CancellationToken::new();
        cancelled.cancel();
        let third_favorite = node_request(&server, NodeAction::Favorite);
        assert_eq!(
            run_local_node(&downloader, &third_favorite, &cancelled).await,
            Err(DirectoryError::Cancelled)
        );
        assert_eq!(
            store.load_selection(&selection).unwrap().1.content(),
            before
        );
        assert_eq!(store.list(&Default::default()).unwrap().favorite_count, 0);
        assert_eq!(
            std::fs::read_dir(directory.path().join("vpngate/preparing"))
                .unwrap()
                .count(),
            0
        );
        // Save is still completely local; disposing the draft after Save does
        // not remove the durable selected snapshot.
        store.pin(&selection).unwrap();
        store.release_prepared(&selection);
        assert_eq!(
            store.load_selection(&selection).unwrap().1.content(),
            before
        );
        store.retain_selections(&[]).unwrap();
        assert!(store.load_selection(&selection).is_err());
    }

    async fn run_local_node(
        downloader: &DirectoryDownloader,
        request: &NodeRequest,
        parent: &CancellationToken,
    ) -> Result<(), DirectoryError> {
        let http = Arc::new(MockHttp::default());
        let warp = warp();
        downloader.begin_node(request);
        let result = downloader
            .node_operation(request, http.clone(), &warp, parent)
            .await;
        assert!(http.calls.lock().unwrap().is_empty());
        assert_eq!(warp.opens.load(Ordering::SeqCst), 0);
        result
    }

    #[tokio::test(start_paused = true)]
    async fn cancelling_a_favorite_download_closes_warp_and_never_saves_membership() {
        let directory = tempfile::tempdir().unwrap();
        let store = CatalogueStore::new(directory.path());
        let fixture = Fixture::new();
        store
            .save_pool(&fixture.pool(), 42, RAW_URL, false)
            .unwrap();
        let server = store.list(&Default::default()).unwrap().servers.remove(0);
        let request =
            super::super::pool_tests::node_request(&server, super::super::NodeAction::Favorite);
        let replies = fixture.configs.into_iter().map(|(path, bytes)| (format!("{ORIGIN}{COMMIT}/{path}"), reply(100_000, Ok(bytes)))).collect();
        let warp = Warp {
            http: Arc::new(MockHttp {
                replies,
                ..Default::default()
            }),
            opens: AtomicUsize::new(0),
        };
        let downloader = DirectoryDownloader::new(store.clone());
        downloader.begin_node(&request);
        let parent = CancellationToken::new();
        let cancellation = async {
            tokio::time::sleep(Duration::from_millis(10)).await;
            parent.cancel();
        };
        let (result, ()) = tokio::join!(
            downloader.node_operation(&request, Arc::new(MockHttp::default()), &warp, &parent),
            cancellation
        );
        assert_eq!(result, Err(DirectoryError::Cancelled));
        assert_eq!(downloader.node_progress().stage, "cancelled");
        assert_eq!(warp.http.closed.load(Ordering::SeqCst), 1);
        assert_eq!(warp.http.active.load(Ordering::SeqCst), 0);
        assert_eq!(store.list(&Default::default()).unwrap().favorite_count, 0);
        assert!(store.load_selection(&request.selection()).is_err());
    }
}
