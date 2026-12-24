package xyz.gate.vpn

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.provider.Settings
import android.widget.FrameLayout
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import androidx.core.net.toUri
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentFactory
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Flutter host: channel adapters, VPN permission, and document-picker results.
 * Engine method logic lives in [AndroidEngineMethodHandler]; Binder control
 * traffic lives in [VpnControlClient].
 */
class MainActivity : FlutterFragmentActivity() {
    internal companion object {
        const val CHANNEL = "xyz.gate.vpn/engine"
        const val EVENT_CHANNEL = "xyz.gate.vpn/engine_events"
        const val CREATE_DIAGNOSTICS_REQUEST = 1049
        const val ACTION_SHORTCUT_CONNECT = "xyz.gate.vpn.SHORTCUT_CONNECT"
        const val ACTION_SHORTCUT_DISCONNECT = "xyz.gate.vpn.SHORTCUT_DISCONNECT"
        const val ACTION_SHORTCUT_PROFILES = "xyz.gate.vpn.SHORTCUT_PROFILES"
    }

    private val identityExecutor = Executors.newSingleThreadExecutor()
    private val tvInput by lazy { TvInputHost(this) }
    private val recentsVisibility by lazy { recentsVisibilityController(this) }
    private val protonVerificationWindow by lazy { ProtonVerificationWindow(this) }

    // Doctor cannot queue behind registration or account I/O. Only one active
    // session and its cancellation completion can occupy this executor.
    private val diagnosticsExecutor =
        ThreadPoolExecutor(
            1,
            1,
            0L,
            TimeUnit.MILLISECONDS,
            ArrayBlockingQueue(1),
            { task -> Thread(task, "gate-doctor").apply { isDaemon = true } },
            ThreadPoolExecutor.AbortPolicy(),
        )
    private val updateInstallExecutor = Executors.newSingleThreadExecutor()
    private val updateInstallGate = UpdateInstallOperationGate()
    private val identityStore by lazy { SecureIdentityStore(this) }
    private val profileConfigPath by lazy {
        File(noBackupFilesDir, "gate_config/profiles-v2.json").absolutePath
    }
    private val initialIdentityStateExecutor = Executors.newSingleThreadExecutor()
    private val permissionCoordinator: OnboardingPermissionCoordinator =
        OnboardingPermissionCoordinator(
            object : OnboardingPermissionCoordinator.Host {
                override fun vpnGranted(): Boolean = VpnService.prepare(this@MainActivity) == null

                override fun notificationState(): String {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return "notRequired"
                    if (ContextCompat.checkSelfPermission(this@MainActivity, Manifest.permission.POST_NOTIFICATIONS) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        return "granted"
                    }
                    return if (getSharedPreferences("gate_ui_permissions", MODE_PRIVATE)
                            .getBoolean("notification_requested", false)
                    ) {
                        "notGranted"
                    } else {
                        "notRequested"
                    }
                }

                override fun launchVpn() {
                    val permissionIntent = VpnService.prepare(this@MainActivity)
                    if (permissionIntent == null) {
                        permissionCoordinator.finishVpn(true)
                    } else {
                        vpnPermissionLauncher.launch(permissionIntent)
                    }
                }

                override fun launchNotification() {
                    val preferences = getSharedPreferences("gate_ui_permissions", MODE_PRIVATE)
                    preferences.edit(commit = true) { putBoolean("notification_requested", true) }
                    try {
                        notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    } catch (error: Exception) {
                        preferences.edit(commit = true) { putBoolean("notification_requested", false) }
                        throw error
                    }
                }
            },
        )
    private var pendingDiagnosticsResult: MethodChannel.Result? = null
    private var pendingChainFileResult: MethodChannel.Result? = null
    private val chainFilePicker =
        registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
            val result = pendingChainFileResult
            if (result != null) {
                if (uris.size > ChainConfigurationFiles.MAX_FILES) {
                    pendingChainFileResult = null
                    result.error("CHAIN_FILE_COUNT_LIMIT", "Select at most 128 files.", null)
                } else {
                    try {
                        identityExecutor.execute {
                            val files = uris.map { ChainConfigurationFiles.read(contentResolver, it) }
                            runOnUiThread {
                                try {
                                    if (!isDestroyed && pendingChainFileResult === result) {
                                        pendingChainFileResult = null
                                        result.success(files)
                                    }
                                } finally {
                                    ChainConfigurationFiles.clear(files)
                                }
                            }
                        }
                    } catch (_: RejectedExecutionException) {
                        pendingChainFileResult = null
                        result.error("CHAIN_FILE_READ_FAILED", "Unable to read configuration files.", null)
                    }
                }
            }
        }
    private var pendingConfigurationFileResult: MethodChannel.Result? = null
    private val configurationFilePicker =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val result = pendingConfigurationFileResult ?: return@registerForActivityResult
            if (uri == null) {
                pendingConfigurationFileResult = null
                result.success(null)
                return@registerForActivityResult
            }
            try {
                identityExecutor.execute {
                    val file = WarpConfigurationFiles.read(contentResolver, uri)
                    runOnUiThread {
                        try {
                            if (!isDestroyed && pendingConfigurationFileResult === result) {
                                pendingConfigurationFileResult = null
                                result.success(file)
                            }
                        } finally {
                            WarpConfigurationFiles.clear(file)
                        }
                    }
                }
            } catch (_: RejectedExecutionException) {
                pendingConfigurationFileResult = null
                result.error("IMPORT_FILE_READ_FAILED", "Unable to read the configuration file.", null)
            }
        }
    private var pendingDiagnosticsPayload: AndroidEngineMethodHandler.DiagnosticExportPayload? = null
    private var pendingWarpSecretResult: MethodChannel.Result? = null
    private var pendingWarpSecretProfileId: String? = null
    private var pendingBackupExportResult: MethodChannel.Result? = null
    private var pendingBackupImportResult: MethodChannel.Result? = null
    private var pendingBackupExportPassword: CharArray? = null
    private var pendingEncryptedBackup: ByteArray? = null
    private var pendingUpdateResult: MethodChannel.Result? = null
    private var pendingUpdateRequest: AndroidUpdateInstaller.Request? = null
    private var pendingUpdateToken: Long? = null
    private var pendingLaunchTarget: String? = null
    private val zeroTrustCallbackSession = ZeroTrustCallbackSession()
    private val updateInstaller by lazy { AndroidUpdateInstaller(this) }
    private var eventSink: EventChannel.EventSink? = null
    private var engineMethodChannel: MethodChannel? = null

    private lateinit var controlClient: VpnControlClient
    private lateinit var methodHandler: AndroidEngineMethodHandler

    private val vpnPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { activityResult ->
            permissionCoordinator.finishVpn(activityResult.resultCode == Activity.RESULT_OK)
        }

    private val warpSecretDestinationLauncher =
        registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { destination ->
            finishWarpSecretExport(destination)
        }

    private val backupExportLauncher =
        registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { destination ->
            finishBackupExport(destination)
        }

    private val backupImportLauncher =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            finishBackupImport(uri)
        }

    private val notificationPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) {
            permissionCoordinator.finishNotification()
        }

    private val updatePermissionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            finishUpdateInstallPermission()
        }

    private val activityCommands =
        object : AndroidEngineMethodHandler.ActivityCommands {
            override fun cancelPendingVpnConnection(
                code: String,
                message: String,
            ) {
                permissionCoordinator.cancelConnection(code, message)
            }

            override fun getOnboardingPermissions(result: MethodChannel.Result) {
                try {
                    result.success(permissionCoordinator.status())
                } catch (_: Exception) {
                    result.error("VPN_PERMISSION_LAUNCH_FAILED", "Android could not verify permissions.", null)
                }
            }

            override fun prepareOnboardingPermissions(result: MethodChannel.Result) {
                permissionCoordinator.prepare(result)
            }

            override fun connectAfterValidation(
                profileJson: String,
                mode: String,
                result: MethodChannel.Result,
            ) {
                connectWithPermission(profileJson, mode, result)
            }

            override fun retryAfterValidation(
                mode: String,
                result: MethodChannel.Result,
                onGranted: () -> Unit,
            ) {
                permissionCoordinator.connect(result, mode == "vpn", onGranted)
            }

            override fun selectDiagnosticsDestination(
                result: MethodChannel.Result,
                payload: AndroidEngineMethodHandler.DiagnosticExportPayload,
            ) {
                this@MainActivity.selectDiagnosticsDestination(result, payload)
            }

            override fun selectWarpSecretDestination(
                profileId: String,
                result: MethodChannel.Result,
            ) {
                this@MainActivity.selectWarpSecretDestination(profileId, result)
            }

            override fun copySensitiveText(
                label: String,
                value: String,
            ) {
                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                val clip = ClipData.newPlainText(label, value)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    clip.description.extras =
                        PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                }
                clipboard.setPrimaryClip(clip)
            }

            override fun consumeLaunchTarget(): String? = pendingLaunchTarget.also { pendingLaunchTarget = null }

            override fun beginZeroTrustLogin(team: String): String = zeroTrustCallbackSession.begin(team)

            override fun consumeZeroTrustCallback(): String? = zeroTrustCallbackSession.consume()

            override fun cancelZeroTrustLogin() {
                zeroTrustCallbackSession.cancel()
            }

            override fun platformPreferences(): Map<String, Any?> {
                val preferences = AndroidPolicyStore.startup(this@MainActivity)
                return mapOf(
                    "start_on_boot" to
                        preferences.getBoolean(GateVpnService.START_ON_BOOT, false),
                    "close_to_tray" to true,
                    "hide_from_recents" to recentsVisibility.restore(),
                )
            }

            override fun setStartOnBoot(enabled: Boolean) {
                AndroidPolicyStore
                    .startup(this@MainActivity)
                    .edit { putBoolean(GateVpnService.START_ON_BOOT, enabled) }
            }

            override fun setHideFromRecents(enabled: Boolean) {
                recentsVisibility.setHidden(enabled)
            }

            override fun restoreRecentsVisibility() {
                recentsVisibility.restore()
            }

            override fun openAlwaysOnVpnSettings() {
                startActivity(
                    android.content.Intent(android.provider.Settings.ACTION_VPN_SETTINGS).addFlags(
                        android.content.Intent.FLAG_ACTIVITY_NEW_TASK,
                    ),
                )
            }

            override fun listInstalledApps(): List<Map<String, Any?>> = InstalledAppCatalog.list(this@MainActivity)

            override fun getAppIcon(packageName: String): ByteArray? =
                InstalledAppCatalog.iconPng(this@MainActivity, packageName)

            override fun loadPerAppProxy(): Map<String, Any?> = PerAppProxyStore.load(this@MainActivity).toMap()

            override fun savePerAppProxy(settings: PerAppProxySettings): Map<String, Any?> =
                PerAppProxyStore
                    .save(this@MainActivity, settings)
                    .toMap() + mapOf("revision" to PerAppProxyStore.preferences(this@MainActivity).revision())

            override fun getUpdateCacheDirectory(): String {
                updateInstaller.prepareCache()
                return updateInstaller.cacheDirectory.absolutePath
            }

            override fun verifyUpdatePackage(arguments: Map<String, Any?>) {
                updateInstaller.verify(
                    AndroidUpdateInstaller.fromArguments(arguments),
                    allowPartial = true,
                )
            }

            override fun installUpdatePackage(
                arguments: Map<String, Any?>,
                result: MethodChannel.Result,
            ) {
                beginUpdateInstall(arguments, result)
            }

            override fun publishEngineEvent(event: Map<String, Any?>) {
                eventSink?.success(event)
            }

            override fun requestAddQuickSettingsTile(result: MethodChannel.Result) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    result.success(null)
                    return
                }
                val statusBar = getSystemService(StatusBarManager::class.java)
                statusBar.requestAddTileService(
                    android.content.ComponentName(this@MainActivity, GateTileService::class.java),
                    applicationInfo.loadLabel(packageManager),
                    Icon.createWithResource(this@MainActivity, R.drawable.ic_stat_gate),
                    mainExecutor,
                ) {
                    result.success(null)
                }
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        // A staged backup must land before ensureEngineComponents reads any
        // profile, policy or identity for this process.
        AndroidBackup.applyPendingRestoreOnce(applicationContext)
        permissionCoordinator.restoreOutstandingDialog(savedInstanceState?.getString("gate_permission_dialog"))
        val originalFactory = supportFragmentManager.fragmentFactory
        supportFragmentManager.fragmentFactory =
            object : FragmentFactory() {
                override fun instantiate(
                    classLoader: ClassLoader,
                    className: String,
                ): Fragment =
                    if (className == FlutterFragment::class.java.name) {
                        // Saved state from an older app version contains the default
                        // Fragment class. Restore it with the same deferred startup
                        // and owned-engine lifetime as a newly created UI.
                        GateFlutterFragment()
                    } else {
                        originalFactory.instantiate(classLoader, className)
                    }
            }
        // FlutterFragmentActivity may invoke configureFlutterEngine during
        // super.onCreate; wire control + method handlers first.
        ensureEngineComponents()
        super.onCreate(savedInstanceState)
        restoreRecentsVisibility()
        configureQuickSettingsTileAvailability()
        AndroidShortcutController.sync(this)
        AndroidMaintenance.cleanupLegacyUpdateState(this)
        updateInstaller.prepareCache(recoverAbandonedOperation = true)
        handleIncomingIntent(intent)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("gate_permission_dialog", permissionCoordinator.outstandingDialog())
        super.onSaveInstanceState(outState)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        AndroidShortcutController.sync(this)
    }

    private fun configureQuickSettingsTileAvailability() {
        val state =
            if (packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            }
        packageManager.setComponentEnabledSetting(
            ComponentName(this, GateTileService::class.java),
            state,
            PackageManager.DONT_KILL_APP,
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        restoreRecentsVisibility()
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        handleZeroTrustCallbackIntent(intent)
        handleShortcutIntent(intent)
    }

    private fun handleZeroTrustCallbackIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val callback = intent.data ?: return
        // Never retain the Access assertion on the Activity's launch Intent.
        intent.data = null
        zeroTrustCallbackSession.accept(callback.toString())
    }

    private fun handleShortcutIntent(intent: Intent?) {
        when (intent?.action) {
            ACTION_SHORTCUT_CONNECT -> {
                ContextCompat.startForegroundService(
                    this,
                    Intent(this, GateVpnService::class.java)
                        .setAction(GateVpnService.ACTION_CONNECT_LAST),
                )
            }

            ACTION_SHORTCUT_DISCONNECT -> {
                ContextCompat.startForegroundService(
                    this,
                    Intent(this, GateVpnService::class.java)
                        .setAction(GateVpnService.ACTION_DISCONNECT),
                )
            }

            ACTION_SHORTCUT_PROFILES -> {
                pendingLaunchTarget = "profiles"
            }
        }
    }

    private fun ensureEngineComponents() {
        if (::controlClient.isInitialized && ::methodHandler.isInitialized) {
            return
        }
        controlClient = VpnControlClient.create(this)
        controlClient.eventListener =
            VpnControlClient.EventListener { snapshot ->
                if (::methodHandler.isInitialized) {
                    methodHandler.observeSnapshot(snapshot)
                }
                eventSink?.success(snapshot)
            }
        methodHandler =
            AndroidEngineMethodHandler(
                profileConfigPath = profileConfigPath,
                identityStore = AndroidEngineMethodHandler.SecureIdentityStoreAdapter(identityStore),
                identityExecutor = identityExecutor,
                diagnosticsExecutor = diagnosticsExecutor,
                initialIdentityStateExecutor = initialIdentityStateExecutor,
                mainScheduler = VpnControlClient.HandlerMainScheduler(android.os.Handler(mainLooper)),
                controlClient = controlClient,
                activityCommands = activityCommands,
                maintenanceBridge = AndroidEngineMethodHandler.AndroidMaintenanceAdapter(this),
            )
        controlClient.clearAllAcknowledgedListener =
            VpnControlClient.ClearAllAcknowledgedListener { result ->
                methodHandler.finishClearAllData(result)
            }
    }

    override fun provideRootLayout(context: Context): FrameLayout = tvInput.createRoot(context)

    override fun createFlutterFragment(): FlutterFragment {
        // Retain the embedding's route, restoration, rendering and back-button
        // arguments while deferring Dart startup until JNI registration finishes.
        val configuration = super.createFlutterFragment().arguments
        return GateFlutterFragment().apply { arguments = configuration }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // GateFlutterFragment supplies an unstarted engine, so the temporary
        // upstream JNI registrations cannot be observed by running Dart code.
        AndroidUiPluginRegistration.registerWith(flutterEngine)
        tvInput.attach(flutterEngine)
        ensureEngineComponents()
        engineMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        engineMethodChannel?.setMethodCallHandler { call, result ->
            if (call.method == "completeProtonHumanVerification") {
                val handoff = call.argument<ByteArray>("handoff") ?: ByteArray(0)
                try {
                    protonVerificationWindow.open(handoff, result)
                } finally {
                    handoff.fill(0)
                }
            } else if (call.method == "cancelProtonHumanVerification") {
                protonVerificationWindow.cancel()
                result.success(null)
            } else if (call.method == "readChainConfigurations") {
                if (pendingChainFileResult != null) {
                    result.error("CHAIN_FILE_BUSY", "A file picker is already open.", null)
                } else {
                    pendingChainFileResult = result
                    try {
                        chainFilePicker.launch(arrayOf("*/*"))
                    } catch (_: Exception) {
                        pendingChainFileResult = null
                        result.error("CHAIN_FILE_UNAVAILABLE", "Paste the configuration text instead.", null)
                    }
                }
            } else if (call.method == "readWarpConfiguration") {
                if (pendingConfigurationFileResult != null) {
                    result.error("IMPORT_FILE_BUSY", "A file picker is already open.", null)
                } else {
                    pendingConfigurationFileResult = result
                    try {
                        configurationFilePicker.launch(arrayOf("*/*"))
                    } catch (_: Exception) {
                        // Some TV builds ship no document provider.
                        pendingConfigurationFileResult = null
                        result.error("IMPORT_FILE_UNAVAILABLE", "No Android document provider is available.", null)
                    }
                }
            } else if (call.method == "updatePlatformLocale") {
                updatePlatformLocale(call.argument<String>("catalog_id"), result)
            } else if (call.method == "exportBackup") {
                val password = call.argument<String>("password")?.toCharArray()
                selectBackupExportDestination(result, password)
            } else if (call.method == "importBackup") {
                val password = call.argument<String>("password")?.toCharArray()
                pickBackupOrUnlock(result, password)
            } else if (call.method == "restoreBackup") {
                restoreStagedBackup(result)
            } else if (call.method == "discardBackup") {
                pendingEncryptedBackup = null
                AndroidBackup.discardStagedRestore(applicationContext)
                result.success(null)
            } else if (call.method == "takeBackupRestoreResult") {
                result.success(AndroidBackup.consumeRestoreResult(applicationContext))
            } else {
                methodHandler.handle(call, result)
            }
        }
        AndroidUpdateInstaller.terminalListener = { success, code, message ->
            runOnUiThread { publishUpdateInstallResult(success, code, message) }
        }
        updateInstaller.consumeTerminalResult()?.let { (success, code, message) ->
            publishUpdateInstallResult(success, code, message)
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(
                        arguments: Any?,
                        events: EventChannel.EventSink,
                    ) {
                        eventSink = events
                        controlClient.setEventsWanted(true)
                    }

                    override fun onCancel(arguments: Any?) {
                        controlClient.setEventsWanted(false)
                        eventSink = null
                    }
                },
            )
    }

    private fun updatePlatformLocale(
        catalogId: String?,
        result: MethodChannel.Result,
    ) {
        if (catalogId == null) {
            result.error("INVALID_ARGUMENT", "The platform locale is missing.", null)
            return
        }
        if (!AndroidLocaleController.persist(this, catalogId)) {
            result.error("PLATFORM_LOCALE_SAVE_FAILED", "The platform locale could not be saved.", null)
            return
        }
        AndroidShortcutController.sync(this)
        controlClient.updateLocale(catalogId)
        android.service.quicksettings.TileService.requestListeningState(
            this,
            ComponentName(this, GateTileService::class.java),
        )
        result.success(null)
    }

    override fun onStart() {
        super.onStart()
        restoreRecentsVisibility()
        ensureEngineComponents()
        controlClient.setUiVisible(true)
    }

    private fun restoreRecentsVisibility() {
        // Never crash launch on a task/storage failure. Flutter's preferences
        // read retries and exposes the structured error instead.
        val _ = runCatching { recentsVisibility.restore() }
    }

    override fun onStop() {
        tvInput.stopped()
        protonVerificationWindow.hostStopped()
        if (::controlClient.isInitialized) {
            controlClient.setUiVisible(false)
        }
        super.onStop()
    }

    override fun onDestroy() {
        tvInput.dispose()
        protonVerificationWindow.hostStopped()
        pendingChainFileResult?.success(null)
        pendingChainFileResult = null
        pendingConfigurationFileResult?.success(null)
        pendingConfigurationFileResult = null
        permissionCoordinator.destroy()
        pendingDiagnosticsResult?.error(
            "DIAGNOSTICS_CANCELLED",
            "The Android UI closed before the diagnostic bundle was saved.",
            null,
        )
        pendingDiagnosticsResult = null
        pendingDiagnosticsPayload = null
        pendingWarpSecretResult?.error(
            "SENSITIVE_OUTPUT_CANCELLED",
            "The Android UI closed before the WARP Secret was saved.",
            null,
        )
        pendingWarpSecretResult = null
        pendingWarpSecretProfileId = null
        cancelPendingUpdateOperation()
        AndroidUpdateInstaller.terminalListener = null
        engineMethodChannel = null
        eventSink = null
        if (::controlClient.isInitialized) {
            controlClient.destroy()
        }
        // Let accepted writes finish: interrupting SharedPreferences.commit can
        // return before its queued disk write finishes. Pending UI flows above
        // are cancelled, and process exit waits for these workers to terminate.
        updateInstallExecutor.shutdown()
        diagnosticsExecutor.shutdown()
        identityExecutor.shutdown()
        initialIdentityStateExecutor.shutdown()
        UiProcessReclaimer.awaitCleanup(
            listOf(updateInstallExecutor, diagnosticsExecutor, identityExecutor, initialIdentityStateExecutor),
        )
        super.onDestroy()
    }

    private fun beginUpdateInstall(
        arguments: Map<String, Any?>,
        result: MethodChannel.Result,
    ) {
        if (pendingUpdateResult != null) {
            result.error(
                "UPDATE_INSTALL_IN_PROGRESS",
                "Another Android update installation is already waiting for confirmation.",
                null,
            )
            return
        }
        val request =
            try {
                AndroidUpdateInstaller.fromArguments(arguments)
            } catch (error: AndroidUpdateInstaller.UpdateException) {
                result.error(error.code, error.message, null)
                return
            }
        try {
            updateInstaller.trackPending(request)
        } catch (error: AndroidUpdateInstaller.UpdateException) {
            updateInstaller.discard(request)
            result.error(error.code, error.message, null)
            return
        } catch (error: Exception) {
            updateInstaller.discard(request)
            result.error(
                "UPDATE_INSTALL_SESSION_FAILED",
                "Android could not persist the pending update installation.",
                error.javaClass.simpleName,
            )
            return
        }
        val token = updateInstallGate.begin()
        pendingUpdateToken = token
        pendingUpdateRequest = request
        pendingUpdateResult = result
        try {
            updateInstallExecutor.execute {
                try {
                    updateInstaller.verify(
                        request,
                        cancelled = { !updateInstallGate.isActive(token) },
                    )
                    runOnUiThread {
                        if (!isUpdateOperationActive(token, request, result)) return@runOnUiThread
                        val canInstall =
                            try {
                                updateInstaller.canRequestPackageInstalls()
                            } catch (error: Exception) {
                                failUpdateOperation(
                                    token,
                                    request,
                                    result,
                                    "UPDATE_INSTALL_PERMISSION_UNAVAILABLE",
                                    "Android could not inspect the unknown-app installation permission.",
                                    error.javaClass.simpleName,
                                )
                                return@runOnUiThread
                            }
                        if (canInstall) {
                            commitUpdateInstall(token, request, result)
                        } else {
                            try {
                                updatePermissionLauncher.launch(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        "package:$packageName".toUri(),
                                    ),
                                )
                            } catch (error: Exception) {
                                failUpdateOperation(
                                    token,
                                    request,
                                    result,
                                    "UPDATE_INSTALL_PERMISSION_UNAVAILABLE",
                                    "Android could not open the unknown-app installation settings.",
                                    error.javaClass.simpleName,
                                )
                            }
                        }
                    }
                } catch (error: AndroidUpdateInstaller.UpdateException) {
                    runOnUiThread {
                        failUpdateOperation(token, request, result, error.code, error.message, null)
                    }
                } catch (error: Exception) {
                    runOnUiThread {
                        failUpdateOperation(
                            token,
                            request,
                            result,
                            "UPDATE_PACKAGE_INVALID",
                            "Android could not verify the update package.",
                            error.javaClass.simpleName,
                        )
                    }
                }
            }
        } catch (error: RejectedExecutionException) {
            failUpdateOperation(
                token,
                request,
                result,
                "UPDATE_INSTALL_CANCELLED",
                "The Android UI closed before the update installation could start.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun finishUpdateInstallPermission() {
        val token = pendingUpdateToken ?: return
        val result = pendingUpdateResult ?: return
        val request = pendingUpdateRequest ?: return
        val canInstall =
            try {
                updateInstaller.canRequestPackageInstalls()
            } catch (error: Exception) {
                failUpdateOperation(
                    token,
                    request,
                    result,
                    "UPDATE_INSTALL_PERMISSION_UNAVAILABLE",
                    "Android could not inspect the unknown-app installation permission.",
                    error.javaClass.simpleName,
                )
                return
            }
        if (!canInstall) {
            failUpdateOperation(
                token,
                request,
                result,
                "UPDATE_INSTALL_PERMISSION_DENIED",
                "Permission to install updates from GateRoute was not granted.",
                null,
            )
            return
        }
        commitUpdateInstall(token, request, result)
    }

    private fun commitUpdateInstall(
        token: Long,
        request: AndroidUpdateInstaller.Request,
        result: MethodChannel.Result,
    ) {
        if (!isUpdateOperationActive(token, request, result)) return
        try {
            updateInstallExecutor.execute {
                try {
                    val sessionId =
                        updateInstaller.commit(
                            request,
                            cancelled = { !updateInstallGate.isActive(token) },
                        )
                    runOnUiThread {
                        if (finishUpdateOperation(token, request, result)) {
                            result.success(mapOf("session_id" to sessionId))
                        }
                    }
                } catch (error: AndroidUpdateInstaller.UpdateException) {
                    runOnUiThread {
                        failUpdateOperation(token, request, result, error.code, error.message, null)
                    }
                } catch (error: Exception) {
                    runOnUiThread {
                        failUpdateOperation(
                            token,
                            request,
                            result,
                            "UPDATE_INSTALL_SESSION_FAILED",
                            "Android could not hand the APK to the package installer.",
                            error.javaClass.simpleName,
                        )
                    }
                }
            }
        } catch (error: RejectedExecutionException) {
            failUpdateOperation(
                token,
                request,
                result,
                "UPDATE_INSTALL_CANCELLED",
                "The Android UI closed before the update installation could start.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun isUpdateOperationActive(
        token: Long,
        request: AndroidUpdateInstaller.Request,
        result: MethodChannel.Result,
    ): Boolean =
        updateInstallGate.isActive(token) &&
            pendingUpdateToken == token &&
            pendingUpdateRequest == request &&
            pendingUpdateResult === result

    private fun finishUpdateOperation(
        token: Long,
        request: AndroidUpdateInstaller.Request,
        result: MethodChannel.Result,
    ): Boolean {
        if (!isUpdateOperationActive(token, request, result)) return false
        updateInstallGate.finish(token)
        pendingUpdateToken = null
        pendingUpdateRequest = null
        pendingUpdateResult = null
        return true
    }

    private fun failUpdateOperation(
        token: Long,
        request: AndroidUpdateInstaller.Request,
        result: MethodChannel.Result,
        code: String,
        message: String,
        details: String?,
    ) {
        if (!finishUpdateOperation(token, request, result)) return
        updateInstaller.discard(request)
        result.error(code, message, details)
    }

    private fun cancelPendingUpdateOperation() {
        val request = pendingUpdateRequest
        val result = pendingUpdateResult
        pendingUpdateToken = null
        pendingUpdateRequest = null
        pendingUpdateResult = null
        updateInstallGate.invalidateAll()
        request?.let(updateInstaller::discard)
        result?.error(
            "UPDATE_INSTALL_CANCELLED",
            "The Android UI closed before the update installation was handed off.",
            null,
        )
    }

    private fun publishUpdateInstallResult(
        success: Boolean,
        code: String?,
        message: String?,
    ) {
        engineMethodChannel?.invokeMethod(
            "updateInstallFinished",
            mapOf("success" to success, "code" to code, "message" to message),
        )
    }

    @Deprecated("The Storage Access Framework result is bridged to Flutter.")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != CREATE_DIAGNOSTICS_REQUEST) return
        val result = pendingDiagnosticsResult ?: return
        val payload = pendingDiagnosticsPayload
        pendingDiagnosticsResult = null
        pendingDiagnosticsPayload = null
        if (payload == null || !methodHandler.matchesExportCapture(payload)) {
            result.error(
                "DIAGNOSTICS_SESSION_MISMATCH",
                "The diagnostic data selected for export is no longer available.",
                null,
            )
            return
        }
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        val destination = data?.data
        if (destination == null) {
            result.error(
                "DIAGNOSTICS_DESTINATION_FAILED",
                "The Android document provider returned no destination.",
                null,
            )
            return
        }
        val mainHandler = android.os.Handler(mainLooper)
        identityExecutor.execute {
            try {
                check(methodHandler.matchesExportCapture(payload)) { "The diagnostic capture was invalidated." }
                AndroidMaintenance.writeDiagnostics(
                    this,
                    destination,
                    payload.snapshot,
                    payload.diagnosticSession,
                    payload.connectionTimeline,
                    payload.logSnapshot,
                )
                runOnUiThread { result.success(destination.toString()) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "DIAGNOSTICS_EXPORT_FAILED",
                        "Android could not write the diagnostic bundle.",
                        error.javaClass.simpleName,
                    )
                }
            }
        }
    }

    private fun selectDiagnosticsDestination(
        result: MethodChannel.Result,
        payload: AndroidEngineMethodHandler.DiagnosticExportPayload,
    ) {
        if (pendingDiagnosticsResult != null) {
            result.error(
                "DIAGNOSTICS_IN_PROGRESS",
                "Another diagnostic export is already waiting for a destination.",
                null,
            )
            return
        }
        pendingDiagnosticsResult = result
        pendingDiagnosticsPayload = payload
        val intent =
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/zip")
                            .putExtra(Intent.EXTRA_TITLE, "gate-diagnostics.zip")
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, CREATE_DIAGNOSTICS_REQUEST)
        } catch (error: Exception) {
            pendingDiagnosticsResult = null
            pendingDiagnosticsPayload = null
            result.error(
                "DIAGNOSTICS_DESTINATION_FAILED",
                "No Android document provider is available.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun selectWarpSecretDestination(
        profileId: String,
        result: MethodChannel.Result,
    ) {
        if (pendingWarpSecretResult != null) {
            result.error(
                "SENSITIVE_OUTPUT_IN_PROGRESS",
                "Another WARP Secret export is already waiting for a destination.",
                null,
            )
            return
        }
        pendingWarpSecretResult = result
        pendingWarpSecretProfileId = profileId
        try {
            // The name upstream gate reads by default.
            warpSecretDestinationLauncher.launch("config.json")
        } catch (error: Exception) {
            pendingWarpSecretResult = null
            pendingWarpSecretProfileId = null
            result.error(
                "SENSITIVE_OUTPUT_FAILED",
                "No Android document provider is available.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun finishWarpSecretExport(destination: android.net.Uri?) {
        val result = pendingWarpSecretResult ?: return
        val profileId = pendingWarpSecretProfileId
        pendingWarpSecretResult = null
        pendingWarpSecretProfileId = null
        if (destination == null) {
            result.success(null)
            return
        }
        if (profileId == null) {
            result.error("SENSITIVE_OUTPUT_FAILED", "The Profile identity is unavailable.", null)
            return
        }
        val mainHandler = android.os.Handler(mainLooper)
        identityExecutor.execute {
            var document: ByteArray? = null
            try {
                // The upstream gate config.json of the account: converted from its
                // decrypted identity only now, so no secret waits in memory while
                // the destination picker is open.
                document = methodHandler.exportUpstreamDocument(profileId)
                checkNotNull(contentResolver.openOutputStream(destination, "wt")) {
                    "The document provider returned no output stream"
                }.use { output ->
                    output.write(document)
                    output.flush()
                }
                runOnUiThread { result.success(destination.toString()) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(
                        "SENSITIVE_OUTPUT_FAILED",
                        "Android could not save the config.json file.",
                        error.javaClass.simpleName,
                    )
                }
            } finally {
                document?.fill(0)
            }
        }
    }

    private fun clearPendingEncryptedBackup() {
        pendingEncryptedBackup = null
    }

    private fun selectBackupExportDestination(result: MethodChannel.Result, password: CharArray?) {
        if (pendingBackupExportResult != null || pendingBackupImportResult != null) {
            password?.fill('\u0000')
            result.error("BACKUP_BUSY", "Another backup action is already waiting for a file.", null)
            return
        }
        if (password != null && !BackupCipher.validPassword(password)) {
            password.fill('\u0000')
            result.error(
                "BACKUP_PASSWORD_WEAK",
                "The backup password needs at least 8 characters.",
                null,
            )
            return
        }
        pendingBackupExportResult = result
        pendingBackupExportPassword = password
        try {
            backupExportLauncher.launch(AndroidBackup.defaultFileName())
        } catch (error: Exception) {
            pendingBackupExportResult = null
            pendingBackupExportPassword?.fill('\u0000')
            pendingBackupExportPassword = null
            result.error(
                "BACKUP_UNAVAILABLE",
                "No Android document provider is available.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun finishBackupExport(destination: android.net.Uri?) {
        val result = pendingBackupExportResult ?: return
        pendingBackupExportResult = null
        val password = pendingBackupExportPassword
        pendingBackupExportPassword = null
        if (destination == null) {
            password?.fill('\u0000')
            result.success(null)
            return
        }
        try {
            identityExecutor.execute {
                var document: ByteArray? = null
                try {
                    val versionName =
                        packageManager.getPackageInfo(packageName, 0).versionName ?: "unknown"
                    document =
                        AndroidBackup.export(applicationContext, identityStore, versionName, password)
                    checkNotNull(contentResolver.openOutputStream(destination, "wt")) {
                        "The document provider returned no output stream"
                    }.use { output ->
                        output.write(document)
                        output.flush()
                    }
                    runOnUiThread { result.success(destination.toString()) }
                } catch (_: BackupInvalidException) {
                    runOnUiThread {
                        result.error(
                            "BACKUP_PASSWORD_WEAK",
                            "The backup password needs at least 8 characters.",
                            null,
                        )
                    }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error(
                            "BACKUP_FAILED",
                            "Android could not write the backup file.",
                            error.javaClass.simpleName,
                        )
                    }
                } finally {
                    document?.fill(0)
                    password?.fill('\u0000')
                }
            }
        } catch (_: RejectedExecutionException) {
            password?.fill('\u0000')
            result.error("BACKUP_FAILED", "The backup could not start.", null)
        }
    }

    /**
     * A first call opens the document picker. When the picked file is
     * encrypted the picker result reports BACKUP_PASSWORD_REQUIRED and the
     * file stays in memory, so the follow-up call with a password opens it
     * without asking for the file again.
     */
    private fun pickBackupOrUnlock(result: MethodChannel.Result, password: CharArray?) {
        val pending = pendingEncryptedBackup
        if (pending != null && password != null) {
            try {
                identityExecutor.execute {
                    try {
                        val summary =
                            AndroidBackup.stageRestore(applicationContext, pending, password)
                        pendingEncryptedBackup = null
                        runOnUiThread { result.success(summary) }
                    } catch (_: BackupPasswordException) {
                        runOnUiThread {
                            result.error(
                                "BACKUP_PASSWORD_WRONG",
                                "The backup password is wrong.",
                                null,
                            )
                        }
                    } catch (_: BackupPasswordRequiredException) {
                        runOnUiThread {
                            result.error(
                                "BACKUP_PASSWORD_REQUIRED",
                                "The backup is protected by a password.",
                                null,
                            )
                        }
                    } catch (_: BackupInvalidException) {
                        pendingEncryptedBackup = null
                        runOnUiThread {
                            result.error(
                                "BACKUP_INVALID",
                                "The selected file is not a valid GateRoute backup.",
                                null,
                            )
                        }
                    } catch (error: Exception) {
                        pendingEncryptedBackup = null
                        runOnUiThread {
                            result.error(
                                "BACKUP_FAILED",
                                "Android could not read the backup file.",
                                error.javaClass.simpleName,
                            )
                        }
                    } finally {
                        password.fill('\u0000')
                    }
                }
            } catch (_: RejectedExecutionException) {
                password.fill('\u0000')
                result.error("BACKUP_FAILED", "The backup could not start.", null)
            }
            return
        }
        password?.fill('\u0000')
        clearPendingEncryptedBackup()
        selectBackupImportSource(result)
    }

    private fun selectBackupImportSource(result: MethodChannel.Result) {
        if (pendingBackupExportResult != null || pendingBackupImportResult != null) {
            result.error("BACKUP_BUSY", "Another backup action is already waiting for a file.", null)
            return
        }
        pendingBackupImportResult = result
        try {
            backupImportLauncher.launch(arrayOf("application/json", "text/plain", "*/*"))
        } catch (error: Exception) {
            pendingBackupImportResult = null
            result.error(
                "BACKUP_UNAVAILABLE",
                "No Android document provider is available.",
                error.javaClass.simpleName,
            )
        }
    }

    private fun finishBackupImport(uri: android.net.Uri?) {
        val result = pendingBackupImportResult ?: return
        pendingBackupImportResult = null
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            identityExecutor.execute {
                var bytes: ByteArray? = null
                try {
                    val picked =
                        checkNotNull(contentResolver.openInputStream(uri)) {
                            "The document provider returned no input stream"
                        }.use { input ->
                            val buffer = java.io.ByteArrayOutputStream()
                            val chunk = ByteArray(64 * 1024)
                            var total = 0
                            while (true) {
                                val read = input.read(chunk)
                                if (read < 0) break
                                total += read
                                if (total > BackupCipher.MAX_ENVELOPE_BYTES) {
                                    throw BackupInvalidException("The backup file is too large")
                                }
                                buffer.write(chunk, 0, read)
                            }
                            chunk.fill(0)
                            buffer.toByteArray()
                        }
                    bytes = picked
                    try {
                        val summary = AndroidBackup.stageRestore(applicationContext, picked, null)
                        runOnUiThread { result.success(summary) }
                    } catch (_: BackupPasswordRequiredException) {
                        // Keep the picked file so the password prompt can open
                        // it without making the user choose it again.
                        pendingEncryptedBackup = picked
                        bytes = null
                        runOnUiThread {
                            result.error(
                                "BACKUP_PASSWORD_REQUIRED",
                                "The backup is protected by a password.",
                                null,
                            )
                        }
                    } catch (_: BackupPasswordException) {
                        runOnUiThread {
                            result.error(
                                "BACKUP_PASSWORD_WRONG",
                                "The backup password is wrong.",
                                null,
                            )
                        }
                    } catch (_: BackupInvalidException) {
                        runOnUiThread {
                            result.error(
                                "BACKUP_INVALID",
                                "The selected file is not a valid GateRoute backup.",
                                null,
                            )
                        }
                    } catch (error: Exception) {
                        runOnUiThread {
                            result.error(
                                "BACKUP_FAILED",
                                "Android could not read the backup file.",
                                error.javaClass.simpleName,
                            )
                        }
                    }
                } catch (_: BackupInvalidException) {
                    runOnUiThread {
                        result.error("BACKUP_INVALID", "The selected file is not a valid GateRoute backup.", null)
                    }
                } catch (error: Exception) {
                    runOnUiThread {
                        result.error(
                            "BACKUP_FAILED",
                            "Android could not read the backup file.",
                            error.javaClass.simpleName,
                        )
                    }
                } finally {
                    bytes?.fill(0)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("BACKUP_FAILED", "The backup could not start.", null)
        }
    }

    private fun restoreStagedBackup(result: MethodChannel.Result) {
        if (!AndroidBackup.hasPendingRestore(applicationContext) &&
            !AndroidBackup.hasStagedRestore(applicationContext)
        ) {
            result.error("BACKUP_NOT_STAGED", "No backup is waiting to be restored.", null)
            return
        }
        try {
            identityExecutor.execute {
                val summary = AndroidBackup.restoreNow(applicationContext)
                runOnUiThread {
                    if (summary == null) {
                        result.error("BACKUP_FAILED", "Android could not restore the backup.", null)
                    } else {
                        result.success(summary)
                        scheduleRestartAfterRestore()
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("BACKUP_FAILED", "The restore could not start.", null)
        }
    }

    private fun scheduleRestartAfterRestore() {
        // The engine still holds the replaced configuration in memory, so the
        // restored files only become live in a fresh process.
        val restart =
            Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            }
        val pendingIntent =
            PendingIntent.getActivity(
                applicationContext,
                0,
                restart,
                PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        getSystemService(AlarmManager::class.java)?.set(
            AlarmManager.RTC,
            System.currentTimeMillis() + 400L,
            pendingIntent,
        )
        android.os.Handler(mainLooper).postDelayed(
            {
                finishAndRemoveTask()
                android.os.Process.killProcess(android.os.Process.myPid())
            },
            200L,
        )
    }

    private fun connectWithPermission(
        profileJson: String,
        mode: String,
        result: MethodChannel.Result,
    ) {
        permissionCoordinator.connect(result, mode == "vpn") {
            startNetworkService(profileJson, mode, result)
        }
    }

    private fun startNetworkService(
        profileJson: String,
        mode: String,
        result: MethodChannel.Result,
    ) {
        var handoff: LargeIpcPayload.Handoff? = null
        try {
            val extras = Bundle()
            handoff =
                LargeIpcPayload.putString(
                    LargeIpcPayload.directory(this),
                    extras,
                    GateVpnService.EXTRA_PROFILE_JSON,
                    profileJson,
                )
            val intent =
                Intent(this, GateVpnService::class.java)
                    .setAction(GateVpnService.ACTION_CONNECT)
                    .putExtras(extras)
            ContextCompat.startForegroundService(this, intent)
        } catch (error: Exception) {
            handoff?.let { LargeIpcPayload.discard(listOf(it)) }
            result.error(
                "ENGINE_START_FAILED",
                "Android could not start the network service.",
                error.javaClass.simpleName,
            )
            return
        }
        result.success(
            mapOf(
                "phase" to "preparing",
                "warning" to
                    if (mode == "vpn") {
                        "Waiting for the native VPN engine."
                    } else {
                        "Starting the local proxy service."
                    },
            ),
        )
    }
}
