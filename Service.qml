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

  // Phase 3 capability, triage, audio v3, display & bundle state
  property string pranaVersion: ""
  property bool supportsV3: true
  property bool fixSupported: true
  property bool audioV3Supported: true
  property bool displaySupported: true
  property var explainData: null
  property bool explainLoading: false
  property bool explainLoaded: false
  property double _explainLastFetchMs: 0
  property var audioHealthData: null
  property var audioBtData: null
  property var audioListData: null
  property var displayData: null
  property string lastBundlePath: ""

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
    readOnlyJsonProc.running ||
    textCmdProc.running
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
  property var _textCmdState: ({})

  // Daemon socket backoff & RPC queue state
  readonly property var _backoffStepsMs: [2000, 4000, 8000, 16000, 30000, 60000]
  property int _backoffIndex: 0
  property int _candidateIndex: 0
  property bool _destroying: false
  property bool _subConnecting: false
  property bool _subIntentionalClose: false
  property bool _subSubscribed: false
  property int _rpcSerial: 0
  property var _rpcQueue: []
  property var _rpcCurrent: null

  // Coalesced mutation queue & Phase 3 read-only JSON / text queues
  property var _mutationQueue: []
  property var _activeMutation: null
  property var _readOnlyQueue: []
  property var _activeReadOnly: null
  property var _textCmdQueue: []
  property var _activeTextCmd: null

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
      pranaVersion = ""
      supportsV3 = true
      fixSupported = true
      audioV3Supported = true
      displaySupported = true
      explainLoaded = false
      explainLoading = false
      _explainLastFetchMs = 0
      explainData = null
      audioHealthData = null
      audioBtData = null
      audioListData = null
      displayData = null
      probeVersion()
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
      refreshAudioV3(false)
      refreshDisplay(false)
      if (doctorData && (
        doctorData.warnCount > 0 ||
        doctorData.failCount > 0 ||
        (Array.isArray(doctorData.findings) && doctorData.findings.length > 0)
      )) {
        refreshExplain(false)
      }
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

  function _tryFinalizeProc(state, expectedRunId, fallbackTimer, watchdogTimer, onDone) {
    if (!state || state.finalized || !state.active) return true
    if (expectedRunId !== undefined && state.runId !== expectedRunId) return true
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

  function _fallbackFinalizeProc(state, expectedRunId, outCollector, errCollector, watchdogTimer, onDone) {
    if (!state || state.finalized || !state.active) return
    if (expectedRunId !== undefined && state.runId !== expectedRunId) return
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

  function _timeoutProc(state, expectedRunId, proc, fallbackTimer, onDone) {
    if (!state || state.finalized || !state.active) return
    if (expectedRunId !== undefined && state.runId !== expectedRunId) return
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
    var st = _newProcState()
    _statusState = st
    statusProc.activeRunId = st.runId
    statusFallbackTimer.stop()
    statusWatchdogTimer.activeRunId = st.runId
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
          dgpuPresent: parsed.gpu.dgpuPresent,
          dgpuStatus: parsed.gpu.dgpuStatus,
          powerControl: parsed.gpu.powerControl,
          unreadablePids: parsed.gpu.unreadablePids,
          observabilityGap: parsed.gpu.observabilityGap || "",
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
      if (openPanelCount > 0 && !explainLoaded && (
        parsed.doctor.findings.length > 0 ||
        parsed.doctor.warnCount > 0 ||
        parsed.doctor.failCount > 0
      )) {
        refreshExplain(false)
      }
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
      var docState = _newProcState()
      _doctorState = docState
      doctorProc.activeRunId = docState.runId
      doctorFallbackTimer.stop()
      doctorWatchdogTimer.activeRunId = docState.runId
      doctorWatchdogTimer.restart()
      doctorProc.command = [root.pranaBinary, "doctor", "--json"]
      doctorProc.running = true
    }
    if (!ctlProc.running) {
      var ctlState = _newProcState()
      _ctlState = ctlState
      ctlProc.activeRunId = ctlState.runId
      ctlFallbackTimer.stop()
      ctlWatchdogTimer.activeRunId = ctlState.runId
      ctlWatchdogTimer.restart()
      ctlProc.command = [root.pranaBinary, "ctl", "status", "--json"]
      ctlProc.running = true
    }
    if (!audioProc.running) {
      var audioState = _newProcState()
      _audioState = audioState
      audioProc.activeRunId = audioState.runId
      audioFallbackTimer.stop()
      audioWatchdogTimer.activeRunId = audioState.runId
      audioWatchdogTimer.restart()
      audioProc.command = [root.pranaBinary, "audio", "status", "--json"]
      audioProc.running = true
    }
    if (!gpuProc.running) {
      refreshGpuClientsOnly()
    }
  }

  function refreshGpuClientsOnly() {
    if (gpuProc.running) return
    var gpuState = _newProcState()
    _gpuState = gpuState
    gpuProc.activeRunId = gpuState.runId
    gpuFallbackTimer.stop()
    gpuWatchdogTimer.activeRunId = gpuState.runId
    gpuWatchdogTimer.restart()
    gpuProc.command = [root.pranaBinary, "gpu", "clients", "--json"]
    gpuProc.running = true
  }

  function refreshScenes(force) {
    if (!force && (scenesLoaded || !scenesSupported)) return
    if (profileListProc.running) return
    var argv = Model.buildProfileListCommand(root.pranaBinary)
    if (!argv) return
    var st = _newProcState()
    _profileListState = st
    profileListProc.activeRunId = st.runId
    profileListFallbackTimer.stop()
    profileListWatchdogTimer.activeRunId = st.runId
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
  // Phase 3 Version Probing & Lazy Triage / Audio v3 / Display Probes
  // ---------------------------------------------------------------------------
  function probeVersion() {
    var expectedBin = root.pranaBinary
    runReadOnlyText(["--version"], function(stdoutText, err, meta) {
      if (root.pranaBinary !== expectedBin) return
      if (err || !stdoutText) return
      var parsed = Model.parsePranaVersion(stdoutText)
      if (!parsed) return
      root.pranaVersion = parsed.raw
      root.supportsV3 = parsed.isV3
      if (!parsed.isV3) {
        root.fixSupported = false
        root.audioV3Supported = false
        root.displaySupported = false
        root.audioHealthData = null
        root.audioBtData = null
        root.audioListData = null
        root.displayData = null
      }
    })
  }

  function _markAudioV3Unsupported() {
    audioV3Supported = false
    audioHealthData = null
    audioBtData = null
    audioListData = null
  }

  function refreshExplain(force) {
    if (explainLoading) return false
    var now = Date.now()
    if (!force && explainLoaded && (now - _explainLastFetchMs) < 5000) return false
    explainLoading = true
    var expectedBin = root.pranaBinary
    var started = runReadOnlyJson(["explain", "--json"], function(parsed, err, meta) {
      if (root.pranaBinary !== expectedBin) return
      root.explainLoading = false
      root._explainLastFetchMs = Date.now()
      var normalized = parsed ? Model.parseExplain(parsed) : null
      if (normalized) {
        root.explainData = normalized
        root.explainLoaded = true
      } else if (meta && meta.unsupported) {
        root.explainData = null
        root.explainLoaded = true
      }
    })
    if (!started) explainLoading = false
    return started
  }

  function refreshAudioV3(force) {
    if (!audioV3Supported) return false
    var expectedBin = root.pranaBinary
    runReadOnlyJson(["audio", "health", "--json"], function(parsed, err, meta) {
      if (root.pranaBinary !== expectedBin || !root.audioV3Supported) return
      if (meta && meta.unsupported) {
        root._markAudioV3Unsupported()
        return
      }
      var normalized = parsed ? Model.parseAudioHealth(parsed) : null
      if (normalized) root.audioHealthData = normalized
    })
    runReadOnlyJson(["audio", "bt", "--json"], function(parsed, err, meta) {
      if (root.pranaBinary !== expectedBin || !root.audioV3Supported) return
      if (meta && meta.unsupported) {
        root._markAudioV3Unsupported()
        return
      }
      var normalized = parsed ? Model.parseAudioBt(parsed) : null
      if (normalized) root.audioBtData = normalized
    })
    runReadOnlyJson(["audio", "list", "--json"], function(parsed, err, meta) {
      if (root.pranaBinary !== expectedBin || !root.audioV3Supported) return
      if (meta && meta.unsupported) {
        root._markAudioV3Unsupported()
        return
      }
      var normalized = parsed ? Model.parseAudioList(parsed) : null
      if (normalized) root.audioListData = normalized
    })
    return true
  }

  function refreshDisplay(force) {
    if (!displaySupported) return false
    var expectedBin = root.pranaBinary
    return runReadOnlyJson(["display", "status", "--json"], function(parsed, err, meta) {
      if (root.pranaBinary !== expectedBin || !root.displaySupported) return
      if (meta && meta.unsupported) {
        root.displaySupported = false
        root.displayData = null
        return
      }
      var normalized = parsed ? Model.parseDisplayStatus(parsed) : null
      if (normalized) root.displayData = normalized
    })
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
    if (_destroying || !daemonEnabled || sessionLocked) return
    if (subSocket.connected || _subConnecting) return
    var candidates = _daemonCandidates()
    if (candidates.length === 0) return
    if (_candidateIndex >= candidates.length) _candidateIndex = 0
    var targetPath = candidates[_candidateIndex]
    reconnectTimer.stop()
    _subIntentionalClose = false
    _subSubscribed = false
    _subConnecting = true
    daemonSocketPath = targetPath
    subSocket.path = targetPath
    subSocket.connected = true
  }

  function _disconnectDaemon(keepCached) {
    reconnectTimer.stop()
    _subConnecting = false
    _subIntentionalClose = true
    _subSubscribed = false
    subSocket.connected = false
    daemonConnected = false

    // Fail any in-flight or queued RPCs cleanly.
    var queued = _rpcQueue.slice()
    _rpcQueue = []
    if (_rpcCurrent && !_rpcCurrent.finished) {
      _finishCurrentRpc("", "daemon disconnected", _rpcCurrent.rpcId)
    } else {
      rpcTimeoutTimer.stop()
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
    if (_destroying || !daemonEnabled || sessionLocked || reconnectTimer.running) return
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
    if (_destroying || !daemonEnabled || sessionLocked) return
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
        _subConnecting = false
        _subIntentionalClose = true
        subSocket.connected = false
        _subIntentionalClose = false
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
    if (_destroying || !daemonEnabled || sessionLocked) {
      var dropped = _rpcQueue.slice()
      _rpcQueue = []
      for (var i = 0; i < dropped.length; i++) {
        if (dropped[i] && typeof dropped[i].callback === "function") {
          try { dropped[i].callback("", "daemon disabled or locked") } catch (e) {}
        }
      }
      return
    }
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
    _rpcSerial += 1
    var rpcId = _rpcSerial
    var sock = rpcSocketComponent.createObject(root, {
      rpcId: rpcId,
      path: sockPath
    })
    if (!sock) {
      if (typeof next.callback === "function") next.callback("", "failed to create rpc socket")
      if (_rpcQueue.length > 0) Qt.callLater(root._drainRpcQueue)
      return
    }
    _rpcCurrent = {
      rpcId: rpcId,
      sock: sock,
      payload: next.payload,
      callback: next.callback,
      gotReply: false,
      finished: false
    }
    rpcTimeoutTimer.activeRpcId = rpcId
    rpcTimeoutTimer.restart()
    sock.connected = true
  }

  function _finishCurrentRpc(line, err, expectedRpcId) {
    var cur = _rpcCurrent
    if (!cur || cur.finished) return
    if (expectedRpcId !== undefined && cur.rpcId !== expectedRpcId) return
    cur.finished = true
    _rpcCurrent = null
    rpcTimeoutTimer.stop()
    if (cur.sock) {
      try { cur.sock.connected = false } catch (e) {}
      try { cur.sock.destroy() } catch (e) {}
    }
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
        var rollbackFailed = !!(data && data.rollback && typeof data.rollback === "object" && data.rollback.succeeded === false)
        var ok = !err && !!(data && data.ok === true) && !rollbackFailed
        if (!ok) {
          root.controlErrorCode = 1
          root.controlErrorTag = err ? "DAEMON_RPC" : "LEASE_ERROR"
          root.controlErrorMessage = Model.extractDaemonRpcError(data, err)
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

    var mutState = _newProcState()
    _mutationState = mutState
    mutationProc.activeRunId = mutState.runId
    mutationFallbackTimer.stop()
    mutationWatchdogTimer.activeRunId = mutState.runId
    mutationWatchdogTimer.restart()
    mutationProc.command = spec.argv
    mutationProc.running = true
  }

  function _finishMutationProc(state) {
    var spec = _activeMutation
    var ok = false
    var result = null
    var isUnsupportedSubcmd = !state.timedOut &&
      state.exitCode === 2 &&
      (!state.stdoutText || state.stdoutText.trim().length === 0) &&
      /unrecognized subcommand|unexpected argument/i.test(state.stderrText || "")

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
    } else if (spec && spec.isFixApply) {
      if (isUnsupportedSubcmd) {
        fixSupported = false
        controlErrorCode = 2
        controlErrorTag = "UNSUPPORTED"
        controlErrorMessage = "Requires Prana 0.3.0"
      } else {
        result = Model.parseFixReport(state.stdoutText, state.exitCode)
        if (result && result.isErrorEnvelope) {
          controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
          controlErrorTag = result.code || "FIX_FAILED"
          controlErrorMessage = result.message || result.detail
        } else if (result && result.rolledBackCount > 0) {
          controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
          controlErrorTag = "ROLLED_BACK"
          controlErrorMessage = result.firstDetail || "Fix rolled back after verification"
        } else if (result && (result.failedCount > 0 || result.refusedCount > 0 || !result.ok)) {
          controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
          controlErrorTag = result.refusedCount > 0 ? "REFUSED" : "FIX_FAILED"
          controlErrorMessage = result.firstDetail || Model.sanitizePlainText(state.stderrText, 140)
        } else if (result) {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        } else if (state.exitCode !== 0) {
          controlErrorCode = state.exitCode
          controlErrorTag = ""
          controlErrorMessage = Model.sanitizePlainText(state.stderrText, 140)
        } else {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        }
      }
    } else if (spec && spec.isBtCodec) {
      if (isUnsupportedSubcmd) {
        _markAudioV3Unsupported()
        controlErrorCode = 2
        controlErrorTag = "UNSUPPORTED"
        controlErrorMessage = "Requires Prana 0.3.0"
      } else {
        result = Model.parseAudioBtCodecReport(state.stdoutText, state.exitCode)
        if (result && result.ok) {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        } else if (result) {
          controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
          controlErrorTag = result.code || "BT_CODEC_FAILED"
          controlErrorMessage = result.message || result.note || Model.sanitizePlainText(state.stderrText, 140)
        } else if (state.exitCode !== 0) {
          controlErrorCode = state.exitCode
          controlErrorTag = ""
          controlErrorMessage = Model.sanitizePlainText(state.stderrText, 140)
        } else {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        }
      }
    } else if (spec && spec.isDisplaySwitch) {
      if (isUnsupportedSubcmd) {
        displaySupported = false
        displayData = null
        controlErrorCode = 2
        controlErrorTag = "UNSUPPORTED"
        controlErrorMessage = "Requires Prana 0.3.0"
      } else {
        result = Model.parseDisplayAcSwitchReport(state.stdoutText, state.exitCode)
        if (result && result.ok) {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        } else if (result) {
          controlErrorCode = state.exitCode !== 0 ? state.exitCode : 1
          controlErrorTag = result.code || "DISPLAY_SWITCH_FAILED"
          controlErrorMessage = result.message || result.skippedReason || Model.sanitizePlainText(state.stderrText, 140)
        } else if (state.exitCode !== 0) {
          controlErrorCode = state.exitCode
          controlErrorTag = ""
          controlErrorMessage = Model.sanitizePlainText(state.stderrText, 140)
        } else {
          ok = true
          controlErrorCode = 0
          controlErrorTag = ""
          controlErrorMessage = ""
        }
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
      try {
        spec.onComplete({
          ok: ok,
          result: result,
          exitCode: state.exitCode,
          timedOut: state.timedOut,
          stdoutText: state.stdoutText,
          stderrText: state.stderrText
        })
      } catch (e) {}
    }

    refreshAll(true)
    Qt.callLater(root._drainMutationQueue)
  }

  // Phase 3 Extension Hook: bounded async read-only `prana <args...>` JSON runner
  // with stdout/stderr/exit synchronization and a 12-second watchdog.
  function runReadOnlyJson(args, callback) {
    if (!Array.isArray(args)) {
      if (typeof callback === "function") {
        callback(null, "invalid arguments", { exitCode: -1, timedOut: false, stderrText: "", unsupported: false })
      }
      return false
    }
    var cleanArgs = []
    for (var i = 0; i < args.length; i++) {
      if (typeof args[i] !== "string" || args[i].indexOf("\u0000") !== -1) {
        if (typeof callback === "function") {
          callback(null, "invalid argument", { exitCode: -1, timedOut: false, stderrText: "", unsupported: false })
        }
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
    var roState = _newProcState()
    _readOnlyState = roState
    readOnlyJsonProc.activeRunId = roState.runId
    readOnlyFallbackTimer.stop()
    readOnlyWatchdogTimer.activeRunId = roState.runId
    readOnlyWatchdogTimer.restart()
    readOnlyJsonProc.command = req.argv
    readOnlyJsonProc.running = true
  }

  function _finishReadOnlyProc(state) {
    var req = _activeReadOnly
    _activeReadOnly = null
    if (req && req.callback) {
      var parsed = state.timedOut ? null : Model.safeJsonParse(state.stdoutText)
      var stderrClean = Model.sanitizePlainText(state.stderrText, 160)
      var unsupported = !state.timedOut &&
        state.exitCode === 2 &&
        (!state.stdoutText || state.stdoutText.trim().length === 0) &&
        /unrecognized subcommand|unexpected argument/i.test(state.stderrText || "")
      var err = null
      if (state.timedOut) {
        err = "timeout"
      } else if (state.exitCode !== 0) {
        err = stderrClean || ("exit " + state.exitCode)
      } else if (!parsed) {
        err = "invalid json"
      }
      var meta = {
        exitCode: state.exitCode,
        timedOut: state.timedOut,
        stderrText: stderrClean,
        unsupported: unsupported
      }
      try { req.callback(parsed, err, meta) } catch (e) { console.warn("prana readOnlyJson callback failed:", e) }
    }
    Qt.callLater(root._drainReadOnlyQueue)
  }

  // Bounded async read-only `prana <args...>` plain-text runner (for `--version`,
  // `passport --markdown`, etc.) with stdout/stderr/exit sync and 12s watchdog.
  function runReadOnlyText(args, callback) {
    if (!Array.isArray(args)) {
      if (typeof callback === "function") {
        callback("", "invalid arguments", { exitCode: -1, timedOut: false, stderrText: "", unsupported: false })
      }
      return false
    }
    var cleanArgs = []
    for (var i = 0; i < args.length; i++) {
      if (typeof args[i] !== "string" || args[i].indexOf("\u0000") !== -1) {
        if (typeof callback === "function") {
          callback("", "invalid argument", { exitCode: -1, timedOut: false, stderrText: "", unsupported: false })
        }
        return false
      }
      cleanArgs.push(args[i])
    }
    _textCmdQueue.push({
      argv: [root.pranaBinary].concat(cleanArgs),
      callback: typeof callback === "function" ? callback : null
    })
    if (!_activeTextCmd) _drainTextCmdQueue()
    return true
  }

  function _drainTextCmdQueue() {
    if (_activeTextCmd || _textCmdQueue.length === 0) return
    var req = _textCmdQueue.shift()
    _activeTextCmd = req
    _textCmdState = _newProcState()
    textCmdFallbackTimer.stop()
    textCmdWatchdogTimer.restart()
    textCmdProc.command = req.argv
    textCmdProc.running = true
  }

  function _finishTextCmdProc(state) {
    var req = _activeTextCmd
    _activeTextCmd = null
    if (req && req.callback) {
      var outText = state.timedOut ? "" : String(state.stdoutText || "")
      var stderrClean = Model.sanitizePlainText(state.stderrText, 160)
      var unsupported = !state.timedOut &&
        state.exitCode === 2 &&
        outText.trim().length === 0 &&
        /unrecognized subcommand|unexpected argument/i.test(state.stderrText || "")
      var err = null
      if (state.timedOut) {
        err = "timeout"
      } else if (state.exitCode !== 0) {
        err = stderrClean || ("exit " + state.exitCode)
      }
      var meta = {
        exitCode: state.exitCode,
        timedOut: state.timedOut,
        stderrText: stderrClean,
        unsupported: unsupported
      }
      try { req.callback(outText, err, meta) } catch (e) { console.warn("prana readOnlyText callback failed:", e) }
    }
    Qt.callLater(root._drainTextCmdQueue)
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
  function setPreset(preset, ttlMinutes, onComplete) {
    if (!Model.ALLOWED_PRESETS[preset]) return false
    var cb = typeof onComplete === "function" ? onComplete : null
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc("preset", preset, Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: "preset",
        rpcPayload: rpc,
        optimisticKey: "preset",
        optimisticValue: preset,
        onComplete: cb
      })
    }
    var argv = Model.buildPresetCommand(root.pranaBinary, preset)
    if (!argv) return false
    return runMutation({
      key: "preset",
      argv: argv,
      optimisticKey: "preset",
      optimisticValue: preset,
      onComplete: cb
    })
  }

  function setProfile(profile, ttlMinutes, onComplete) {
    if (!Model.ALLOWED_PROFILES[profile]) return false
    var cb = typeof onComplete === "function" ? onComplete : null
    var ttl = Number(ttlMinutes) || 0
    if (ttl > 0 && daemonConnected) {
      var rpc = Model.buildDaemonLeaseCreateRpc("platform_profile", profile, Math.round(ttl * 60000))
      if (!rpc) return false
      return runMutation({
        key: "profile",
        rpcPayload: rpc,
        optimisticKey: "profile",
        optimisticValue: profile,
        onComplete: cb
      })
    }
    var argv = Model.buildProfileCommand(root.pranaBinary, profile)
    if (!argv) return false
    return runMutation({
      key: "profile",
      argv: argv,
      optimisticKey: "profile",
      optimisticValue: profile,
      onComplete: cb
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
    var canonicalKey = Model.canonicalChargeThresholdKnob(kind)
    if (!canonicalKey) return false
    var argv = Model.buildChargeThresholdCommand(root.pranaBinary, kind, percent)
    if (!argv) return false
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
    var customPresets = audioListData && audioListData.customPresets && typeof audioListData.customPresets.length === "number"
      ? audioListData.customPresets
      : []
    var argv = Model.buildAudioCommand(root.pranaBinary, mode, customPresets)
    if (!argv) return false
    return runMutation({
      key: "audio_mode",
      argv: argv,
      optimisticKey: "audio_mode",
      optimisticValue: mode,
      onComplete: function(info) {
        if (info && info.coalesced) return
        if (root.audioV3Supported && root.openPanelCount > 0) {
          root.refreshAudioV3(true)
        }
      }
    })
  }

  // ---------------------------------------------------------------------------
  // Phase 3 Actions: Safe Fix, Bluetooth Codec, Display Switch, Bundle, Passport, Tools
  // ---------------------------------------------------------------------------
  function applySafeFix(remediationId, onResult) {
    if (!fixSupported) return false
    var argv = Model.buildSafeFixCommand(root.pranaBinary, remediationId)
    if (!argv) return false
    return runMutation({
      key: "fix:" + remediationId,
      argv: argv,
      isFixApply: true,
      onComplete: function(info) {
        if (info && info.coalesced) return
        var unsupported = info && !info.timedOut && info.exitCode === 2 &&
          (!info.stdoutText || info.stdoutText.trim().length === 0) &&
          /unrecognized subcommand|unexpected argument/i.test(info.stderrText || "")
        if (unsupported) {
          root.fixSupported = false
          root.showOsd(Model.ICON_WRENCH, "Safe fix requires Prana 0.3.0")
          if (typeof onResult === "function") {
            try { onResult(null) } catch (e) {}
          }
          return
        }
        var report = (info && info.result) || Model.parseFixReport(info ? info.stdoutText : "", info ? info.exitCode : 1)
        if (info && info.timedOut) {
          root.showOsd(Model.ICON_WRENCH, "Safe fix timed out")
        } else if (report && report.isErrorEnvelope) {
          root.showOsd(Model.ICON_WRENCH, report.message || "Safe fix failed")
        } else if (report && report.rolledBackCount > 0) {
          root.showOsd(Model.ICON_WRENCH, report.firstDetail || "Fix rolled back")
        } else if (report && report.ok && report.appliedCount > 0) {
          root.showOsd(Model.ICON_WRENCH, "Safe fix applied")
        } else if (report && (report.failedCount > 0 || report.refusedCount > 0 || !report.ok)) {
          root.showOsd(Model.ICON_WRENCH, report.firstDetail || "Safe fix failed")
        } else if (info && info.ok) {
          root.showOsd(Model.ICON_WRENCH, "Safe fix applied")
        } else {
          root.showOsd(Model.ICON_WRENCH, "Safe fix failed")
        }
        root.refreshExplain(true)
        if (typeof onResult === "function") {
          try { onResult(report) } catch (e) {}
        }
      }
    })
  }

  function setBluetoothCodec(codec, deviceId, onResult) {
    if (!audioV3Supported) return false
    var targetDeviceId = (deviceId !== undefined && deviceId !== null && deviceId !== "" && Number(deviceId) > 0)
      ? deviceId
      : undefined
    var argv = Model.buildBtCodecCommand(root.pranaBinary, codec, targetDeviceId)
    if (!argv) return false
    return runMutation({
      key: "bt_codec",
      argv: argv,
      isBtCodec: true,
      onComplete: function(info) {
        if (info && info.coalesced) return
        var report = (info && info.result) || Model.parseAudioBtCodecReport(info ? info.stdoutText : "", info ? info.exitCode : 1)
        if (info && info.timedOut) {
          root.showOsd(Model.ICON_BLUETOOTH_AUDIO, "Bluetooth codec switch timed out")
        } else if (report && report.ok) {
          var codecLabel = report.activeCodec || report.targetCodec || report.requestedCodec || Model.BT_CODEC_LABELS[Model.normalizeBtCodec(codec)] || codec
          root.showOsd(Model.ICON_BLUETOOTH_AUDIO, "Bluetooth codec: " + codecLabel)
        } else if (report && (report.message || report.note)) {
          root.showOsd(Model.ICON_BLUETOOTH_AUDIO, report.message || report.note)
        } else if (info && info.ok) {
          root.showOsd(Model.ICON_BLUETOOTH_AUDIO, "Bluetooth codec updated")
        } else {
          root.showOsd(Model.ICON_BLUETOOTH_AUDIO, "Bluetooth codec switch failed")
        }
        if (root.audioV3Supported) root.refreshAudioV3(true)
        if (typeof onResult === "function") {
          try { onResult(report) } catch (e) {}
        }
      }
    })
  }

  function rescueStuckBluetooth(deviceId, onResult) {
    var dev = null
    var devices = audioBtData && audioBtData.devices && typeof audioBtData.devices.length === "number"
      ? audioBtData.devices
      : []
    var explicitId = (deviceId !== undefined && deviceId !== null && deviceId !== "" && Number(deviceId) > 0)
      ? Number(deviceId)
      : 0
    if (explicitId > 0) {
      for (var i = 0; i < devices.length; i++) {
        if (devices[i] && devices[i].deviceId === explicitId) {
          dev = devices[i]
          break
        }
      }
    } else {
      for (var j = 0; j < devices.length; j++) {
        if (devices[j] && devices[j].hfpStuckWarning) {
          dev = devices[j]
          break
        }
      }
      if (!dev && devices.length > 0) dev = devices[0]
    }
    var bestCodec = (dev && dev.bestA2dpCodec) ? dev.bestA2dpCodec : "a2dp"
    var targetDevId = (dev && dev.deviceId > 0) ? dev.deviceId : (explicitId > 0 ? explicitId : undefined)
    return setBluetoothCodec(bestCodec, targetDevId, onResult)
  }

  function switchDisplayMode(mode, onResult) {
    if (!displaySupported) return false
    var argv = Model.buildDisplaySwitchCommand(root.pranaBinary, mode)
    if (!argv) return false
    return runMutation({
      key: "display_switch",
      argv: argv,
      isDisplaySwitch: true,
      onComplete: function(info) {
        if (info && info.coalesced) return
        var report = (info && info.result) || Model.parseDisplayAcSwitchReport(info ? info.stdoutText : "", info ? info.exitCode : 1)
        if (info && info.timedOut) {
          root.showOsd(Model.ICON_MONITOR, "Display switch timed out")
        } else if (report && report.ok && report.applied) {
          var detail = report.targetHz !== null
            ? (Math.round(report.targetHz) + " Hz")
            : (report.resolvedMode || report.requestedMode || mode)
          root.showOsd(Model.ICON_MONITOR, "Display switched: " + detail)
        } else if (report && report.ok && report.skippedReason) {
          root.showOsd(Model.ICON_MONITOR, report.skippedReason)
        } else if (report && report.message) {
          root.showOsd(Model.ICON_MONITOR, report.message)
        } else if (info && info.ok) {
          root.showOsd(Model.ICON_MONITOR, "Display mode updated")
        } else {
          root.showOsd(Model.ICON_MONITOR, "Display switch failed")
        }
        if (root.displaySupported) root.refreshDisplay(true)
        if (typeof onResult === "function") {
          try { onResult(report) } catch (e) {}
        }
      }
    })
  }

  function captureBundle(onResult) {
    if (isControlPending("bundle")) return false
    var outDir = Model.buildBundleOutputPath(Quickshell.env("HOME"), Date.now())
    var argv = Model.buildBundleCommand(root.pranaBinary, outDir)
    if (!argv) return false
    _setControlPending("bundle", true)
    var started = runReadOnlyJson(argv.slice(1), function(parsed, err, meta) {
      root._setControlPending("bundle", false)
      var report = parsed ? Model.parseBundleReport(parsed, meta ? meta.exitCode : 0) : null
      if (report && report.bundleWritten) {
        root.lastBundlePath = report.outDir
        root.controlErrorCode = 0
        root.controlErrorTag = ""
        root.controlErrorMessage = ""
        Util.notify(
          Model.sanitizePlainText("Prana Incident Bundle", 80),
          Model.sanitizePlainText(report.outDir, 160),
          "normal"
        )
        root.showOsd(Model.ICON_BUNDLE, "Bundle saved")
      } else {
        var errMsg = (report && report.message) ||
          (meta && meta.timedOut ? "Bundle capture timed out" : (err || "Bundle capture failed"))
        root.controlErrorCode = (meta && meta.exitCode) ? meta.exitCode : 1
        root.controlErrorTag = (report && report.code) ? report.code : "BUNDLE_FAILED"
        root.controlErrorMessage = Model.sanitizePlainText(errMsg, 140)
        root.showOsd(Model.ICON_BUNDLE, errMsg)
      }
      if (typeof onResult === "function") {
        try { onResult(report) } catch (e) {}
      }
    })
    if (!started) _setControlPending("bundle", false)
    return started
  }

  function copyPassport(onResult) {
    if (!supportsV3) {
      showOsd(Model.ICON_COPY, "Passport requires Prana 0.3.0")
      return false
    }
    if (isControlPending("passport")) return false
    var argv = Model.buildPassportCommand(root.pranaBinary)
    if (!argv) return false
    _setControlPending("passport", true)
    var started = runReadOnlyText(argv.slice(1), function(stdoutText, err, meta) {
      root._setControlPending("passport", false)
      if (meta && meta.unsupported) {
        root.supportsV3 = false
        root.showOsd(Model.ICON_COPY, "Passport requires Prana 0.3.0")
        if (typeof onResult === "function") {
          try { onResult({ ok: false, error: "unsupported" }) } catch (e) {}
        }
        return
      }
      if (
        err ||
        !stdoutText ||
        stdoutText.trim().length === 0 ||
        stdoutText.length > Model.MAX_JSON_BYTES ||
        stdoutText.indexOf("\u0000") !== -1
      ) {
        var errMsg = err || "Passport output unavailable"
        root.showOsd(Model.ICON_COPY, errMsg)
        if (typeof onResult === "function") {
          try { onResult({ ok: false, error: Model.sanitizePlainText(errMsg, 140) }) } catch (e) {}
        }
        return
      }
      Util.execArgv(["wl-copy", "--", stdoutText])
      root.showOsd(Model.ICON_COPY, "Passport copied to clipboard")
      if (typeof onResult === "function") {
        try { onResult({ ok: true }) } catch (e) {}
      }
    })
    if (!started) _setControlPending("passport", false)
    return started
  }

  function launchLiveCockpit() {
    var args = Model.buildWatchArgs(daemonConnected, supportsV3)
    Util.execArgv(
      ["omarchy-launch-tui", "--app-id=org.omarchy.terminal", "--title=Prana Cockpit", root.pranaBinary].concat(args)
    )
    return true
  }

  function launchQuickTool(toolKey, title) {
    var args = Model.buildQuickToolArgs(toolKey)
    if (!args) return false
    if (!supportsV3 && toolKey !== "fw-check") {
      showOsd(Model.ICON_TERMINAL, "Requires Prana 0.3.0")
      return false
    }
    var cleanTitle = Model.sanitizePlainText(title || "Prana", 48) || "Prana"
    Util.execArgv(["omarchy-cmd-run", "--title=" + cleanTitle, "--", root.pranaBinary].concat(args))
    return true
  }

  function applyScene(sceneName, ttlMinutes, onComplete) {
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
      sceneName: sceneName,
      onComplete: typeof onComplete === "function" ? onComplete : null
    })
  }

  function cyclePreset(ttlMinutes, onComplete) {
    var current = optimisticValue("preset", ctlData && ctlData.activePreset ? ctlData.activePreset : "")
    var next = Model.nextPreset(current)
    setPreset(next, ttlMinutes, onComplete)
    return next
  }

  function cyclePowerMode(ttlMinutes, onComplete) {
    if (ctlData && ctlData.supportsPresets) {
      var curPreset = optimisticValue("preset", ctlData.activePreset || "")
      var nextPresetVal = Model.nextPreset(curPreset)
      if (!setPreset(nextPresetVal, ttlMinutes, onComplete)) return null
      return { kind: "preset", value: nextPresetVal }
    }
    if (ctlData && Array.isArray(ctlData.profileChoices) && ctlData.profileChoices.length > 0) {
      var curProfile = optimisticValue("profile", ctlData.profile || "")
      var nextProfileVal = Model.nextProfileChoice(curProfile, ctlData.profileChoices)
      if (!nextProfileVal || !setProfile(nextProfileVal, ttlMinutes, onComplete)) return null
      return { kind: "profile", value: nextProfileVal }
    }
    return null
  }

  function extendLease(id, extraMinutes) {
    var mins = typeof extraMinutes === "number" && isFinite(extraMinutes) && extraMinutes > 0
      ? extraMinutes
      : root.defaultLeaseMinutes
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
      if (err || !parsed || !parsed.ok) {
        root.controlErrorCode = 1
        root.controlErrorTag = "POLICY_RELOAD"
        root.controlErrorMessage = (parsed && parsed.loadError)
          ? parsed.loadError
          : Model.sanitizePlainText(err || "policy reload failed", 140)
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
    Qt.callLater(function() {
      if (root._destroying) return
      root.probeVersion()
      if (!statusProc.running && !doctorProc.running && !root.hasData) {
        root.refreshAll(false)
      }
      if (root.daemonEnabled && !root.sessionLocked) {
        root._connectSubscriber()
      }
    })
  }

  Component.onDestruction: {
    _destroying = true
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
      root._subConnecting = false
      if (connected) {
        if (root._destroying || !root.daemonEnabled || root.sessionLocked) {
          root._subIntentionalClose = true
          connected = false
          return
        }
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
      root._subConnecting = false
      var wasSubscribed = root._subSubscribed
      root._subSubscribed = false
      root.daemonConnected = false
      root._subIntentionalClose = true
      connected = false
      root._subIntentionalClose = false
      if (!root._destroying && !root.sessionLocked && root.daemonEnabled) {
        root._scheduleDaemonReconnect(!wasSubscribed)
      }
    }
  }

  // Fresh per-RPC Socket + SplitParser eliminates partial-frame byte carryover
  // if a previous RPC timed out mid-line.
  Component {
    id: rpcSocketComponent

    Socket {
      id: rpcSock
      property int rpcId: 0

      parser: SplitParser {
        onRead: function(line) {
          if (!root._rpcCurrent || root._rpcCurrent.finished || root._rpcCurrent.rpcId !== rpcSock.rpcId) return
          if (root._rpcCurrent.gotReply) return
          root._rpcCurrent.gotReply = true
          root._finishCurrentRpc(String(line || ""), null, rpcSock.rpcId)
        }
      }
      onConnectedChanged: {
        if (!root._rpcCurrent || root._rpcCurrent.finished || root._rpcCurrent.rpcId !== rpcSock.rpcId) {
          if (connected) connected = false
          return
        }
        if (connected) {
          if (root._destroying || !root.daemonEnabled || root.sessionLocked) {
            root._finishCurrentRpc("", "daemon disabled or locked", rpcSock.rpcId)
            connected = false
            return
          }
          write(root._rpcCurrent.payload)
          flush()
        } else if (!root._rpcCurrent.gotReply) {
          var closeErr = (root._destroying || !root.daemonEnabled || root.sessionLocked)
            ? "daemon disabled or locked"
            : "daemon connection closed"
          root._finishCurrentRpc("", closeErr, rpcSock.rpcId)
        }
      }
      onError: function(err) {
        if (!root._rpcCurrent || root._rpcCurrent.finished || root._rpcCurrent.rpcId !== rpcSock.rpcId) return
        root._finishCurrentRpc("", "daemon socket error", rpcSock.rpcId)
      }
    }
  }

  Timer {
    id: rpcTimeoutTimer
    interval: 2500
    repeat: false
    property int activeRpcId: 0
    onTriggered: {
      if (root._rpcCurrent && !root._rpcCurrent.finished && root._rpcCurrent.rpcId === activeRpcId) {
        root._finishCurrentRpc("", "daemon rpc timeout", activeRpcId)
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Synchronized Subprocesses (stdout + stderr + exit + 12s watchdog)
  // ---------------------------------------------------------------------------

  // Primary v2 atomic status probe (`prana status --json`).
  Process {
    id: statusProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._statusState
        if (!st || !st.active || st.finalized || st.runId !== statusProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, statusProc.activeRunId, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)
      }
    }
    stderr: StdioCollector {
      id: statusStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._statusState
        if (!st || !st.active || st.finalized || st.runId !== statusProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, statusProc.activeRunId, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._statusState
      if (!st || !st.active || st.finalized || st.runId !== statusProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, statusProc.activeRunId, statusFallbackTimer, statusWatchdogTimer, root._finishStatusProc)) {
        statusFallbackTimer.activeRunId = st.runId
        statusFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._statusState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === statusProc.activeRunId) {
        statusFallbackTimer.activeRunId = st.runId
        statusFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: statusFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._statusState, activeRunId, statusStdout, statusStderr, statusWatchdogTimer, root._finishStatusProc)
  }

  Timer {
    id: statusWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._statusState, activeRunId, statusProc, statusFallbackTimer, root._finishStatusProc)
  }

  // Legacy 4-probe fallback (used automatically when older `prana` exits 2).
  function _finishDoctorProc(s) {
    root.initialLoading = false
    if (s.timedOut) {
      root.errorKey = "error.timeout"
      root.errorDetail = ""
      return
    }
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
  }

  Process {
    id: doctorProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: doctorStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._doctorState
        if (!st || !st.active || st.finalized || st.runId !== doctorProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, doctorProc.activeRunId, doctorFallbackTimer, doctorWatchdogTimer, root._finishDoctorProc)
      }
    }
    stderr: StdioCollector {
      id: doctorStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._doctorState
        if (!st || !st.active || st.finalized || st.runId !== doctorProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, doctorProc.activeRunId, doctorFallbackTimer, doctorWatchdogTimer, root._finishDoctorProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._doctorState
      if (!st || !st.active || st.finalized || st.runId !== doctorProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, doctorProc.activeRunId, doctorFallbackTimer, doctorWatchdogTimer, root._finishDoctorProc)) {
        doctorFallbackTimer.activeRunId = st.runId
        doctorFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._doctorState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === doctorProc.activeRunId) {
        doctorFallbackTimer.activeRunId = st.runId
        doctorFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: doctorFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._doctorState, activeRunId, doctorStdout, doctorStderr, doctorWatchdogTimer, root._finishDoctorProc)
  }

  Timer {
    id: doctorWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._doctorState, activeRunId, doctorProc, doctorFallbackTimer, root._finishDoctorProc)
  }

  function _finishCtlProc(s) {
    if (s.timedOut) return
    var parsed = Model.parseCtlStatus(s.stdoutText)
    if (parsed) root.ctlData = parsed
  }

  Process {
    id: ctlProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: ctlStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._ctlState
        if (!st || !st.active || st.finalized || st.runId !== ctlProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, ctlProc.activeRunId, ctlFallbackTimer, ctlWatchdogTimer, root._finishCtlProc)
      }
    }
    stderr: StdioCollector {
      id: ctlStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._ctlState
        if (!st || !st.active || st.finalized || st.runId !== ctlProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, ctlProc.activeRunId, ctlFallbackTimer, ctlWatchdogTimer, root._finishCtlProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._ctlState
      if (!st || !st.active || st.finalized || st.runId !== ctlProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, ctlProc.activeRunId, ctlFallbackTimer, ctlWatchdogTimer, root._finishCtlProc)) {
        ctlFallbackTimer.activeRunId = st.runId
        ctlFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._ctlState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === ctlProc.activeRunId) {
        ctlFallbackTimer.activeRunId = st.runId
        ctlFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: ctlFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._ctlState, activeRunId, ctlStdout, ctlStderr, ctlWatchdogTimer, root._finishCtlProc)
  }

  Timer {
    id: ctlWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._ctlState, activeRunId, ctlProc, ctlFallbackTimer, root._finishCtlProc)
  }

  function _finishAudioProc(s) {
    if (s.timedOut) return
    var parsed = Model.parseAudioStatus(s.stdoutText)
    if (parsed) root.audioData = parsed
  }

  Process {
    id: audioProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: audioStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._audioState
        if (!st || !st.active || st.finalized || st.runId !== audioProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, audioProc.activeRunId, audioFallbackTimer, audioWatchdogTimer, root._finishAudioProc)
      }
    }
    stderr: StdioCollector {
      id: audioStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._audioState
        if (!st || !st.active || st.finalized || st.runId !== audioProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, audioProc.activeRunId, audioFallbackTimer, audioWatchdogTimer, root._finishAudioProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._audioState
      if (!st || !st.active || st.finalized || st.runId !== audioProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, audioProc.activeRunId, audioFallbackTimer, audioWatchdogTimer, root._finishAudioProc)) {
        audioFallbackTimer.activeRunId = st.runId
        audioFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._audioState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === audioProc.activeRunId) {
        audioFallbackTimer.activeRunId = st.runId
        audioFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: audioFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._audioState, activeRunId, audioStdout, audioStderr, audioWatchdogTimer, root._finishAudioProc)
  }

  Timer {
    id: audioWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._audioState, activeRunId, audioProc, audioFallbackTimer, root._finishAudioProc)
  }

  function _finishGpuProc(s) {
    if (s.timedOut) return
    var parsed = Model.parseGpuClients(s.stdoutText)
    if (!parsed) return
    if (root.gpuData) {
      if (!parsed.powerControl && root.gpuData.powerControl) {
        parsed.powerControl = root.gpuData.powerControl
      }
    }
    root.gpuData = parsed
  }

  Process {
    id: gpuProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: gpuStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._gpuState
        if (!st || !st.active || st.finalized || st.runId !== gpuProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, gpuProc.activeRunId, gpuFallbackTimer, gpuWatchdogTimer, root._finishGpuProc)
      }
    }
    stderr: StdioCollector {
      id: gpuStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._gpuState
        if (!st || !st.active || st.finalized || st.runId !== gpuProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, gpuProc.activeRunId, gpuFallbackTimer, gpuWatchdogTimer, root._finishGpuProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._gpuState
      if (!st || !st.active || st.finalized || st.runId !== gpuProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, gpuProc.activeRunId, gpuFallbackTimer, gpuWatchdogTimer, root._finishGpuProc)) {
        gpuFallbackTimer.activeRunId = st.runId
        gpuFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._gpuState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === gpuProc.activeRunId) {
        gpuFallbackTimer.activeRunId = st.runId
        gpuFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: gpuFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._gpuState, activeRunId, gpuStdout, gpuStderr, gpuWatchdogTimer, root._finishGpuProc)
  }

  Timer {
    id: gpuWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._gpuState, activeRunId, gpuProc, gpuFallbackTimer, root._finishGpuProc)
  }

  // Scene discovery (`prana profile list --json`).
  Process {
    id: profileListProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: profileListStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._profileListState
        if (!st || !st.active || st.finalized || st.runId !== profileListProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, profileListProc.activeRunId, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)
      }
    }
    stderr: StdioCollector {
      id: profileListStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._profileListState
        if (!st || !st.active || st.finalized || st.runId !== profileListProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, profileListProc.activeRunId, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._profileListState
      if (!st || !st.active || st.finalized || st.runId !== profileListProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, profileListProc.activeRunId, profileListFallbackTimer, profileListWatchdogTimer, root._finishProfileListProc)) {
        profileListFallbackTimer.activeRunId = st.runId
        profileListFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._profileListState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === profileListProc.activeRunId) {
        profileListFallbackTimer.activeRunId = st.runId
        profileListFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: profileListFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._profileListState, activeRunId, profileListStdout, profileListStderr, profileListWatchdogTimer, root._finishProfileListProc)
  }

  Timer {
    id: profileListWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._profileListState, activeRunId, profileListProc, profileListFallbackTimer, root._finishProfileListProc)
  }

  // Serialized, coalesced CLI mutation runner (`ctl`, `audio set`, `profile apply`).
  Process {
    id: mutationProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: mutationStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._mutationState
        if (!st || !st.active || st.finalized || st.runId !== mutationProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, mutationProc.activeRunId, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)
      }
    }
    stderr: StdioCollector {
      id: mutationStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._mutationState
        if (!st || !st.active || st.finalized || st.runId !== mutationProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, mutationProc.activeRunId, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._mutationState
      if (!st || !st.active || st.finalized || st.runId !== mutationProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, mutationProc.activeRunId, mutationFallbackTimer, mutationWatchdogTimer, root._finishMutationProc)) {
        mutationFallbackTimer.activeRunId = st.runId
        mutationFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._mutationState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === mutationProc.activeRunId) {
        mutationFallbackTimer.activeRunId = st.runId
        mutationFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: mutationFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._mutationState, activeRunId, mutationStdout, mutationStderr, mutationWatchdogTimer, root._finishMutationProc)
  }

  Timer {
    id: mutationWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._mutationState, activeRunId, mutationProc, mutationFallbackTimer, root._finishMutationProc)
  }

  // Phase 3 Extension Hook: queued read-only JSON subprocess runner.
  Process {
    id: readOnlyJsonProc
    property int activeRunId: 0
    stdout: StdioCollector {
      id: readOnlyStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._readOnlyState
        if (!st || !st.active || st.finalized || st.runId !== readOnlyJsonProc.activeRunId) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, readOnlyJsonProc.activeRunId, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)
      }
    }
    stderr: StdioCollector {
      id: readOnlyStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._readOnlyState
        if (!st || !st.active || st.finalized || st.runId !== readOnlyJsonProc.activeRunId) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, readOnlyJsonProc.activeRunId, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._readOnlyState
      if (!st || !st.active || st.finalized || st.runId !== readOnlyJsonProc.activeRunId) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, readOnlyJsonProc.activeRunId, readOnlyFallbackTimer, readOnlyWatchdogTimer, root._finishReadOnlyProc)) {
        readOnlyFallbackTimer.activeRunId = st.runId
        readOnlyFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      var st = root._readOnlyState
      if (!running && st && st.active && !st.finalized && !st.exited && st.runId === readOnlyJsonProc.activeRunId) {
        readOnlyFallbackTimer.activeRunId = st.runId
        readOnlyFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: readOnlyFallbackTimer
    interval: 200
    repeat: false
    property int activeRunId: 0
    onTriggered: root._fallbackFinalizeProc(root._readOnlyState, activeRunId, readOnlyStdout, readOnlyStderr, readOnlyWatchdogTimer, root._finishReadOnlyProc)
  }

  Timer {
    id: readOnlyWatchdogTimer
    interval: 12000
    repeat: false
    property int activeRunId: 0
    onTriggered: root._timeoutProc(root._readOnlyState, activeRunId, readOnlyJsonProc, readOnlyFallbackTimer, root._finishReadOnlyProc)
  }

  // Queued read-only plain-text subprocess runner (`--version`, `passport --markdown`).
  Process {
    id: textCmdProc
    stdout: StdioCollector {
      id: textCmdStdout
      waitForEnd: true
      onStreamFinished: {
        var st = root._textCmdState
        if (!st || st.finalized) return
        st.stdoutText = text
        st.stdoutDone = true
        root._tryFinalizeProc(st, textCmdFallbackTimer, textCmdWatchdogTimer, root._finishTextCmdProc)
      }
    }
    stderr: StdioCollector {
      id: textCmdStderr
      waitForEnd: true
      onStreamFinished: {
        var st = root._textCmdState
        if (!st || st.finalized) return
        st.stderrText = text
        st.stderrDone = true
        root._tryFinalizeProc(st, textCmdFallbackTimer, textCmdWatchdogTimer, root._finishTextCmdProc)
      }
    }
    onExited: function(exitCode) {
      var st = root._textCmdState
      if (!st || st.finalized) return
      st.exitCode = exitCode
      st.exited = true
      if (!root._tryFinalizeProc(st, textCmdFallbackTimer, textCmdWatchdogTimer, root._finishTextCmdProc)) {
        textCmdFallbackTimer.restart()
      }
    }
    onRunningChanged: {
      if (!running && root._textCmdState && root._textCmdState.active && !root._textCmdState.finalized && !root._textCmdState.exited) {
        textCmdFallbackTimer.restart()
      }
    }
  }

  Timer {
    id: textCmdFallbackTimer
    interval: 200
    repeat: false
    onTriggered: root._fallbackFinalizeProc(root._textCmdState, textCmdStdout, textCmdStderr, textCmdWatchdogTimer, root._finishTextCmdProc)
  }

  Timer {
    id: textCmdWatchdogTimer
    interval: 12000
    repeat: false
    onTriggered: root._timeoutProc(root._textCmdState, textCmdProc, textCmdFallbackTimer, root._finishTextCmdProc)
  }
}
