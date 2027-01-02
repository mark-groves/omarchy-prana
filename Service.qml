import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Global singleton service for the markgroves.prana Omarchy shell plugin.
//
// Owns all hardware telemetry probes, the native Quickshell.Io.Socket
// prana-daemon client (event subscriber + short-lived RPC queue), scene
// discovery, coalesced mutation queue, optimistic overrides, and ShellIpc.
// Multiple monitor bar widgets share this single service instance without
// duplicating timers, sockets, or subprocesses.
Item {
  id: root

  // ---------------------------------------------------------------------------
  // Injected Shell Properties
  // ---------------------------------------------------------------------------
  property string omarchyPath: ""
  property var shell: null
  property var manifest: ({})
  property var barWidgetRegistry: null
  property var pluginRegistry: null

  // ---------------------------------------------------------------------------
  // Synced Settings & Multi-Monitor Panel Tracking
  // ---------------------------------------------------------------------------
  property string binarySetting: ""
  property bool useDaemonSetting: true
  property int refreshSecondsSetting: 0
  property int defaultLeaseMinutesSetting: 30
  property int openPanelCount: 0
  property var _registeredPanels: []

  readonly property bool sessionLocked: !!(shell && shell.sessionLocked)
  readonly property string pranaBinary: Model.resolveBinary(binarySetting)
  readonly property string binaryPath: pranaBinary
  readonly property int refreshSeconds: Model.clampRefreshSeconds(refreshSecondsSetting)
  readonly property int defaultLeaseMinutes: Model.clampDefaultLeaseMinutes(defaultLeaseMinutesSetting)
  readonly property bool daemonEnabled: useDaemonSetting === true

  // ---------------------------------------------------------------------------
  // Exposed Telemetry, Control, Daemon & Scene State
  // ---------------------------------------------------------------------------
  property var doctorData: null
  property var ctlData: null
  property var audioData: null
  property var gpuData: null
  property bool initialLoading: true
  property bool legacyFallback: false
  property string errorKey: ""
  property string errorDetail: ""
  property int controlErrorCode: 0
  property string controlErrorTag: ""
  property string controlErrorMessage: ""

  // Daemon state
  property bool daemonConnected: false
  property string daemonSocketPath: ""
  property int daemonTickCount: 0
  property var ringSamples: []
  property var wakeBursts: []
  property var leases: []
  property var policyStatus: null
  property double refMonotonicNs: 0
  property double refWallMs: 0
  property string lastDaemonEventType: ""

  // Scenes state
  property var scenes: []
  property bool scenesLoaded: false
  property bool scenesSupported: true
  property string activeSceneName: ""

  // Per-control pending & optimistic UI maps (reassigned whole for QML reactivity)
  property var pendingControls: ({})
  property var optimisticOverrides: ({})

  readonly property bool refreshing: (
    statusProc.running ||
    doctorProc.running ||
    ctlProc.running ||
    audioProc.running ||
    gpuProc.running ||
    profileListProc.running ||
    mutationProc.running ||
    readOnlyJsonProc.running
  )
  readonly property bool hasData: doctorData !== null
  readonly property bool hasError: errorKey !== ""
  readonly property string dgpuStatus: gpuData ? gpuData.dgpuStatus : (doctorData ? doctorData.dgpuStatus : "unknown")
  readonly property bool discharging: doctorData ? doctorData.discharging === true : false
  readonly property int failCount: doctorData ? Model.nonNegInt(doctorData.failCount) : 0
  readonly property int warnCount: doctorData ? Model.nonNegInt(doctorData.warnCount) : 0
  readonly property string severity: Model.severityTier(doctorData, gpuData, hasError)

  // ---------------------------------------------------------------------------
  // Internal Coordination State
  // ---------------------------------------------------------------------------
  property int _procSerial: 0
  property bool refreshPending: false

  property var _statusState: ({})
  property var _doctorState: ({})
  property var _ctlState: ({})
  property var _audioState: ({})
  property var _gpuState: ({})
  property var _profileListState: ({})
  property var _mutationState: ({})
  property var _readOnlyState: ({})

  // Daemon socket backoff & RPC queue state
  readonly property var _backoffStepsMs: [2000, 4000, 8000, 16000, 30000, 60000]
  property int _backoffIndex: 0
  property int _candidateIndex: 0
  property bool _subIntentionalClose: false
  property bool _subSubscribed: false
  property var _rpcQueue: []
  property var _rpcCurrent: null

  // Coalesced mutation queue & Phase 3 read-only JSON queue
  property var _mutationQueue: []
  property var _activeMutation: null
  property var _readOnlyQueue: []
  property var _activeReadOnly: null

  // ---------------------------------------------------------------------------
  // Settings & Panel Lifecycle Helpers
  // ---------------------------------------------------------------------------
  function syncSettings(s) {
    if (!s || typeof s !== "object") return
    var nextBin = typeof s.binary === "string" ? s.binary : binarySetting
    var nextDaemon = typeof s.useDaemon === "boolean" ? s.useDaemon : useDaemonSetting
    var nextRefresh = s.refreshSeconds !== undefined && s.refreshSeconds !== null
      ? Model.clampRefreshSeconds(s.refreshSeconds)
      : refreshSecondsSetting
    var nextLease = s.defaultLeaseMinutes !== undefined && s.defaultLeaseMinutes !== null
      ? Model.clampDefaultLeaseMinutes(s.defaultLeaseMinutes)
      : defaultLeaseMinutesSetting

    var binChanged = nextBin !== binarySetting
    var daemonChanged = nextDaemon !== useDaemonSetting

    if (binChanged) binarySetting = nextBin
    if (daemonChanged) useDaemonSetting = nextDaemon
    if (nextRefresh !== refreshSecondsSetting) refreshSecondsSetting = nextRefresh
    if (nextLease !== defaultLeaseMinutesSetting) defaultLeaseMinutesSetting = nextLease

    if (daemonChanged) {
      if (daemonEnabled && !sessionLocked) {
        _resetDaemonBackoff()
        _connectSubscriber()
      } else {
        _disconnectDaemon(false)
      }
    }

    if (binChanged) {
      legacyFallback = false
      scenesSupported = true
      scenesLoaded = false
      refreshAll(false)
    }
  }

  function registerPanel(panel) {
    if (!panel || _registeredPanels.indexOf(panel) !== -1) return
    var next = _registeredPanels.slice()
    next.push(panel)
    _registeredPanels = next
  }

  function unregisterPanel(panel) {
    var idx = _registeredPanels.indexOf(panel)
    if (idx === -1) return
    var next = _registeredPanels.slice()
    next.splice(idx, 1)
    _registeredPanels = next
  }

  function panelOpened() {
    var wasClosed = openPanelCount === 0
    openPanelCount += 1
    if (wasClosed) {
      refreshAll(false)
      if (!scenesLoaded && scenesSupported) refreshScenes(false)
      if (daemonEnabled && !sessionLocked) {
        if (daemonConnected) {
          pingDaemon()
          fetchRing(Model.MAX_RING_SAMPLES)
          fetchLeases()
          fetchPolicyStatus()
        } else {
          _resetDaemonBackoff()
          _connectSubscriber()
        }
      }
    }
  }

  function panelClosed() {
    openPanelCount = Math.max(0, openPanelCount - 1)
  }

  function summonPanel() {
    if (shell && typeof shell.summon === "function" && shell.summon("markgroves.prana")) return
    if (_registeredPanels.length > 0 && _registeredPanels[0] && typeof _registeredPanels[0].open === "function") {
      _registeredPanels[0].open()
    }
  }

  function hidePanel() {
    if (shell && typeof shell.hide === "function" && shell.hide("markgroves.prana")) return
    for (var i = 0; i < _registeredPanels.length; i++) {
      if (_registeredPanels[i] && typeof _registeredPanels[i].close === "function") {
        _registeredPanels[i].close()
      }
    }
  }

  function togglePanel() {
    if (shell && typeof shell.toggle === "function" && shell.toggle("markgroves.prana")) return
    if (_registeredPanels.length > 0 && _registeredPanels[0]) {
      var p = _registeredPanels[0]
      if (p.opened && typeof p.close === "function") p.close()
      else if (typeof p.open === "function") p.open()
    }
  }

  // ---------------------------------------------------------------------------
  // Pending & Optimistic State Helpers
  // ---------------------------------------------------------------------------
  function isControlPending(key) {
    return !!pendingControls[String(key || "")]
  }

  function optimisticValue(key, fallback) {
    var k = String(key || "")
    return Object.prototype.hasOwnProperty.call(optimisticOverrides, k)
      ? optimisticOverrides[k]
      : fallback
  }

  function _setControlPending(key, pending) {
    var k = String(key || "")
    if (!k) return
    var next = ({})
    for (var existing in pendingControls) {
      if (existing !== k) next[existing] = pendingControls[existing]
    }
    if (pending) next[k] = true
    pendingControls = next
  }

  function _setOptimistic(key, value) {
    var k = String(key || "")
    if (!k) return
    var next = ({})
    for (var existing in optimisticOverrides) next[existing] = optimisticOverrides[existing]
    next[k] = value
    optimisticOverrides = next
  }

  function _clearOptimistic(key) {
    var k = String(key || "")
    if (!k || !Object.prototype.hasOwnProperty.call(optimisticOverrides, k)) return
    var next = ({})
    for (var existing in optimisticOverrides) {
      if (existing !== k) next[existing] = optimisticOverrides[existing]
    }
    optimisticOverrides = next
  }

  function _clearAllOptimisticIfIdle() {
    if (_activeMutation || _mutationQueue.length > 0) return
    if (Object.keys(optimisticOverrides).length > 0) {
      optimisticOverrides = ({})
    }
  }

  function _hasQueuedKey(key) {
    if (!key) return false
    for (var i = 0; i < _mutationQueue.length; i++) {
      if (_mutationQueue[i] && _mutationQueue[i].key === key) return true
    }
    return false
  }

  function _hasQueuedOptimisticKey(optKey) {
    if (!optKey) return false
    for (var i = 0; i < _mutationQueue.length; i++) {
      if (_mutationQueue[i] && _mutationQueue[i].optimisticKey === optKey) return true
    }
    return false
  }

  // ---------------------------------------------------------------------------
  // Synchronized Process Runner Helpers (stdout + stderr + exit + 12s watchdog)
  // ---------------------------------------------------------------------------
  function _newProcState() {
    _procSerial += 1
    return {
      runId: _procSerial,
      active: true,
      exited: false,
      exitCode: 0,
      stdoutDone: false,
      stderrDone: false,
      stdoutText: "",
      stderrText: "",
      finalized: false,
      timedOut: false
    }
  }

  function _tryFinalizeProc(state, fallbackTimer, watchdogTimer, onDone) {
    if (!state || state.finalized) return true
    if (state.exited && state.stdoutDone && state.stderrDone) {
      state.finalized = true
      state.active = false
      if (fallbackTimer) fallbackTimer.stop()
      if (watchdogTimer) watchdogTimer.stop()
      onDone(state)
      return true
    }
    return false
  }

  function _fallbackFinalizeProc(state, outCollector, errCollector, watchdogTimer, onDone) {
    if (!state || state.finalized) return
    if (!state.stdoutDone && outCollector) state.stdoutText = String(outCollector.text || "")
    if (!state.stderrDone && errCollector) state.stderrText = String(errCollector.text || "")
    if (!state.exited) {
      state.exited = true
      state.exitCode = 127
    }
    state.finalized = true
    state.active = false
    if (watchdogTimer) watchdogTimer.stop()
    onDone(state)
  }

  function _timeoutProc(state, proc, fallbackTimer, onDone) {
    if (!state || state.finalized) return
    state.timedOut = true
    state.finalized = true
    state.active = false
    if (fallbackTimer) fallbackTimer.stop()
    try {
      proc.signal(15)
    } catch (e) {}
    proc.running = false
    onDone(state)
  }

  // ---------------------------------------------------------------------------
  // Status, Legacy Fallback, GPU Clients & Scenes Probes
  // ---------------------------------------------------------------------------
  function refreshAll(preserveControlError) {
    if (!preserveControlError) {
      controlErrorCode = 0
      controlErrorTag = ""
      controlErrorMessage = ""
      legacyFallback = false
    }
    if (legacyFallback) {
      refreshLegacy()
      return
    }
    if (statusProc.running) {
      refreshPending = true
      return
    }
    refreshPending = false
    _statusState = _newProcState()
    statusFallbackTimer.stop()
    statusWatchdogTimer.restart()
    statusProc.command = [root.pranaBinary, "status", "--json"]
    statusProc.running = true
  }

  function _finishStatusProc(state) {
    if (state.timedOut) {
      initialLoading = false
      errorKey = "error.timeout"
      errorDetail = ""
      refreshPending = false
      return
    }

    var parsed = Model.parseStatus(state.stdoutText)
    if (parsed) {
      initialLoading = false
      errorKey = ""
      errorDetail = ""
      doctorData = parsed.doctor
      ctlData = parsed.ctl
      audioData = parsed.audio

      if (parsed.gpu.clientsHydrated) {
        gpuData = parsed.gpu
      } else {
        var prevClients = gpuData && Array.isArray(gpuData.clients) ? gpuData.clients : []
        var existingClients = prevClients.length > parsed.gpu.totalClients
          ? prevClients.slice(0, parsed.gpu.totalClients)
          : prevClients
        gpuData = {
          present: parsed.gpu.present,
          dgpuStatus: parsed.gpu.dgpuStatus,
          powerControl: parsed.gpu.powerControl,
          unreadablePids: parsed.gpu.unreadablePids,
          clients: existingClients,
          totalClients: parsed.gpu.totalClients,
          overflowCount: existingClients.length > 0
            ? Math.max(0, parsed.gpu.totalClients - existingClients.length)
            : 0,
          clientsHydrated: false
        }
        if (openPanelCount > 0 && parsed.gpu.totalClients > 0) {
          refreshGpuClientsOnly()
        }
      }
      _clearAllOptimisticIfIdle()
    } else if (state.exitCode === 2 && (!state.stdoutText || state.stdoutText.trim().length === 0)) {
      legacyFallback = true
      refreshPending = false
      refreshLegacy()
      return
    } else if (state.stdoutText && state.stdoutText.trim().length > 0) {
      initialLoading = false
      errorKey = "error.invalidJson"
      errorDetail = Model.sanitizePlainText(state.stderrText, 140)
    } else if (state.exitCode !== 0) {
      initialLoading = false
      errorKey = "error.binaryMissing"
      errorDetail = Model.sanitizePlainText(state.stderrText, 140)
    } else {
      initialLoading = false
      errorKey = "error.invalidJson"
      errorDetail = Model.sanitizePlainText(state.stderrText, 140)
    }

    if (refreshPending) {
      refreshPending = false
      Qt.callLater(function() { root.refreshAll(true) })
    }
  }

  function refreshLegacy() {
    if (!doctorProc.running) {
      _doctorState = _newProcState()
      doctorFallbackTimer.stop()
      doctorProc.command = [root.pranaBinary, "doctor", "--json"]
      doctorProc.running = true
    }
    if (!ctlProc.running) {
      _ctlState = _newProcState()
      ctlFallbackTimer.stop()
      ctlProc.command = [root.pranaBinary, "ctl", "status", "--json"]
      ctlProc.running = true
    }
    if (!audioProc.running) {
      _audioState = _newProcState()
      audioFallbackTimer.stop()
      audioProc.command = [root.pranaBinary, "audio", "status", "--json"]
      audioProc.running = true
    }
    if (!gpuProc.running) {
      refreshGpuClientsOnly()
    }
  }

  function refreshGpuClientsOnly() {
    if (gpuProc.running) return
    _gpuState = _newProcState()
    gpuFallbackTimer.stop()
    gpuProc.command = [root.pranaBinary, "gpu", "clients", "--json"]
    gpuProc.running = true
  }

  function refreshScenes(force) {
    if (!force && (scenesLoaded || !scenesSupported)) return
    if (profileListProc.running) return
    var argv = Model.buildProfileListCommand(root.pranaBinary)
    if (!argv) return
    _profileListState = _newProcState()
    profileListFallbackTimer.stop()
    profileListWatchdogTimer.restart()
    profileListProc.command = argv
    profileListProc.running = true
  }

  function _finishProfileListProc(state) {
    if (state.timedOut) return
    if (state.exitCode === 2) {
      scenesSupported = false
      scenes = []
      scenesLoaded = false
      return
    }
    var parsed = Model.parseProfileList(state.stdoutText)
    if (parsed) {
      scenes = parsed.scenes
      scenesLoaded = true
      scenesSupported = true
    }
  }

  // ---------------------------------------------------------------------------
  // Native Quickshell.Io.Socket Daemon Client (Subscriber + Short-Lived RPC)
  // ---------------------------------------------------------------------------
  function _daemonCandidates() {
    return Model.resolveDaemonSocketPaths(
      Quickshell.env("XDG_RUNTIME_DIR"),
      Quickshell.env("XDG_STATE_HOME"),
      Quickshell.env("HOME")
    )
  }

  function _resetDaemonBackoff() {
    _backoffIndex = 0
    _candidateIndex = 0
    reconnectTimer.stop()
  }

  function _connectSubscriber() {
    if (!daemonEnabled || sessionLocked) return
    if (subSocket.connected) return
    var candidates = _daemonCandidates()
    if (candidates.length === 0) return
    if (_candidateIndex >= candidates.length) _candidateIndex = 0
    var targetPath = candidates[_candidateIndex]
    reconnectTimer.stop()
    _subIntentionalClose = false
    _subSubscribed = false
    daemonSocketPath = targetPath
    subSocket.path = targetPath
    subSocket.connected = true
  }

  function _disconnectDaemon(keepCached) {
    reconnectTimer.stop()
    _subIntentionalClose = true
    _subSubscribed = false
    if (subSocket.connected) subSocket.connected = false
    daemonConnected = false

    // Fail any in-flight or queued RPCs cleanly.
    var queued = _rpcQueue.slice()
    _rpcQueue = []
    if (_rpcCurrent && !_rpcCurrent.finished) {
      _finishCurrentRpc("", "daemon disconnected")
    } else {
      rpcTimeoutTimer.stop()
      if (rpcSocket.connected) rpcSocket.connected = false
    }
    for (var i = 0; i < queued.length; i++) {
      if (queued[i] && typeof queued[i].callback === "function") {
        try { queued[i].callback("", "daemon disconnected") } catch (e) {}
      }
    }

    if (!keepCached) {
      ringSamples = []
      wakeBursts = []
      leases = []
      policyStatus = null
    }
  }

  function _scheduleDaemonReconnect(rotateCandidate) {
    if (!daemonEnabled || sessionLocked || reconnectTimer.running) return
    var candidates = _daemonCandidates()
    if (candidates.length === 0) return
    if (rotateCandidate && candidates.length > 1 && (_candidateIndex + 1) < candidates.length) {
      _candidateIndex += 1
      reconnectTimer.interval = 50
      reconnectTimer.restart()
      return
    }
    _candidateIndex = 0
    var idx = Math.min(_backoffIndex, _backoffStepsMs.length - 1)
    var delay = _backoffStepsMs[idx]
    _backoffIndex = Math.min(_backoffIndex + 1, _backoffStepsMs.length - 1)
    reconnectTimer.interval = delay
    reconnectTimer.restart()
  }

  function _handleDaemonEventLine(line) {
    var ev = Model.parseDaemonEvent(line)
    if (!ev || ev.kind === "ignored") return

    if (ev.kind === "subscribe_ack") {
      _subSubscribed = true
      daemonConnected = true
      _backoffIndex = 0
      reconnectTimer.stop()
      pingDaemon()
      fetchLeases()
      fetchPolicyStatus()
      if (openPanelCount > 0) fetchRing(Model.MAX_RING_SAMPLES)
      return
    }

    if (ev.kind === "error") {
      if (!_subSubscribed) {
        _subIntentionalClose = false
        if (subSocket.connected) subSocket.connected = false
        _scheduleDaemonReconnect(true)
      }
      return
    }

    if (ev.kind !== "event") return

    lastDaemonEventType = ev.eventType
    if (ev.monotonicNs !== null && ev.monotonicNs > 0) {
      refMonotonicNs = ev.monotonicNs
      refWallMs = Date.now()
    }

    if (ev.eventType === "sample" && ev.sample) {
      daemonTickCount = Math.max(daemonTickCount + 1, ev.sample.sampleIndex)
      if (ev.sample.monotonicNs !== null && ev.sample.monotonicNs > 0) {
        refMonotonicNs = ev.sample.monotonicNs
        refWallMs = Date.now()
      }
      var keepFrom = ringSamples.length >= Model.MAX_RING_SAMPLES
        ? (ringSamples.length - Model.MAX_RING_SAMPLES + 1)
        : 0
      var nextRing = ringSamples.slice(keepFrom)
      nextRing.push(ev.sample)
      ringSamples = nextRing

      var merged = Model.mergeSampleIntoState(
        { doctor: doctorData, ctl: ctlData, audio: audioData, gpu: gpuData },
        ev.sample
      )
      doctorData = merged.doctor
      ctlData = merged.ctl
      audioData = merged.audio
      gpuData = merged.gpu
      initialLoading = false
      return
    }

    if (
      ev.eventType === "lease_created" ||
      ev.eventType === "lease_extended" ||
      ev.eventType === "lease_expired" ||
      ev.eventType === "lease_reverted" ||
      ev.eventType === "lease_committed"
    ) {
      fetchLeases()
      if (ev.eventType === "lease_expired" || ev.eventType === "lease_reverted") {
        refreshAll(true)
      }
      return
    }

    if (ev.eventType === "dgpu_wake_burst") {
      if (ev.wakeBurst) {
        var bKeep = wakeBursts.length >= Model.MAX_FINDINGS
          ? (wakeBursts.length - Model.MAX_FINDINGS + 1)
          : 0
        var nextBursts = wakeBursts.slice(bKeep)
        nextBursts.push(ev.wakeBurst)
        wakeBursts = nextBursts
      }
      return
    }

    if (
      ev.eventType === "ac_changed" ||
      ev.eventType === "thermal_clamp_changed" ||
      ev.eventType === "ppd_drift_changed"
    ) {
      refreshAll(true)
      return
    }

    if (ev.eventType === "policy_bundle_triggered") {
      fetchPolicyStatus()
      fetchLeases()
      return
    }
  }

  function _enqueueDaemonRpc(payload, callback) {
    if (!payload) {
      if (typeof callback === "function") callback("", "invalid rpc payload")
      return
    }
    _rpcQueue.push({ payload: payload, callback: callback || null })
    if (!_rpcCurrent) _drainRpcQueue()
  }

  function _drainRpcQueue() {
    if (_rpcCurrent || _rpcQueue.length === 0) return
    var next = _rpcQueue.shift()
    var sockPath = daemonSocketPath
    if (!sockPath) {
      var candidates = _daemonCandidates()
      sockPath = candidates.length > 0 ? candidates[0] : ""
    }
    if (!sockPath) {
      if (typeof next.callback === "function") next.callback("", "no daemon socket path")
      if (_rpcQueue.length > 0) Qt.callLater(root._drainRpcQueue)
      return
    }
    _rpcCurrent = {
      payload: next.payload,
      callback: next.callback,
      gotReply: false,
      finished: false
    }
    rpcTimeoutTimer.restart()
    rpcSocket.path = sockPath
    rpcSocket.connected = true
  }

  function _finishCurrentRpc(line, err) {
    var cur = _rpcCurrent
    if (!cur || cur.finished) return
    cur.finished = true
    _rpcCurrent = null
    rpcTimeoutTimer.stop()
    if (rpcSocket.connected) rpcSocket.connected = false
    if (typeof cur.callback === "function") {
      try {
        cur.callback(line || "", err || null)
      } catch (e) {
        console.warn("prana daemon rpc callback failed:", e)
      }
    }
    if (_rpcQueue.length > 0) Qt.callLater(root._drainRpcQueue)
  }

  function pingDaemon() {
    _enqueueDaemonRpc(Model.buildDaemonPingRpc(), function(line, err) {
      if (err) return
      var data = Model.safeJsonParse(line, Model.MAX_DAEMON_JSON_BYTES)
      if (!data || data.ok !== true) return
      if (typeof data.tick_count === "number") {
        root.daemonTickCount = Model.nonNegInt(data.tick_count)
      }
      if (typeof data.now_ns === "number" && isFinite(data.now_ns) && data.now_ns > 0) {
        root.refMonotonicNs = data.now_ns
        root.refWallMs = Date.now()
      }
    })
  }

  function fetchRing(limit) {
    _enqueueDaemonRpc(Model.buildDaemonRingRpc(limit || Model.MAX_RING_SAMPLES), function(line, err) {
      if (err) return
      var parsed = Model.parseDaemonRing(line)
      if (!parsed) return
      root.ringSamples = parsed.samples
      root.wakeBursts = parsed.wakeBursts
    })
  }

  function fetchLeases() {
    _enqueueDaemonRpc(Model.buildDaemonLeasesRpc(), function(line, err) {
      if (err) return
      var parsed = Model.parseDaemonLeases(line)
      if (!parsed) return
      root.leases = parsed.leases
    })
  }

  function fetchPolicyStatus() {
    _enqueueDaemonRpc(Model.buildDaemonPolicyStatusRpc(), function(line, err) {
      if (err) return
      var parsed = Model.parseDaemonPolicyStatus(line)
      if (!parsed) return
      root.policyStatus = parsed
    })
  }

  // ---------------------------------------------------------------------------
  // Coalesced Write Queue & Phase 3 Extension Hooks
  // ---------------------------------------------------------------------------
  // Phase 3 Extension Hook: coalesced mutation queue accepting either a CLI
  // `argv` array or a daemon `rpcPayload` NDJSON line. Repeated queued writes
  // for the same `key` coalesce in-place so rapid clicks never backlog.
  // Spec fields: { key, argv, rpcPayload, optimisticKey, optimisticValue,
  //                isProfileApply, sceneName, onComplete }
  function runMutation(spec) {
    if (!spec || typeof spec !== "object") return false
    var hasArgv = Array.isArray(spec.argv) && spec.argv.length > 0
    var hasRpc = typeof spec.rpcPayload === "string" && spec.rpcPayload.length > 0
    if (!hasArgv && !hasRpc) return false

    var key = String(spec.key || "")
    controlErrorCode = 0
    controlErrorTag = ""
    controlErrorMessage = ""

    if (spec.optimisticKey) {
      _setOptimistic(spec.optimisticKey, spec.optimisticValue)
    }
    if (key) {
      _setControlPending(key, true)
    }

    var replaced = false
    if (key) {
      for (var i = 0; i < _mutationQueue.length; i++) {
        if (_mutationQueue[i] && _mutationQueue[i].key === key) {
          var prev = _mutationQueue[i]
          _mutationQueue[i] = spec
          replaced = true
          if (prev && typeof prev.onComplete === "function") {
            try { prev.onComplete({ ok: false, coalesced: true }) } catch (e) {}
          }
          break
        }
      }
    }
    if (!replaced) _mutationQueue.push(spec)
    if (!_activeMutation) _drainMutationQueue()
    return true
  }

  function _drainMutationQueue() {
    if (_activeMutation || _mutationQueue.length === 0) return
    var spec = _mutationQueue.shift()
    _activeMutation = spec

    if (typeof spec.rpcPayload === "string" && spec.rpcPayload.length > 0) {
      _enqueueDaemonRpc(spec.rpcPayload, function(line, err) {
        var data = err ? null : Model.safeJsonParse(line, Model.MAX_DAEMON_JSON_BYTES)
        var ok = !err && !!(data && data.ok === true)
        if (!ok) {
          root.controlErrorCode = 1
          root.controlErrorTag = err ? "DAEMON_RPC" : "LEASE_ERROR"
          root.controlErrorMessage = Model.sanitizePlainText(
            (data && data.error) || err || "daemon request failed",
            140
          )
          if (spec.optimisticKey && !root._hasQueuedOptimisticKey(spec.optimisticKey)) {
            root._clearOptimistic(spec.optimisticKey)
          }
        } else {
          root.controlErrorCode = 0
          root.controlErrorTag = ""
          root.controlErrorMessage = ""
          root.fetchLeases()
          root.refreshAll(true)
        }
        if (spec.key && !root._hasQueuedKey(spec.key)) {
          root._setControlPending(spec.key, false)
        }
        root._activeMutation = null
        if (typeof spec.onComplete === "function") {
          try { spec.onComplete({ ok: ok, data: data, error: err || null }) } catch (e) {}
        }
        Qt.callLater(root._drainMutationQueue)
      })
      return
    }

    _mutationState = _newProcState()
    mutationFallbackTimer.stop()
    mutationWatchdogTimer.restart()
    mutationProc.command = spec.argv
    mutationProc.running = true
  }

  function _finishMutationProc(state) {
    var spec = _activeMutation
    var ok = false
    var result = null

    if (state.timedOut) {
      controlErrorCode = 124
      controlErrorTag = "TIMEOUT"
      controlErrorMessage = ""
      if (spec && spec.optimisticKey && !_hasQueuedOptimisticKey(spec.optimisticKey)) {
        _clearOptimistic(spec.optimisticKey)
      }
    } else if (spec && spec.isProfileApply) {
      result = Model.parseProfileApplyResult(state.stdoutText, state.exitCode)
      if (result && result.ok) {
        ok = true
        activeSceneName = result.name || spec.sceneName || ""
        controlErrorCode = 0
        controlErrorTag = ""
        controlErrorMessage = ""
        if (result.leaseMode && daemonConnected) fetchLeases()
      } else if (result) {
        controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
        controlErrorTag = result.code || "APPLY_FAILED"
        controlErrorMessage = result.message
      } else if (state.exitCode !== 0) {
        controlErrorCode = state.exitCode
        controlErrorTag = ""
        controlErrorMessage = Model.sanitizePlainText(state.stderrText, 140)
      } else {
        ok = true
        activeSceneName = spec.sceneName || ""
        controlErrorCode = 0
        controlErrorTag = ""
        controlErrorMessage = ""
      }
    } else {
      var parsedErr = Model.parseControlError(state.stdoutText, state.exitCode || 1)
      if (state.exitCode !== 0 || parsedErr) {
        controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
        controlErrorTag = parsedErr ? parsedErr.code : ""
        controlErrorMessage = parsedErr
          ? parsedErr.message
          : Model.sanitizePlainText(state.stderrText, 140)
        if (spec && spec.optimisticKey && !_hasQueuedOptimisticKey(spec.optimisticKey)) {
          _clearOptimistic(spec.optimisticKey)
        }
      } else {
        ok = true
        controlErrorCode = 0
        controlErrorTag = ""
        controlErrorMessage = ""
      }
    }

    if (spec && spec.key && !_hasQueuedKey(spec.key)) {
      _setControlPending(spec.key, false)
    }
    _activeMutation = null
    if (spec && typeof spec.onComplete === "function") {
      try { spec.onComplete({ ok: ok, result: result, exitCode: state.exitCode, timedOut: state.timedOut }) } catch (e) {}
    }

    refreshAll(true)
    Qt.callLater(root._drainMutationQueue)
  }

  // Phase 3 Extension Hook: bounded async read-only `prana <args...>` JSON runner
  // with stdout/stderr/exit synchronization and a 12-second watchdog.
  function runReadOnlyJson(args, callback) {
    if (!Array.isArray(args)) {
      if (typeof callback === "function") callback(null, "invalid arguments")
      return false
    }
    var cleanArgs = []
    for (var i = 0; i < args.length; i++) {
      if (typeof args[i] !== "string" || args[i].indexOf("\u0000") !== -1) {
        if (typeof callback === "function") callback(null, "invalid argument")
        return false
      }
      cleanArgs.push(args[i])
    }
    _readOnlyQueue.push({
      argv: [root.pranaBinary].concat(cleanArgs),
      callback: typeof callback === "function" ? callback : null
    })
    if (!_activeReadOnly) _drainReadOnlyQueue()
    return true
  }

  function _drainReadOnlyQueue() {
    if (_activeReadOnly || _readOnlyQueue.length === 0) return
    var req = _readOnlyQueue.shift()
    _activeReadOnly = req
    _readOnlyState = _newProcState()
    readOnlyFallbackTimer.stop()
    readOnlyWatchdogTimer.restart()
    readOnlyJsonProc.command = req.argv
    readOnlyJsonProc.running = true
  }

  function _finishReadOnlyProc(state) {
    var req = _activeReadOnly
    _activeReadOnly = null
    if (req && req.callback) {
      var parsed = state.timedOut ? null : Model.safeJsonParse(state.stdoutText)
      var err = null
      if (state.timedOut) {
        err = "timeout"
      } else if (state.exitCode !== 0) {
        err = Model.sanitizePlainText(state.stderrText || ("exit " + state.exitCode), 140)
      } else if (!parsed) {
        err = "invalid json"
      }
      try { req.callback(parsed, err) } catch (e) { console.warn("prana readOnlyJson callback failed:", e) }
    }
    Qt.callLater(root._drainReadOnlyQueue)
  }

  // Phase 3 Extension Hook: launch an interactive prana command in Omarchy's
  // floating terminal without shell interpolation.
  function launchTerminalCommand(args) {
    if (!Array.isArray(args)) return false
    var cleanArgs = []
    for (var i = 0; i < args.length; i++) {
      if (typeof args[i] !== "string" || args[i].indexOf("\u0000") !== -1) return false
      cleanArgs.push(args[i])
    }
    Util.execArgv(["omarchy-launch-terminal", "--", root.pranaBinary].concat(cleanArgs))
    return true
  }

  // Phase 3 Extension Hook: show an in-process Omarchy OSD notification via IpcRegistry.
  function showOsd(icon, message) {
    return IpcRegistry.call("osd", "show", [JSON.stringify({
      icon: String(icon || ""),
      message: Model.sanitizePlainText(message, 80),
      duration: 1500
    })])
  }

  // ---------------------------------------------------------------------------
  // High-Level Hardware Control, Scene & Lease Actions
  // ---------------------------------------------------------------------------
  function setPreset(preset, ttlMinutes) {
    if (!Model.ALLOWED_PRESETS[preset]) return false
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc("preset", preset, Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: "preset",
        rpcPayload: rpc,
        optimisticKey: "preset",
        optimisticValue: preset
      })
    }
    var argv = Model.buildPresetCommand(root.pranaBinary, preset)
    if (!argv) return false
    return runMutation({
      key: "preset",
      argv: argv,
      optimisticKey: "preset",
      optimisticValue: preset
    })
  }

  function setProfile(profile, ttlMinutes) {
    if (!Model.ALLOWED_PROFILES[profile]) return false
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc("platform_profile", profile, Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: "profile",
        rpcPayload: rpc,
        optimisticKey: "profile",
        optimisticValue: profile
      })
    }
    var argv = Model.buildProfileCommand(root.pranaBinary, profile)
    if (!argv) return false
    return runMutation({
      key: "profile",
      argv: argv,
      optimisticKey: "profile",
      optimisticValue: profile
    })
  }

  function setToggle(knobCliName, canonicalKey, enabled, ttlMinutes) {
    var targetEnabled = enabled === true
    var cKey = canonicalKey || (
      knobCliName === "conservation" ? "conservation_mode"
      : knobCliName === "camera" ? "camera_power"
      : knobCliName === "fn-lock" ? "fn_lock"
      : knobCliName === "usb-charging" ? "usb_charging"
      : ""
    )
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc(cKey, targetEnabled ? "on" : "off", Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: cKey,
        rpcPayload: rpc,
        optimisticKey: cKey,
        optimisticValue: targetEnabled
      })
    }
    var argv = Model.buildToggleCommand(root.pranaBinary, knobCliName, targetEnabled)
    if (!argv) return false
    return runMutation({
      key: cKey || knobCliName,
      argv: argv,
      optimisticKey: cKey || knobCliName,
      optimisticValue: targetEnabled
    })
  }

  function setKbdLevel(level, maxLevel, ttlMinutes) {
    var argv = Model.buildKbdCommand(root.pranaBinary, level, maxLevel)
    if (!argv) return false
    var cleanLevel = parseInt(String(level), 10)
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc("kbd_backlight", String(cleanLevel), Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: "kbd_backlight",
        rpcPayload: rpc,
        optimisticKey: "kbd_backlight",
        optimisticValue: cleanLevel
      })
    }
    return runMutation({
      key: "kbd_backlight",
      argv: argv,
      optimisticKey: "kbd_backlight",
      optimisticValue: cleanLevel
    })
  }

  function setChargeThreshold(kind, percent, ttlMinutes) {
    var argv = Model.buildChargeThresholdCommand(root.pranaBinary, kind, percent)
    if (!argv) return false
    var canonicalKey = kind === "start"
      ? "charge_control_start_threshold"
      : "charge_control_end_threshold"
    var cleanPct = parseInt(String(percent), 10)
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc(canonicalKey, String(cleanPct), Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: canonicalKey,
        rpcPayload: rpc,
        optimisticKey: canonicalKey,
        optimisticValue: cleanPct
      })
    }
    return runMutation({
      key: canonicalKey,
      argv: argv,
      optimisticKey: canonicalKey,
      optimisticValue: cleanPct
    })
  }

  function setAudioMode(mode) {
    var argv = Model.buildAudioModeCommand(root.pranaBinary, mode)
    if (!argv) return false
    return runMutation({
      key: "audio_mode",
      argv: argv,
      optimisticKey: "audio_mode",
      optimisticValue: mode
    })
  }

  function applyScene(sceneName, ttlMinutes) {
    if (!Model.isValidSceneName(sceneName)) return false
    var matchedScene = null
    for (var i = 0; i < scenes.length; i++) {
      if (scenes[i] && scenes[i].name === sceneName) {
        matchedScene = scenes[i]
        break
      }
    }
    var ttl = Number(ttlMinutes) || 0
    var ttlMs = (ttl > 0 && daemonConnected && matchedScene && matchedScene.supportsTtl)
      ? Math.round(ttl * 60000)
      : 0
    var argv = Model.buildProfileApplyCommand(root.pranaBinary, sceneName, ttlMs)
    if (!argv) return false
    return runMutation({
      key: "scene:" + sceneName,
      argv: argv,
      isProfileApply: true,
      sceneName: sceneName
    })
  }

  function cyclePreset(ttlMinutes) {
    var current = optimisticValue("preset", ctlData && ctlData.activePreset ? ctlData.activePreset : "")
    var next = Model.nextPreset(current)
    setPreset(next, ttlMinutes)
    return next
  }

  function extendLease(id, extraMinutes) {
    var mins = typeof extraMinutes === "number" && isFinite(extraMinutes) && extraMinutes > 0
      ? extraMinutes
      : 15
    var rpc = Model.buildDaemonLeaseExtendRpc(id, Math.round(mins * 60000))
    if (!rpc) return false
    return runMutation({
      key: "lease:" + String(id),
      rpcPayload: rpc
    })
  }

  function commitLease(id) {
    var rpc = Model.buildDaemonLeaseCommitRpc(id)
    if (!rpc) return false
    return runMutation({
      key: "lease:" + String(id),
      rpcPayload: rpc
    })
  }

  function revertLease(id) {
    var rpc = Model.buildDaemonLeaseRevertRpc(id)
    if (!rpc) return false
    return runMutation({
      key: "lease:" + String(id),
      rpcPayload: rpc
    })
  }

  function reloadPolicy() {
    var rpc = Model.buildDaemonPolicyReloadRpc()
    if (!rpc) return false
    _setControlPending("policy_reload", true)
    _enqueueDaemonRpc(rpc, function(line, err) {
      root._setControlPending("policy_reload", false)
      var parsed = err ? null : Model.parseDaemonPolicyReload(line)
      if (err || !parsed) {
        root.controlErrorCode = 1
        root.controlErrorTag = "POLICY_RELOAD"
        root.controlErrorMessage = Model.sanitizePlainText(err || "policy reload failed", 140)
      } else if (parsed.loadError) {
        root.controlErrorCode = 1
        root.controlErrorTag = "POLICY_LOAD"
        root.controlErrorMessage = parsed.loadError
      } else {
        root.controlErrorCode = 0
        root.controlErrorTag = ""
        root.controlErrorMessage = ""
      }
      root.fetchPolicyStatus()
    })
    return true
  }

  function ipcStateJson() {
    return Model.buildIpcStateJson(
      doctorData,
      ctlData,
      audioData,
      gpuData,
      hasError,
      legacyFallback,
      {
        daemonConnected: daemonConnected,
        activeLeaseCount: Array.isArray(leases) ? leases.length : 0
      }
    )
  }

  // ---------------------------------------------------------------------------
  // Lifecycle & Session-Lock Handling
  // ---------------------------------------------------------------------------
  onSessionLockedChanged: {
    if (sessionLocked) {
      _disconnectDaemon(true)
    } else {
      if (daemonEnabled) {
        _resetDaemonBackoff()
        _connectSubscriber()
      }
      if (openPanelCount > 0) refreshAll(true)
    }
  }

  Component.onCompleted: {
    refreshAll(false)
    if (daemonEnabled && !sessionLocked) _connectSubscriber()
  }

  Component.onDestruction: {
    _disconnectDaemon(true)
  }

  // ---------------------------------------------------------------------------
  // ShellIpc (strictly zero custom properties inside ShellIpc)
  // ---------------------------------------------------------------------------
  ShellIpc {
    id: pranaIpc
    target: "markgroves.prana"

    function refresh(): void { root.refreshAll(true) }
    function state(): string { return root.ipcStateJson() }
    function open(): void { root.summonPanel() }
    function close(): void { root.hidePanel() }
    function toggle(): void { root.togglePanel() }
  }

  // ---------------------------------------------------------------------------
  // Timers
  // ---------------------------------------------------------------------------
  // Live CLI refresh while a panel is open and the daemon socket is unavailable.
  Timer {
    id: openRefreshTimer
    interval: 5000
    repeat: true
    running: root.openPanelCount > 0 && !root.sessionLocked && !root.daemonConnected
    onTriggered: root.refreshAll(true)
  }

  // Optional opt-in background CLI refresh when daemon is unavailable.
  Timer {
    id: bgRefreshTimer
    interval: Math.max(10, root.refreshSeconds) * 1000
    repeat: true
    running: root.refreshSeconds > 0 && root.openPanelCount === 0 && !root.sessionLocked && !root.daemonConnected
    onTriggered: root.refreshAll(true)
  }

  // Bounded exponential backoff reconnect timer for the daemon subscriber socket.
  Timer {
    id: reconnectTimer
    interval: 2000
    repeat: false
    onTriggered: root._connectSubscriber()
  }

  // ---------------------------------------------------------------------------
  // Native Quickshell.Io.Socket Daemon Transports
  // ---------------------------------------------------------------------------
  Socket {
    id: subSocket
    parser: SplitParser {
      onRead: function(line) {
        root._handleDaemonEventLine(line)
      }
    }
    onConnectedChanged: {
      if (connected) {
        var payload = Model.buildDaemonSubscribeRpc([])
        if (payload) {
          write(payload)
          flush()
        }
      } else {
        var wasSubscribed = root._subSubscribed
        root._subSubscribed = false
        root.daemonConnected = false
        if (!root._subIntentionalClose) {
          root._scheduleDaemonReconnect(!wasSubscribed)
        }
      }
    }
    onError: function(err) {
      var wasSubscribed = root._subSubscribed
      root._subSubscribed = false
      root.daemonConnected = false
      if (connected) {
        root._subIntentionalClose = true
        connected = false
      }
      root._subIntentionalClose = false
      if (!root.sessionLocked && root.daemonEnabled) {
        root._scheduleDaemonReconnect(!wasSubscribed)
      }
    }
  }

  Socket {
    id: rpcSocket
    parser: SplitParser {
      onRead: function(line) {
        if (!root._rpcCurrent || root._rpcCurrent.finished || root._rpcCurrent.gotReply) return
        root._rpcCurrent.gotReply = true
        root._finishCurrentRpc(String(line || ""), null)
      }
    }
    onConnectedChanged: {
      if (connected) {
        if (root._rpcCurrent && !root._rpcCurrent.finished) {
          write(root._rpcCurrent.payload)
          flush()
        } else {
          connected = false
        }
      } else if (root._rpcCurrent && !root._rpcCurrent.finished && !root._rpcCurrent.gotReply) {
        root._finishCurrentRpc("", "daemon connection closed")
      }
    }
    onError: function(err) {
      if (root._rpcCurrent && !root._rpcCurrent.finished) {
        root._finishCurrentRpc("", "daemon socket error")
      }
    }
  }

  Timer {
    id: rpcTimeoutTimer
    interval: 2500
    repeat: false
    onTriggered: {
      if (root._rpcCurrent && !root._rpcCurrent.finished) {
        root._finishCurrentRpc("", "daemon rpc timeout")
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Synchronized Subprocesses (stdout + stderr + exit + 12s watchdog)
  // ---------------------------------------------------------------------------

  // Primary v2 atomic status probe (`prana status --json`).
  Process {
    id: statusProc
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._statusState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)
      }
    }
    stderr: StdioCollector {
      id: statusStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._statusState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._statusState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)) {
        statusFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      if (!running && root._statusState && root._statusState.active && !root._statusState.finalized && !root._statusState.exited) {
        statusFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: statusFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._statusState, statusStdout, statusStderr, statusWatchdogTimer, root._finishStatusProc)
  }

  Timer {
    id: statusWatchdogTimer
    interval: 12000
    repeat: false
    onTriggered: root._timeoutProc(root._statusState, statusProc, statusFallbackTimer, root._finishStatusProc)
  }

  // Legacy 4-probe fallback (used automatically when older `prana` exits 2).
  Process {
    id: doctorProc
    stdout: StdioCollector {
      id: doctorStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._doctorState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, doctorFallbackTimer, null, function(s) {
          root.initialLoading = false
          var parsed = Model.parseDoctor(s.stdoutText)
          if (parsed) {
            root.doctorData = parsed
            root.errorKey = ""
            root.errorDetail = ""
            root._clearAllOptimisticIfIdle()
          } else if (s.stdoutText && s.stdoutText.trim().length > 0) {
            root.errorKey = "error.invalidJson"
            root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
          } else if (s.exitCode !== 0) {
            root.errorKey = "error.binaryMissing"
            root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
          }
        })
      }
    }
    stderr: StdioCollector {
      id: doctorStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._doctorState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, doctorFallbackTimer, null, function(s) {
          root.initialLoading = false
          var parsed = Model.parseDoctor(s.stdoutText)
          if (parsed) {
            root.doctorData = parsed
            root.errorKey = ""
            root.errorDetail = ""
            root._clearAllOptimisticIfIdle()
          } else if (s.stdoutText && s.stdoutText.trim().length > 0) {
            root.errorKey = "error.invalidJson"
            root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
          } else if (s.exitCode !== 0) {
            root.errorKey = "error.binaryMissing"
            root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
          }
        })
      }
    }
    onExited: function(exitCode) {
      var st = root._doctorState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      var done = root._tryFinalizeProc(st, doctorFallbackTimer, null, function(s) {
        root.initialLoading = false
        var parsed = Model.parseDoctor(s.stdoutText)
        if (parsed) {
          root.doctorData = parsed
          root.errorKey = ""
          root.errorDetail = ""
          root._clearAllOptimisticIfIdle()
        } else if (s.stdoutText && s.stdoutText.trim().length > 0) {
          root.errorKey = "error.invalidJson"
          root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
        } else if (s.exitCode !== 0) {
          root.errorKey = "error.binaryMissing"
          root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
        }
      })
      if (!done) doctorFallbackTimer.restart()
    }
    onRunningChanged: {
      if (!running && root._doctorState && root._doctorState.active && !root._doctorState.finalized && !root._doctorState.exited) {
        doctorFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: doctorFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._doctorState, doctorStdout, doctorStderr, null, function(s) {
      root.initialLoading = false
      var parsed = Model.parseDoctor(s.stdoutText)
      if (parsed) {
        root.doctorData = parsed
        root.errorKey = ""
        root.errorDetail = ""
        root._clearAllOptimisticIfIdle()
      } else if (s.stdoutText && s.stdoutText.trim().length > 0) {
        root.errorKey = "error.invalidJson"
        root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
      } else if (s.exitCode !== 0) {
        root.errorKey = "error.binaryMissing"
        root.errorDetail = Model.sanitizePlainText(s.stderrText, 140)
      }
    })
  }

  Process {
    id: ctlProc
    stdout: StdioCollector {
      id: ctlStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._ctlState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, ctlFallbackTimer, null, function(s) {
          var parsed = Model.parseCtlStatus(s.stdoutText)
          if (parsed) root.ctlData = parsed
        })
      }
    }
    stderr: StdioCollector {
      id: ctlStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._ctlState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, ctlFallbackTimer, null, function(s) {
          var parsed = Model.parseCtlStatus(s.stdoutText)
          if (parsed) root.ctlData = parsed
        })
      }
    }
    onExited: function(exitCode) {
      var st = root._ctlState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      var done = root._tryFinalizeProc(st, ctlFallbackTimer, null, function(s) {
        var parsed = Model.parseCtlStatus(s.stdoutText)
        if (parsed) root.ctlData = parsed
      })
      if (!done) ctlFallbackTimer.restart()
    }
  }

  Timer {
    id: ctlFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._ctlState, ctlStdout, ctlStderr, null, function(s) {
      var parsed = Model.parseCtlStatus(s.stdoutText)
      if (parsed) root.ctlData = parsed
    })
  }

  Process {
    id: audioProc
    stdout: StdioCollector {
      id: audioStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._audioState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, audioFallbackTimer, null, function(s) {
          var parsed = Model.parseAudioStatus(s.stdoutText)
          if (parsed) root.audioData = parsed
        })
      }
    }
    stderr: StdioCollector {
      id: audioStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._audioState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, audioFallbackTimer, null, function(s) {
          var parsed = Model.parseAudioStatus(s.stdoutText)
          if (parsed) root.audioData = parsed
        })
      }
    }
    onExited: function(exitCode) {
      var st = root._audioState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      var done = root._tryFinalizeProc(st, audioFallbackTimer, null, function(s) {
        var parsed = Model.parseAudioStatus(s.stdoutText)
        if (parsed) root.audioData = parsed
      })
      if (!done) audioFallbackTimer.restart()
    }
  }

  Timer {
    id: audioFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._audioState, audioStdout, audioStderr, null, function(s) {
      var parsed = Model.parseAudioStatus(s.stdoutText)
      if (parsed) root.audioData = parsed
    })
  }

  function _finishGpuProc(s) {
    var parsed = Model.parseGpuClients(s.stdoutText)
    if (!parsed) return
    if (root.gpuData) {
      if (!parsed.powerControl && root.gpuData.powerControl) {
        parsed.powerControl = root.gpuData.powerControl
      }
      if (parsed.unreadablePids === 0 && root.gpuData.unreadablePids > 0) {
        parsed.unreadablePids = root.gpuData.unreadablePids
      }
    }
    root.gpuData = parsed
  }

  Process {
    id: gpuProc
    stdout: StdioCollector {
      id: gpuStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._gpuState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, gpuFallbackTimer, null, root._finishGpuProc)
      }
    }
    stderr: StdioCollector {
      id: gpuStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._gpuState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, gpuFallbackTimer, null, root._finishGpuProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._gpuState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, gpuFallbackTimer, null, root._finishGpuProc)) {
        gpuFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: gpuFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._gpuState, gpuStdout, gpuStderr, null, root._finishGpuProc)
  }

  // Scene discovery (`prana profile list --json`).
  Process {
    id: profileListProc
    stdout: StdioCollector {
      id: profileListStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._profileListState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)
      }
    }
    stderr: StdioCollector {
      id: profileListStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._profileListState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._profileListState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)) {
        profileListFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      if (!running && root._profileListState && root._profileListState.active && !root._profileListState.finalized && !root._profileListState.exited) {
        profileListFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: profileListFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._profileListState, profileListStdout, profileListStderr, profileListWatchdogTimer, root._finishProfileListProc)
  }

  Timer {
    id: profileListWatchdogTimer
    interval: 12000
    repeat: false
    onTriggered: root._timeoutProc(root._profileListState, profileListProc, profileListFallbackTimer, root._finishProfileListProc)
  }

  // Serialized, coalesced CLI mutation runner (`ctl`, `audio set`, `profile apply`).
  Process {
    id: mutationProc
    stdout: StdioCollector {
      id: mutationStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._mutationState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)
      }
    }
    stderr: StdioCollector {
      id: mutationStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._mutationState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._mutationState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)) {
        mutationFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      if (!running && root._mutationState && root._mutationState.active && !root._mutationState.finalized && !root._mutationState.exited) {
        mutationFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: mutationFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._mutationState, mutationStdout, mutationStderr, mutationWatchdogTimer, root._finishMutationProc)
  }

  Timer {
    id: mutationWatchdogTimer
    interval: 12000
    repeat: false
    onTriggered: root._timeoutProc(root._mutationState, mutationProc, mutationFallbackTimer, root._finishMutationProc)
  }

  // Phase 3 Extension Hook: queued read-only JSON subprocess runner.
  Process {
    id: readOnlyJsonProc
    stdout: StdioCollector {
      id: readOnlyStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._readOnlyState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)
      }
    }
    stderr: StdioCollector {
      id: readOnlyStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._readOnlyState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._readOnlyState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)) {
        readOnlyFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      if (!running && root._readOnlyState && root._readOnlyState.active && !root._readOnlyState.finalized && !root._readOnlyState.exited) {
        readOnlyFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: readOnlyFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._readOnlyState, readOnlyStdout, readOnlyStderr, readOnlyWatchdogTimer, root._finishReadOnlyProc)
  }

  Timer {
    id: readOnlyWatchdogTimer
    interval: 12000
    repeat: false
    onTriggered: root._timeoutProc(root._readOnlyState, readOnlyJsonProc, readOnlyFallbackTimer, root._finishReadOnlyProc)
  }
}
