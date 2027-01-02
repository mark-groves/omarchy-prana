// Pure JavaScript data model, parsers, UI sanitizers, daemon RPC builders,
// and strict CLI command builders for the markgroves.prana Omarchy shell plugin.
//
// Kept free of Qt/QML dependencies so every parser, allowlist, and UI-safety
// invariant can be verified headlessly with `node --test` in CI.

var MAX_JSON_BYTES = 262144
var MAX_DAEMON_JSON_BYTES = 1048576
var MAX_CLIENTS = 6
var MAX_FINDINGS = 5
var MAX_CHOICES = 8
var MAX_KNOBS = 64
var MAX_SCENES = 16
var MAX_LEASES = 16
var MAX_RING_SAMPLES = 60
var MAX_POLICY_RULES = 32
var MAX_CHAINS = 12
var MAX_EVIDENCE = 8
var MAX_REMEDIATIONS = 8
var MAX_OBSERVABILITY_GAPS = 8
var MAX_AUDIO_PRESETS = 12
var MAX_BT_DEVICES = 6
var MAX_BT_PROFILES = 12
var MAX_DISPLAY_MONITORS = 8
var MAX_DISPLAY_CONNECTORS = 12

var STATUS_WRITABLE_KEY_MAP = {
  "conservation": "conservation_mode",
  "camera": "camera_power",
  "fn_lock": "fn_lock",
  "usb_charging": "usb_charging",
  "profile": "platform_profile",
  "epp": "cpu_epp",
  "kbd": "kbd_backlight",
  "charge_type": "charge_type",
  "charge_start_threshold": "charge_control_start_threshold",
  "charge_end_threshold": "charge_control_end_threshold"
}

// Verified Material Design Nerd Font glyphs (all U+F0000+ code points).
var ICON_LAPTOP = "\u{F0322}"
var ICON_DGPU = "\u{F08AE}"
var ICON_ALERT = "\u{F0028}"
var ICON_FAIL = "\u{F0028}"
var ICON_WARN = "\u{F0026}"
var ICON_OK = "\u{F012C}"
var ICON_REFRESH = "\u{F0450}"
var ICON_CONSERVE = "\u{F120F}"
var ICON_CAMERA = "\u{F0100}"
var ICON_FNLOCK = "\u{F033E}"
var ICON_LOCK = "\u{F033E}"
var ICON_USB = "\u{F11F0}"
var ICON_KBD = "\u{F030C}"
var ICON_MUSIC = "\u{F0387}"
var ICON_DYNAMIC = "\u{F0EA2}"
var ICON_QUIET = "\u{F032A}"
var ICON_BALANCED = "\u{F029A}"
var ICON_PERF = "\u{F04C5}"
var ICON_BOLT = "\u{F0084}"
var ICON_TIMER = "\u{F051B}"
var ICON_POLICY = "\u{F07F5}"
var ICON_EXTEND = "\u{F0415}"
var ICON_COMMIT = "\u{F012C}"
var ICON_REVERT = "\u{F054C}"
var ICON_HEADPHONES = "\u{F02CB}"
var ICON_HEADSET = "\u{F02CE}"
var ICON_BLUETOOTH = "\u{F00AF}"
var ICON_BLUETOOTH_AUDIO = "\u{F00B0}"
var ICON_SPEAKER = "\u{F04C3}"
var ICON_VOLUME_HIGH = "\u{F057E}"
var ICON_MONITOR = "\u{F0379}"
var ICON_TERMINAL = "\u{F07B7}"
var ICON_BUNDLE = "\u{F03D7}"
var ICON_COPY = "\u{F018F}"
var ICON_SHIELD = "\u{F0565}"
var ICON_HISTORY = "\u{F02DA}"
var ICON_WRENCH = "\u{F05B7}"
var ICON_CHIP = "\u{F061A}"
var ICON_CHEVRON_DOWN = "\u{F0140}"
var ICON_CHEVRON_UP = "\u{F0143}"
var ICON_CHEVRON_RIGHT = "\u{F0142}"
var ICON_CHEVRON_LEFT = "\u{F0141}"
var ICON_TUNE = "\u{F062E}"

var ALLOWED_PROFILES = {
  "low-power": true,
  "quiet": true,
  "balanced": true,
  "balanced-performance": true,
  "performance": true
}

var ALLOWED_PRESETS = {
  "quiet": true,
  "balanced": true,
  "performance": true
}

var PRESET_CYCLE_ORDER = ["quiet", "balanced", "performance"]

var ALLOWED_AUDIO_MODES = {
  "music": true,
  "dynamic": true,
  "off": true
}

var ALLOWED_BT_CODECS = {
  "ldac": true,
  "aptx": true,
  "aptx-hd": true,
  "aac": true,
  "sbc": true,
  "sbc-xq": true,
  "lc3": true,
  "a2dp": true
}

var BT_CODEC_ORDER = ["ldac", "aptx-hd", "aptx", "aac", "sbc-xq", "lc3", "sbc", "a2dp"]

var BT_CODEC_LABELS = {
  "ldac": "LDAC",
  "aptx-hd": "aptX HD",
  "aptx": "aptX",
  "aac": "AAC",
  "sbc-xq": "SBC-XQ",
  "lc3": "LC3",
  "sbc": "SBC",
  "a2dp": "A2DP"
}

var ALLOWED_DISPLAY_SWITCH_MODES = {
  "ac": true,
  "battery": true,
  "auto": true
}

var ALLOWED_QUICK_TOOLS = {
  "fw-check": ["fw", "check"],
  "security": ["security"],
  "history": ["history"],
  "setup": ["setup"]
}

var ALLOWED_TOGGLES = {
  "conservation": true,
  "camera": true,
  "fn-lock": true,
  "usb-charging": true
}

var ALLOWED_BAR_METRICS = {
  "off": true,
  "temp": true,
  "watts": true,
  "lease": true
}

var BAR_METRIC_CYCLE_ORDER = ["off", "temp", "watts", "lease"]

var LEASE_TTL_MINUTES = [0, 15, 30, 60]

var ALLOWED_LEASE_KNOBS = {
  "preset": true,
  "conservation_mode": true,
  "camera_power": true,
  "fn_lock": true,
  "usb_charging": true,
  "platform_profile": true,
  "cpu_epp": true,
  "kbd_backlight": true,
  "backlight_brightness": true,
  "charge_type": true,
  "charge_control_start_threshold": true,
  "charge_control_end_threshold": true
}

var ALLOWED_DAEMON_EVENTS = {
  "sample": true,
  "ac_changed": true,
  "dgpu_wake_burst": true,
  "thermal_clamp_changed": true,
  "ppd_drift_changed": true,
  "high_draw_alert": true,
  "sleep_cycle_completed": true,
  "lease_created": true,
  "lease_extended": true,
  "lease_expired": true,
  "lease_reverted": true,
  "lease_committed": true,
  "policy_bundle_triggered": true
}

var HUMANIZE_TOKEN_MAP = {
  "Long_Life": "Long Life",
  "balance_performance": "Balance Perf",
  "balance_power": "Balance Power",
  "low-power": "Low Power",
  "balanced-performance": "Balanced Perf",
  "power-saver": "Power Saver",
  "performance": "Performance",
  "balanced": "Balanced",
  "quiet": "Quiet",
  "power": "Power",
  "default": "Default",
  "Fast": "Fast",
  "Standard": "Standard"
}

// -----------------------------------------------------------------------------
// Sanitization & Validation
// -----------------------------------------------------------------------------

function nonNegInt(value) {
  var parsed = Number(value)
  if (!isFinite(parsed) || parsed <= 0) return 0
  return Math.floor(parsed)
}

function finiteNumberOrNull(value) {
  return typeof value === "number" && isFinite(value) ? value : null
}

function optionalBool(value) {
  return typeof value === "boolean" ? value : null
}

// Neutralizes markup characters and control bytes before passing dynamic text
// into any Omarchy-owned component (such as shared bar tooltips or OSD) whose
// internal Text format the plugin cannot force to Text.PlainText.
function sanitizePlainText(value, maxLen) {
  var limit = typeof maxLen === "number" && maxLen > 0 ? maxLen : 160
  var raw = value === undefined || value === null ? "" : String(value)
  var cleaned = raw
    .replace(/[\u0000-\u001F\u007F]/g, " ")
    .replace(/</g, "\u2039")
    .replace(/>/g, "\u203A")
    .replace(/\s+/g, " ")
    .trim()
  if (cleaned.length > limit) {
    return cleaned.substring(0, Math.max(1, limit - 1)) + "\u2026"
  }
  return cleaned
}

// Bounded JSON object parser for prana CLI stdout and daemon NDJSON lines.
function safeJsonParse(raw, maxBytes) {
  var limit = typeof maxBytes === "number" && isFinite(maxBytes) && maxBytes > 0
    ? Math.floor(maxBytes)
    : MAX_JSON_BYTES
  var text = raw === undefined || raw === null ? "" : String(raw)
  if (text.length === 0 || text.length > limit) return null
  var trimmed = text.trim()
  if (trimmed.length === 0) return null
  try {
    var parsed = JSON.parse(trimmed)
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : null
  } catch (e) {
    return null
  }
}

// Validates an optional custom `binary` setting; falls back to "prana" from PATH.
function resolveBinary(settingValue) {
  var candidate = sanitizePlainText(settingValue, 200)
  if (candidate.length === 0) return "prana"
  if (/[\s;&|`$"'\\]/.test(candidate)) return "prana"
  if (candidate.charAt(0) === "-") return "prana"
  if (/(^|\/)\.\.(\/|$)/.test(candidate)) return "prana"
  return candidate
}

// Clamps optional background polling interval: 0 = disabled, else 10..300 seconds.
function clampRefreshSeconds(value) {
  var parsed = parseInt(String(value === undefined || value === null ? "0" : value), 10)
  if (isNaN(parsed) || parsed <= 0) return 0
  return Math.max(10, Math.min(300, parsed))
}

// Clamps default timed lease duration to 5..240 minutes (default 30).
function clampDefaultLeaseMinutes(value) {
  if (value === undefined || value === null || typeof value === "boolean") return 30
  if (typeof value === "string" && value.trim() === "") return 30
  var parsed = Number(value)
  if (!isFinite(parsed)) return 30
  return Math.max(5, Math.min(240, Math.floor(parsed)))
}

// Builds 4 sorted unique TTL buckets starting with 0 (Permanent) and always
// including the user's clamped defaultLeaseMinutes setting.
function buildTtlBuckets(defaultMinutes) {
  var def = clampDefaultLeaseMinutes(defaultMinutes)
  var buckets = [15, 30, 60]
  if (buckets.indexOf(def) === -1) {
    if (def < 15) {
      buckets[0] = def
    } else {
      buckets[1] = def
    }
  }
  var unique = []
  for (var i = 0; i < buckets.length; i++) {
    if (unique.indexOf(buckets[i]) === -1) unique.push(buckets[i])
  }
  unique.sort(function(a, b) { return a - b })
  return [0].concat(unique)
}

function normalizeBarMetric(value) {
  var key = sanitizePlainText(value, 24).toLowerCase()
  return ALLOWED_BAR_METRICS[key] ? key : "off"
}

function isValidSceneName(name) {
  if (typeof name !== "string") return false
  if (name.length < 1 || name.length > 64) return false
  if (name === "." || name === "..") return false
  return /^[A-Za-z0-9._-]+$/.test(name)
}

function isValidRemediationId(id) {
  if (typeof id !== "string") return false
  if (id.length < 1 || id.length > 64) return false
  if (id.charAt(0) === "-") return false
  return /^[A-Za-z0-9._:-]+$/.test(id)
}

function isValidAudioPresetName(name) {
  if (typeof name !== "string") return false
  if (name.length < 1 || name.length > 64) return false
  if (name === "." || name === "..") return false
  if (name.charAt(0) === "-" || name.charAt(0) === ".") return false
  if (name.indexOf("..") !== -1) return false
  return /^[A-Za-z0-9._-]+$/.test(name)
}

function normalizeBtCodec(codec) {
  if (typeof codec !== "string") return ""
  if (/[\u0000-\u001F\u007F]/.test(codec)) return ""
  var norm = codec.trim().toLowerCase().replace(/[\s_]+/g, "-")
  if (norm === "aptxhd") norm = "aptx-hd"
  if (norm === "sbcxq") norm = "sbc-xq"
  return ALLOWED_BT_CODECS[norm] ? norm : ""
}

function parsePranaVersion(raw) {
  if (typeof raw !== "string") return null
  var clean = sanitizePlainText(raw, 64)
  if (clean.length === 0) return null
  var m = clean.match(/(?:^|\s)v?(\d+)\.(\d+)\.(\d+)(?:[-+][A-Za-z0-9._-]+)?(?:\s|$)/)
  if (!m) return null
  var major = parseInt(m[1], 10)
  var minor = parseInt(m[2], 10)
  var patch = parseInt(m[3], 10)
  if (isNaN(major) || isNaN(minor) || isNaN(patch)) return null
  return {
    raw: clean,
    major: major,
    minor: minor,
    patch: patch,
    isV3: major > 0 || minor >= 3
  }
}

function _asJsonObject(raw, maxBytes) {
  if (typeof raw === "string") return safeJsonParse(raw, maxBytes)
  if (raw && typeof raw === "object" && !Array.isArray(raw)) return raw
  return null
}

function _cleanAbsoluteBaseDir(dir) {
  if (typeof dir !== "string") return ""
  if (/[\u0000-\u001F\u007F]/.test(dir)) return ""
  var trimmed = dir.trim()
  if (trimmed.length === 0 || trimmed.charAt(0) !== "/") return ""
  if (/(^|\/)\.\.(\/|$)/.test(trimmed)) return ""
  var stripped = trimmed.replace(/\/+$/, "")
  return stripped.length > 0 ? stripped : ""
}

// Resolves deduplicated prana-daemon Unix socket paths in v0.3.0 precedence
// order (never includes /tmp/prana.sock).
function resolveDaemonSocketPaths(xdgRuntimeDir, xdgStateHome, homeDir) {
  var out = []
  function add(path) {
    if (path && out.indexOf(path) === -1) out.push(path)
  }

  var runtime = _cleanAbsoluteBaseDir(xdgRuntimeDir)
  if (runtime) add(runtime + "/prana.sock")

  var stateHome = _cleanAbsoluteBaseDir(xdgStateHome)
  if (stateHome) add(stateHome + "/prana/prana.sock")

  var home = _cleanAbsoluteBaseDir(homeDir)
  if (home) add(home + "/.local/state/prana/prana.sock")

  return out
}

// -----------------------------------------------------------------------------
// Humanizers & Format Helpers
// -----------------------------------------------------------------------------

function humanizeToken(token) {
  if (token === undefined || token === null) return ""
  var clean = sanitizePlainText(token, 64)
  if (clean.length === 0) return ""
  if (Object.prototype.hasOwnProperty.call(HUMANIZE_TOKEN_MAP, clean)) {
    return HUMANIZE_TOKEN_MAP[clean]
  }
  var lower = clean.toLowerCase()
  if (Object.prototype.hasOwnProperty.call(HUMANIZE_TOKEN_MAP, lower)) {
    return HUMANIZE_TOKEN_MAP[lower]
  }
  var words = clean.replace(/[_-]+/g, " ").trim().split(/\s+/)
  for (var i = 0; i < words.length; i++) {
    var w = words[i]
    if (w.length > 0) words[i] = w.charAt(0).toUpperCase() + w.slice(1)
  }
  return words.join(" ")
}

function formatProfileSummary(profile, eppSummary) {
  var p = humanizeToken(profile)
  var e = humanizeToken(eppSummary)
  if (p && e) {
    if (p.toLowerCase() === e.toLowerCase()) return p
    return p + " \u00B7 " + e
  }
  return p || e || ""
}

// Single-pass positional placeholder substitution (%1, %2, ...) so dynamic text
// containing "%2" can never be expanded by a subsequent argument.
function formatTemplate(template, args) {
  var tpl = template === undefined || template === null ? "" : String(template)
  if (!Array.isArray(args) || args.length === 0) return tpl
  return tpl.replace(/%([1-9]\d*)/g, function(match, numStr) {
    var idx = parseInt(numStr, 10) - 1
    if (idx < 0 || idx >= args.length) return match
    var val = args[idx]
    return val === undefined || val === null ? "" : String(val)
  })
}

function nextPreset(currentPreset) {
  var idx = PRESET_CYCLE_ORDER.indexOf(currentPreset)
  if (idx === -1) return "balanced"
  return PRESET_CYCLE_ORDER[(idx + 1) % PRESET_CYCLE_ORDER.length]
}

function nextProfileChoice(currentProfile, choices) {
  if (!Array.isArray(choices) || choices.length === 0) return ""
  var list = []
  for (var i = 0; i < choices.length; i++) {
    if (typeof choices[i] === "string" && choices[i].length > 0 && list.indexOf(choices[i]) === -1) {
      list.push(choices[i])
    }
  }
  if (list.length === 0) return ""
  var idx = list.indexOf(currentProfile)
  if (idx === -1) return list[0]
  return list[(idx + 1) % list.length]
}

function nextBarMetric(currentMetric) {
  var norm = normalizeBarMetric(currentMetric)
  var idx = BAR_METRIC_CYCLE_ORDER.indexOf(norm)
  return BAR_METRIC_CYCLE_ORDER[(idx + 1) % BAR_METRIC_CYCLE_ORDER.length]
}

function presetIconGlyph(preset) {
  var p = sanitizePlainText(preset, 24).toLowerCase()
  if (p === "quiet" || p === "low-power") return ICON_QUIET
  if (p === "performance") return ICON_PERF
  return ICON_BALANCED
}

// -----------------------------------------------------------------------------
// Severity & Bar Metrics
// -----------------------------------------------------------------------------

// Chooses the bar glyph by priority: error/failure > active dGPU > idle laptop.
function barIconGlyph(dgpuStatus, failCount, hasError) {
  if (hasError || failCount > 0) return ICON_ALERT
  if (dgpuStatus === "active") return ICON_DGPU
  return ICON_LAPTOP
}

// Highlights urgent states on failures, CLI errors, active dGPU while
// discharging on battery, or package temperature >= 95°C (95000 mC).
function isUrgentState(dgpuStatus, discharging, failCount, hasError, pkgTempMc) {
  return !!(
    hasError ||
    failCount > 0 ||
    (dgpuStatus === "active" && discharging === true) ||
    (typeof pkgTempMc === "number" && isFinite(pkgTempMc) && pkgTempMc >= 95000)
  )
}

function isWarningState(doctor, hasError) {
  if (typeof doctor === "number") {
    return !!(
      doctor > 0 ||
      arguments[1] === true ||
      arguments[2] === true ||
      arguments[3] === true ||
      arguments[4] === "Fast"
    )
  }
  if (hasError || !doctor) return false
  return !!(
    doctor.warnCount > 0 ||
    doctor.thermaldClamp === true ||
    doctor.ppdDrift === true ||
    doctor.usbPdUnderpowered === true ||
    doctor.chargeType === "Fast"
  )
}

function severityTier(doctor, gpu, hasError) {
  var dgpuStatus = gpu ? gpu.dgpuStatus : (doctor ? doctor.dgpuStatus : "unknown")
  var discharging = doctor ? doctor.discharging === true : false
  var failCount = doctor ? nonNegInt(doctor.failCount) : 0
  var pkgTempMc = doctor ? doctor.pkgTempMc : null
  if (isUrgentState(dgpuStatus, discharging, failCount, hasError, pkgTempMc)) return "urgent"
  if (isWarningState(doctor, hasError)) return "warning"
  return "normal"
}

// Computes remaining milliseconds for a daemon lease anchored to CLOCK_MONOTONIC.
function leaseRemainingMs(lease, refMonotonicNs, refWallMs, nowWallMs) {
  if (!lease || typeof lease !== "object") return 0
  var expiresAtNs = typeof lease.expiresAtNs === "number" && isFinite(lease.expiresAtNs)
    ? lease.expiresAtNs
    : (typeof lease.expiresMonotonicNs === "number" && isFinite(lease.expiresMonotonicNs)
        ? lease.expiresMonotonicNs
        : null)
  if (lease.conditionHeld === true && (expiresAtNs === null || expiresAtNs <= 0)) return null
  if (expiresAtNs === null || expiresAtNs <= 0) return 0
  if (typeof refMonotonicNs !== "number" || !isFinite(refMonotonicNs) || refMonotonicNs <= 0) {
    var created = typeof lease.createdAtNs === "number" && isFinite(lease.createdAtNs)
      ? lease.createdAtNs
      : 0
    return Math.max(0, Math.round((expiresAtNs - created) / 1000000))
  }
  var refW = typeof refWallMs === "number" && isFinite(refWallMs) ? refWallMs : 0
  var nowW = typeof nowWallMs === "number" && isFinite(nowWallMs) ? nowWallMs : 0
  var elapsedMs = Math.max(0, nowW - refW)
  var estNowNs = refMonotonicNs + elapsedMs * 1000000
  return Math.max(0, Math.round((expiresAtNs - estNowNs) / 1000000))
}

function durationParts(ms) {
  if (typeof ms !== "number" || !isFinite(ms) || ms <= 0) {
    return { hours: 0, minutes: 0, seconds: 0 }
  }
  if (ms < 60000) {
    var secs = Math.ceil(ms / 1000)
    if (secs >= 60) return { hours: 0, minutes: 1, seconds: 0 }
    return { hours: 0, minutes: 0, seconds: secs }
  }
  var totalMinutes = Math.ceil(ms / 60000)
  return {
    hours: Math.floor(totalMinutes / 60),
    minutes: totalMinutes % 60,
    seconds: 0
  }
}

function barMetricData(metricMode, doctor, leases, refMonotonicNs, refWallMs, nowWallMs) {
  var mode = normalizeBarMetric(metricMode)
  if (mode === "temp") {
    var temp = doctor && typeof doctor.pkgTempMc === "number" && isFinite(doctor.pkgTempMc)
      ? Math.round(doctor.pkgTempMc / 1000)
      : null
    return { kind: "temp", value: temp, visible: temp !== null }
  }
  if (mode === "watts") {
    var watts = null
    if (doctor && typeof doctor.batPowerUw === "number" && isFinite(doctor.batPowerUw) && doctor.batPowerUw > 0) {
      watts = doctor.batPowerUw / 1000000.0
    } else if (doctor && typeof doctor.usbPdPowerUw === "number" && isFinite(doctor.usbPdPowerUw) && doctor.usbPdPowerUw > 0) {
      watts = doctor.usbPdPowerUw / 1000000.0
    }
    return { kind: "watts", value: watts, visible: watts !== null }
  }
  if (mode === "lease") {
    if (!Array.isArray(leases) || leases.length === 0) {
      return { kind: "lease", remainingMs: null, visible: false }
    }
    var minMs = null
    for (var i = 0; i < leases.length; i++) {
      var l = leases[i]
      if (!l || typeof l !== "object") continue
      var hasExpiry = (typeof l.expiresAtNs === "number" && isFinite(l.expiresAtNs))
        || (typeof l.expiresMonotonicNs === "number" && isFinite(l.expiresMonotonicNs))
      if (!hasExpiry) continue
      var rem = leaseRemainingMs(l, refMonotonicNs, refWallMs, nowWallMs)
      if (rem !== null && rem > 0 && (minMs === null || rem < minMs)) minMs = rem
    }
    return { kind: "lease", remainingMs: minMs, visible: minMs !== null && minMs > 0 }
  }
  return { kind: "off", value: null, visible: false }
}

// -----------------------------------------------------------------------------
// Parsers
// -----------------------------------------------------------------------------

function parseClientEntries(rawClients) {
  var clients = []
  var validTotal = 0
  if (!Array.isArray(rawClients)) {
    return { clients: clients, validTotal: 0 }
  }
  for (var i = 0; i < rawClients.length; i++) {
    var c = rawClients[i]
    if (!c || typeof c !== "object") continue
    validTotal += 1
    if (clients.length < MAX_CLIENTS) {
      var devCount = Array.isArray(c.device_paths)
        ? c.device_paths.length
        : nonNegInt(c.device_count)
      clients.push({
        pid: nonNegInt(c.pid),
        comm: sanitizePlainText(c.comm || "unknown", 36),
        deviceCount: devCount
      })
    }
  }
  return { clients: clients, validTotal: validTotal }
}

function _parseWakeBurst(obj) {
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return null
  var rawClients = Array.isArray(obj.clients) ? obj.clients : []
  var clients = []
  for (var i = 0; i < rawClients.length && clients.length < MAX_CLIENTS; i++) {
    var name = sanitizePlainText(rawClients[i], 48)
    if (name.length > 0) clients.push(name)
  }
  return {
    sampleIndex: nonNegInt(obj.sample_index),
    monotonicNs: finiteNumberOrNull(obj.monotonic_ns),
    deltaActiveMs: nonNegInt(obj.delta_active_ms),
    clients: clients
  }
}

function _parseRollbackEvent(obj) {
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return null
  return {
    id: nonNegInt(obj.id),
    knob: sanitizePlainText(obj.knob || "", 40),
    restoredTo: sanitizePlainText(obj.restored_to || "", 48),
    succeeded: obj.succeeded === true,
    error: sanitizePlainText(obj.error || "", 140),
    reason: sanitizePlainText(obj.reason || "", 32)
  }
}

// Parses `prana doctor --json` output into a bounded, sanitized view model.
function parseDoctor(raw) {
  var data = safeJsonParse(raw)
  if (!data || !data.summary || !data.dmi || !data.power || !data.gpu) return null

  var dmi = data.dmi || {}
  var bat = (data.power && data.power.bat0) || {}
  var adp = (data.power && data.power.adp0) || {}
  var fans = (data.power && data.power.fans) || {}
  var profile = (data.power && data.power.platform_profile) || {}
  var dgpu = (data.gpu && data.gpu.dgpu) || {}
  var summary = data.summary || {}

  var nonOkFindings = []
  var rawFindings = Array.isArray(data.findings) ? data.findings : []
  for (var i = 0; i < rawFindings.length && nonOkFindings.length < MAX_FINDINGS; i++) {
    var item = rawFindings[i]
    if (!item || (item.severity !== "warn" && item.severity !== "fail")) continue
    nonOkFindings.push({
      id: sanitizePlainText(item.id || "", 48),
      severity: item.severity === "fail" ? "fail" : "warn",
      category: sanitizePlainText(item.category, 24),
      title: sanitizePlainText(item.title, 96),
      detail: sanitizePlainText(item.detail, 120),
      hint: sanitizePlainText(item.hint || "", 120)
    })
  }

  var model = sanitizePlainText(dmi.product_family || dmi.product_name || "", 64)
  var bios = sanitizePlainText(dmi.bios_version || "", 24)
  var batStatus = sanitizePlainText(bat.status || "", 24)
  var batCap = finiteNumberOrNull(bat.capacity_pct)
  var dgpuStatus = sanitizePlainText(dgpu.runtime_status || "unknown", 24)
  var dgpuPresent = typeof dgpu.present === "boolean"
    ? dgpu.present
    : (typeof dgpu.runtime_status === "string" && dgpu.runtime_status.length > 0 && dgpu.runtime_status !== "absent" && dgpu.runtime_status !== "none")

  return {
    model: model,
    bios: bios,
    batteryCount: batCap !== null ? 1 : 0,
    batteryName: batCap !== null ? "BAT0" : "",
    dgpuPresent: dgpuPresent,
    acOnline: adp.online === true,
    discharging: batStatus === "Discharging",
    batCapacity: batCap,
    batHealthX10: finiteNumberOrNull(bat.health_pct_x10),
    batPowerUw: finiteNumberOrNull(bat.power_now_uw),
    batStatus: batStatus,
    chargeType: "",
    chargeStartThreshold: null,
    chargeEndThreshold: null,
    usbPdPowerUw: null,
    usbPdNegotiatedMaxUw: null,
    usbPdUnderpowered: false,
    daemonRunning: null,
    daemonActiveLeases: null,
    pkgTempMc: null,
    effectivePl1Uw: null,
    thermaldClamp: false,
    ppdProfile: "",
    ppdDrift: false,
    fan1Rpm: finiteNumberOrNull(fans.fan1_rpm),
    fan2Rpm: finiteNumberOrNull(fans.fan2_rpm),
    profile: sanitizePlainText(profile.current || "", 24),
    dgpuStatus: dgpuStatus,
    okCount: nonNegInt(summary.ok),
    warnCount: nonNegInt(summary.warn),
    failCount: nonNegInt(summary.fail),
    needsRootCount: nonNegInt(summary.needs_root),
    findings: nonOkFindings
  }
}

// Parses `prana ctl status --json` output, preserving nullability for optional
// cross-OEM switches and extracting writability + allowlisted profile choices.
function parseCtlStatus(raw) {
  var data = safeJsonParse(raw)
  if (!data || typeof data.is_target_model !== "boolean") return null

  var writableMap = {}
  var anyWritable = false
  var knobs = Array.isArray(data.knobs) ? data.knobs : []
  for (var i = 0; i < knobs.length && i < MAX_KNOBS; i++) {
    var k = knobs[i]
    if (!k || typeof k.name !== "string") continue
    var name = sanitizePlainText(k.name, 40)
    var canWrite = k.writable === true
    writableMap[name] = canWrite
    if (canWrite && name !== "charge_type") anyWritable = true
  }

  var profileChoices = []
  var rawChoices = Array.isArray(data.profile_choices) ? data.profile_choices : []
  for (var j = 0; j < rawChoices.length && profileChoices.length < MAX_CHOICES; j++) {
    var choice = sanitizePlainText(rawChoices[j], 24)
    if (ALLOWED_PROFILES[choice] && profileChoices.indexOf(choice) === -1) {
      profileChoices.push(choice)
    }
  }

  var presetChoices = []
  var rawPresets = Array.isArray(data.preset_choices) ? data.preset_choices : []
  for (var kIdx = 0; kIdx < rawPresets.length && presetChoices.length < MAX_CHOICES; kIdx++) {
    var preset = sanitizePlainText(rawPresets[kIdx], 24)
    if (ALLOWED_PRESETS[preset] && presetChoices.indexOf(preset) === -1) {
      presetChoices.push(preset)
    }
  }

  var rawActivePreset = sanitizePlainText(data.active_preset || "", 24)
  var activePreset = ALLOWED_PRESETS[rawActivePreset] ? rawActivePreset : ""

  var rawKbdLevel = finiteNumberOrNull(data.kbd_brightness)
  var rawMaxKbd = finiteNumberOrNull(data.kbd_max_brightness)
  var kbdMax = rawMaxKbd !== null
    ? Math.max(0, Math.floor(rawMaxKbd))
    : (rawKbdLevel !== null ? 2 : null)

  return {
    isTargetModel: data.is_target_model === true,
    conservation: optionalBool(data.conservation_mode),
    camera: optionalBool(data.camera_power),
    fnLock: optionalBool(data.fn_lock),
    usbCharging: optionalBool(data.usb_charging),
    profile: sanitizePlainText(data.platform_profile || "", 24),
    profileChoices: profileChoices,
    activePreset: activePreset,
    presetChoices: presetChoices,
    supportsPresets: presetChoices.length > 0,
    eppSummary: sanitizePlainText(data.epp_summary || "", 32),
    kbdBrightness: rawKbdLevel,
    kbdMaxBrightness: kbdMax,
    chargeStartThreshold: finiteNumberOrNull(data.charge_start_threshold),
    chargeEndThreshold: finiteNumberOrNull(data.charge_end_threshold),
    writable: writableMap,
    anyWritable: anyWritable
  }
}

// Parses `prana audio status --json` output into a bounded speaker tuning view model.
function parseAudioStatus(raw) {
  var data = safeJsonParse(raw)
  if (!data || !Array.isArray(data.available_modes)) return null

  var availableModes = []
  for (var i = 0; i < data.available_modes.length && availableModes.length < MAX_CHOICES; i++) {
    var mode = sanitizePlainText(data.available_modes[i], 24)
    if (ALLOWED_AUDIO_MODES[mode] && availableModes.indexOf(mode) === -1) {
      availableModes.push(mode)
    }
  }

  var rawActive = sanitizePlainText(data.active_mode || "", 24)
  var activeMode = ALLOWED_AUDIO_MODES[rawActive] || rawActive === "mixed" ? rawActive : ""

  return {
    activeMode: activeMode,
    availableModes: availableModes,
    backend: sanitizePlainText(data.backend_label || data.audio_backend || "", 32),
    restartFree: data.restart_free === true,
    noSuspendInstalled: data.no_suspend_installed === true,
    quadAmpReady: data.quad_amp_ready === true,
    ready: data.ready === true && availableModes.length > 0
  }
}

// Parses `prana gpu clients --json` output into a bounded list of active dGPU clients.
function parseGpuClients(raw) {
  var data = safeJsonParse(raw)
  if (!data || !Array.isArray(data.clients)) return null

  var clientRes = parseClientEntries(data.clients)
  var dgpuStatus = sanitizePlainText(data.dgpu_runtime_status || "unknown", 24)

  return {
    present: dgpuStatus !== "absent" && dgpuStatus !== "none",
    dgpuPresent: dgpuStatus !== "absent" && dgpuStatus !== "none",
    dgpuStatus: dgpuStatus,
    powerControl: sanitizePlainText(data.dgpu_power_control || "", 16),
    unreadablePids: nonNegInt(data.unreadable_pids),
    observabilityGap: sanitizePlainText(data.observability_gap || "", 140),
    clients: clientRes.clients,
    totalClients: clientRes.validTotal,
    overflowCount: Math.max(0, clientRes.validTotal - clientRes.clients.length),
    clientsHydrated: true
  }
}

// Parses atomic `prana status --json` (schema_version: 2) into the unified
// cross-OEM view model, including inline `dgpu_clients` when present.
function parseStatus(raw) {
  var data = safeJsonParse(raw)
  if (!data || data.schema_version !== 2 || !data.summary || typeof data.summary !== "object") return null

  var summary = data.summary || {}
  var ctlWritableRaw = data.ctl_writable && typeof data.ctl_writable === "object" ? data.ctl_writable : {}
  var ctlValuesRaw = data.ctl_values && typeof data.ctl_values === "object" ? data.ctl_values : {}

  var writableMap = {}
  var anyWritable = false
  var shortKeys = Object.keys(STATUS_WRITABLE_KEY_MAP)
  for (var wk = 0; wk < shortKeys.length; wk++) {
    var shortKey = shortKeys[wk]
    var canonicalKey = STATUS_WRITABLE_KEY_MAP[shortKey]
    var canWrite = ctlWritableRaw[shortKey] === true
    writableMap[canonicalKey] = canWrite
    if (canWrite && canonicalKey !== "charge_type") anyWritable = true
  }

  var issues = []
  var rawIssues = Array.isArray(data.issues) ? data.issues : []
  for (var i = 0; i < rawIssues.length && issues.length < MAX_FINDINGS; i++) {
    var item = rawIssues[i]
    if (!item || (item.severity !== "warn" && item.severity !== "fail")) continue
    issues.push({
      id: sanitizePlainText(item.id || "", 48),
      severity: item.severity === "fail" ? "fail" : "warn",
      category: sanitizePlainText(item.category || "", 24),
      title: sanitizePlainText(item.title || "", 96),
      detail: sanitizePlainText(item.detail || "", 120),
      hint: sanitizePlainText(item.hint || "", 120)
    })
  }

  var audioModes = []
  var rawAudioModes = Array.isArray(data.audio_available_modes) ? data.audio_available_modes : []
  for (var am = 0; am < rawAudioModes.length && audioModes.length < MAX_CHOICES; am++) {
    var mode = sanitizePlainText(rawAudioModes[am], 24)
    if (ALLOWED_AUDIO_MODES[mode] && audioModes.indexOf(mode) === -1) {
      audioModes.push(mode)
    }
  }
  var rawAudioActive = sanitizePlainText(data.audio_mode || "", 24)
  var audioActive = ALLOWED_AUDIO_MODES[rawAudioActive] || rawAudioActive === "mixed" ? rawAudioActive : ""

  var rawProfile = sanitizePlainText(data.platform_profile || "", 24)
  var profile = ALLOWED_PROFILES[rawProfile] ? rawProfile : ""
  var rawPreset = sanitizePlainText(data.active_preset || "", 24)
  var activePreset = ALLOWED_PRESETS[rawPreset] ? rawPreset : ""
  var rawPpd = sanitizePlainText(data.ppd_profile || "", 24)
  var batStatus = sanitizePlainText(data.battery_status || "", 24)
  var batPct = finiteNumberOrNull(data.battery_pct)
  var batteryCount = typeof data.battery_count === "number"
    ? nonNegInt(data.battery_count)
    : (batPct !== null ? 1 : 0)
  var batteryName = sanitizePlainText(data.battery_name || "", 32)
  var chargeType = sanitizePlainText(data.charge_type || "", 24)
  var chargeStart = finiteNumberOrNull(data.charge_start_threshold)
  var chargeEnd = finiteNumberOrNull(data.charge_end_threshold)
  var dgpuStatus = sanitizePlainText(data.dgpu_status || "unknown", 24)
  var dgpuPowerControl = sanitizePlainText(data.dgpu_power_control || "", 16)
  var dgpuPresent = typeof data.dgpu_present === "boolean"
    ? data.dgpu_present
    : (
        (typeof data.dgpu_status === "string" && data.dgpu_status.length > 0 && data.dgpu_status !== "absent" && data.dgpu_status !== "none") ||
        (typeof data.dgpu_power_control === "string" && data.dgpu_power_control.length > 0)
      )

  var rawKbdLevel = finiteNumberOrNull(ctlValuesRaw.kbd_level)
  var rawMaxKbd = finiteNumberOrNull(ctlValuesRaw.kbd_max)
  var kbdMax = rawMaxKbd !== null
    ? Math.max(0, Math.floor(rawMaxKbd))
    : (rawKbdLevel !== null ? 2 : null)

  var totalClients = nonNegInt(data.dgpu_client_count)
  var clients = []
  var overflowCount = 0
  var clientsHydrated = false
  if (Array.isArray(data.dgpu_clients)) {
    var clientRes = parseClientEntries(data.dgpu_clients)
    clients = clientRes.clients
    totalClients = Math.max(totalClients, clientRes.validTotal)
    overflowCount = Math.max(0, totalClients - clients.length)
    clientsHydrated = true
  } else {
    clientsHydrated = (totalClients === 0)
  }

  var pkgTempMc = finiteNumberOrNull(data.pkg_temp_mc)
  var effectivePl1Uw = finiteNumberOrNull(data.effective_pl1_uw)

  return {
    schemaVersion: 2,
    doctor: {
      model: sanitizePlainText(data.model || "", 64),
      bios: sanitizePlainText(data.bios_version || "", 24),
      batteryCount: batteryCount,
      batteryName: batteryName,
      dgpuPresent: dgpuPresent,
      acOnline: data.ac_online === true,
      discharging: batStatus === "Discharging",
      batCapacity: batPct,
      batHealthX10: finiteNumberOrNull(data.battery_health_pct_x10),
      batPowerUw: finiteNumberOrNull(data.battery_power_uw),
      batStatus: batStatus,
      chargeType: chargeType,
      chargeStartThreshold: chargeStart,
      chargeEndThreshold: chargeEnd,
      usbPdPowerUw: finiteNumberOrNull(data.usb_pd_power_uw),
      usbPdNegotiatedMaxUw: finiteNumberOrNull(data.usb_pd_negotiated_max_uw),
      usbPdUnderpowered: data.usb_pd_underpowered === true,
      daemonRunning: optionalBool(data.daemon_running),
      daemonActiveLeases: finiteNumberOrNull(data.daemon_active_leases),
      pkgTempMc: pkgTempMc,
      effectivePl1Uw: effectivePl1Uw,
      thermaldClamp: data.thermald_clamp === true,
      ppdProfile: rawPpd,
      ppdDrift: data.ppd_drift === true,
      fan1Rpm: finiteNumberOrNull(data.fan1_rpm),
      fan2Rpm: finiteNumberOrNull(data.fan2_rpm),
      profile: profile,
      dgpuStatus: dgpuStatus,
      okCount: nonNegInt(summary.ok),
      warnCount: nonNegInt(summary.warn),
      failCount: nonNegInt(summary.fail),
      needsRootCount: nonNegInt(summary.needs_root),
      findings: issues
    },
    ctl: {
      isTargetModel: true,
      conservation: optionalBool(data.conservation_mode),
      camera: optionalBool(ctlValuesRaw.camera),
      fnLock: optionalBool(ctlValuesRaw.fn_lock),
      usbCharging: optionalBool(ctlValuesRaw.usb_charging),
      profile: profile,
      profileChoices: ["low-power", "balanced", "performance"],
      activePreset: activePreset,
      presetChoices: ["quiet", "balanced", "performance"],
      supportsPresets: true,
      eppSummary: sanitizePlainText(data.cpu_epp || "", 32),
      kbdBrightness: rawKbdLevel,
      kbdMaxBrightness: kbdMax,
      chargeStartThreshold: chargeStart,
      chargeEndThreshold: chargeEnd,
      writable: writableMap,
      anyWritable: anyWritable
    },
    audio: {
      activeMode: audioActive,
      availableModes: audioModes,
      backend: sanitizePlainText(data.audio_backend_label || data.audio_backend || "", 32),
      restartFree: data.audio_restart_free === true,
      noSuspendInstalled: data.audio_restart_free === true,
      quadAmpReady: data.audio_quad_amp_ready === true,
      ready: data.audio_ready === true && audioModes.length > 0
    },
    gpu: {
      present: dgpuPresent,
      dgpuPresent: dgpuPresent,
      dgpuStatus: dgpuStatus,
      powerControl: dgpuPowerControl,
      unreadablePids: nonNegInt(data.dgpu_unreadable_pids),
      observabilityGap: sanitizePlainText(data.dgpu_observability_gap || data.observability_gap || "", 140),
      clients: clients,
      totalClients: totalClients,
      overflowCount: overflowCount,
      clientsHydrated: clientsHydrated
    }
  }
}

// Parses structured v2 error JSON emitted on stdout by `prana ctl ... --json`,
// `prana audio set ... --json`, `prana profile apply ... --json`, or Phase 3 CLIs.
function parseControlError(raw, exitCode) {
  var data = _asJsonObject(raw)
  if (!data || data.ok !== false || !data.error || typeof data.error !== "object") return null
  var code = sanitizePlainText(data.error.code || "", 48)
  var message = sanitizePlainText(data.error.message || "", 140)
  var detail = sanitizePlainText(data.error.detail || "", 140)
  if (code.length === 0 && message.length === 0) return null
  return {
    code: code,
    message: message,
    detail: detail,
    command: sanitizePlainText(data.command || "", 48),
    exitCode: nonNegInt(exitCode)
  }
}

// Parses a `prana.watch.Sample` object (or JSON string) from daemon ring/events.
function parseWatchSample(sampleObj) {
  var data = typeof sampleObj === "string"
    ? safeJsonParse(sampleObj, MAX_DAEMON_JSON_BYTES)
    : sampleObj
  if (!data || typeof data !== "object" || Array.isArray(data)) return null

  var rawProfile = sanitizePlainText(data.platform_profile || "", 24)
  var platformProfile = ALLOWED_PROFILES[rawProfile] ? rawProfile : ""
  var rawPreset = sanitizePlainText(data.active_preset || "", 24)
  var activePreset = ALLOWED_PRESETS[rawPreset] ? rawPreset : ""
  var dgpuStatus = sanitizePlainText(data.dgpu_status || data.dgpu_runtime_status || "", 24)
  var dgpuDeltaActiveMs = finiteNumberOrNull(
    data.dgpu_delta_active_ms !== undefined ? data.dgpu_delta_active_ms
    : (data.dgpu_active_ms !== undefined ? data.dgpu_active_ms : data.dgpu_runtime_active_ms)
  )
  var dgpuDeltaSuspendedMs = finiteNumberOrNull(
    data.dgpu_delta_suspended_ms !== undefined ? data.dgpu_delta_suspended_ms
    : (data.dgpu_suspended_ms !== undefined ? data.dgpu_suspended_ms : data.dgpu_runtime_suspended_ms)
  )

  var dAct = dgpuDeltaActiveMs !== null && dgpuDeltaActiveMs >= 0 ? dgpuDeltaActiveMs : 0
  var dSusp = dgpuDeltaSuspendedMs !== null && dgpuDeltaSuspendedMs >= 0 ? dgpuDeltaSuspendedMs : 0
  var dgpuActivePct = (dAct + dSusp > 0)
    ? Math.max(0, Math.min(100, Math.round((dAct * 100) / (dAct + dSusp))))
    : (dgpuStatus === "active" ? 100 : 0)

  var clientRes = parseClientEntries(data.dgpu_clients)
  var dgpuClientCount = Math.max(nonNegInt(data.dgpu_client_count), clientRes.validTotal)

  var alerts = []
  var hasUnderpoweredAlert = false
  var rawAlerts = Array.isArray(data.alerts) ? data.alerts : []
  for (var i = 0; i < rawAlerts.length && alerts.length < 8; i++) {
    var a = rawAlerts[i]
    if (!a || typeof a !== "object") continue
    var alertId = sanitizePlainText(a.id || a.kind || "", 48)
    if (alertId === "PWR_UNDERPOWERED_CHARGER") hasUnderpoweredAlert = true
    alerts.push({
      id: alertId,
      severity: sanitizePlainText(a.severity || "", 16),
      message: sanitizePlainText(a.message || "", 140)
    })
  }

  var batPowerUw = finiteNumberOrNull(data.battery_power_uw)
  var pkgThrottle = finiteNumberOrNull(
    data.pkg_throttle_count_delta !== undefined ? data.pkg_throttle_count_delta
    : (data.pkg_throttle_delta !== undefined ? data.pkg_throttle_delta : data.throttle_pkg_delta)
  )
  var coreThrottle = finiteNumberOrNull(
    data.core_throttle_count_delta !== undefined ? data.core_throttle_count_delta
    : (data.core_throttle_delta !== undefined ? data.core_throttle_delta : data.throttle_core_delta)
  )

  return {
    sampleIndex: nonNegInt(data.sample_index),
    monotonicNs: finiteNumberOrNull(data.monotonic_ns),
    elapsedMs: nonNegInt(data.elapsed_ms),
    localTime: sanitizePlainText(data.local_time || "", 24),
    model: sanitizePlainText(data.model || "", 64),
    acOnline: optionalBool(data.ac_online),
    batteryStatus: sanitizePlainText(data.battery_status || "", 24),
    batteryPct: finiteNumberOrNull(data.battery_pct),
    batteryPowerUw: batPowerUw,
    batPowerUw: batPowerUw,
    conservationMode: optionalBool(data.conservation_mode),
    raplPkgPowerUw: finiteNumberOrNull(data.rapl_pkg_power_uw),
    pkgTempMc: finiteNumberOrNull(data.pkg_temp_mc),
    platformProfile: platformProfile,
    cpuEpp: sanitizePlainText(data.cpu_epp || "", 32),
    activePreset: activePreset,
    fan1Rpm: finiteNumberOrNull(data.fan1_rpm),
    fan2Rpm: finiteNumberOrNull(data.fan2_rpm),
    dgpuStatus: dgpuStatus,
    dgpuPowerControl: sanitizePlainText(data.dgpu_power_control || "", 16),
    dgpuDeltaActiveMs: dgpuDeltaActiveMs,
    dgpuDeltaSuspendedMs: dgpuDeltaSuspendedMs,
    dgpuActivePct: dgpuActivePct,
    dgpuPct: dgpuActivePct,
    dgpuClients: clientRes.clients,
    dgpuClientCount: dgpuClientCount,
    dgpuOverflowCount: Math.max(0, dgpuClientCount - clientRes.clients.length),
    dgpuUnreadablePids: nonNegInt(data.dgpu_unreadable_pids),
    dgpuObservabilityGap: sanitizePlainText(data.dgpu_observability_gap || "", 140),
    usbPdPowerUw: finiteNumberOrNull(data.usb_pd_power_uw),
    usbPdNegotiatedMaxUw: finiteNumberOrNull(data.usb_pd_negotiated_max_uw),
    usbPdUnderpowered: data.usb_pd_underpowered === true || hasUnderpoweredAlert,
    pkgThrottleCountDelta: pkgThrottle,
    coreThrottleCountDelta: coreThrottle,
    alerts: alerts,
    _present: {
      usbPdUnderpowered: Object.prototype.hasOwnProperty.call(data, "usb_pd_underpowered") || Array.isArray(data.alerts),
      usbPdPowerUw: Object.prototype.hasOwnProperty.call(data, "usb_pd_power_uw"),
      usbPdNegotiatedMaxUw: Object.prototype.hasOwnProperty.call(data, "usb_pd_negotiated_max_uw"),
      activePreset: Object.prototype.hasOwnProperty.call(data, "active_preset"),
      fan1Rpm: Object.prototype.hasOwnProperty.call(data, "fan1_rpm"),
      fan2Rpm: Object.prototype.hasOwnProperty.call(data, "fan2_rpm"),
      observabilityGap: Object.prototype.hasOwnProperty.call(data, "dgpu_observability_gap"),
      platformProfile: Object.prototype.hasOwnProperty.call(data, "platform_profile"),
      cpuEpp: Object.prototype.hasOwnProperty.call(data, "cpu_epp"),
      batteryPowerUw: Object.prototype.hasOwnProperty.call(data, "battery_power_uw"),
      pkgTempMc: Object.prototype.hasOwnProperty.call(data, "pkg_temp_mc")
    }
  }
}

// Merges live `WatchSample` telemetry into existing `{ doctor, ctl, audio, gpu }`
// state without clobbering `status.Report` metadata.
function mergeSampleIntoState(state, sample) {
  var prevDoc = state && state.doctor ? state.doctor : null
  var prevCtl = state && state.ctl ? state.ctl : null
  var prevAudio = state && state.audio ? state.audio : null
  var prevGpu = state && state.gpu ? state.gpu : null

  if (!sample || typeof sample !== "object") {
    return { doctor: prevDoc, ctl: prevCtl, audio: prevAudio, gpu: prevGpu }
  }

  function hasField(presentKey, propKey) {
    if (sample._present && typeof sample._present === "object") {
      return sample._present[presentKey] === true
    }
    return Object.prototype.hasOwnProperty.call(sample, propKey)
  }

  var sampleUnderpowered = false
  if (Array.isArray(sample.alerts)) {
    for (var i = 0; i < sample.alerts.length; i++) {
      if (sample.alerts[i] && sample.alerts[i].id === "PWR_UNDERPOWERED_CHARGER") {
        sampleUnderpowered = true
        break
      }
    }
  }

  var hasUnderpowered = hasField("usbPdUnderpowered", "usbPdUnderpowered") ||
    (!sample._present && Array.isArray(sample.alerts))
  var nextUnderpowered = hasUnderpowered
    ? (sample.usbPdUnderpowered === true || sampleUnderpowered)
    : (prevDoc ? prevDoc.usbPdUnderpowered === true : false)

  var batStatus = sample.batteryStatus || (prevDoc ? prevDoc.batStatus : "")
  var batPct = sample.batteryPct !== null && sample.batteryPct !== undefined
    ? sample.batteryPct
    : (prevDoc ? prevDoc.batCapacity : null)
  var dgpuStatus = sample.dgpuStatus || (prevDoc ? prevDoc.dgpuStatus : "unknown")
  var dgpuPresent = prevDoc && typeof prevDoc.dgpuPresent === "boolean"
    ? prevDoc.dgpuPresent
    : (dgpuStatus !== "" && dgpuStatus !== "unknown" && dgpuStatus !== "absent" && dgpuStatus !== "none")

  var nextDoc = {
    model: prevDoc ? prevDoc.model : (sample.model || ""),
    bios: prevDoc ? prevDoc.bios : "",
    batteryCount: prevDoc && typeof prevDoc.batteryCount === "number"
      ? prevDoc.batteryCount
      : (batPct !== null ? 1 : 0),
    batteryName: prevDoc ? (prevDoc.batteryName || "") : "",
    dgpuPresent: dgpuPresent,
    acOnline: sample.acOnline !== null && sample.acOnline !== undefined
      ? sample.acOnline
      : (prevDoc ? prevDoc.acOnline : false),
    discharging: batStatus === "Discharging",
    batCapacity: batPct,
    batHealthX10: prevDoc ? prevDoc.batHealthX10 : null,
    batPowerUw: hasField("batteryPowerUw", "batteryPowerUw")
      ? (sample.batteryPowerUw !== undefined ? sample.batteryPowerUw : null)
      : (prevDoc ? prevDoc.batPowerUw : null),
    batStatus: batStatus,
    chargeType: prevDoc ? (prevDoc.chargeType || "") : "",
    chargeStartThreshold: prevDoc ? prevDoc.chargeStartThreshold : null,
    chargeEndThreshold: prevDoc ? prevDoc.chargeEndThreshold : null,
    usbPdPowerUw: hasField("usbPdPowerUw", "usbPdPowerUw")
      ? (sample.usbPdPowerUw !== undefined ? sample.usbPdPowerUw : null)
      : (prevDoc ? prevDoc.usbPdPowerUw : null),
    usbPdNegotiatedMaxUw: hasField("usbPdNegotiatedMaxUw", "usbPdNegotiatedMaxUw")
      ? (sample.usbPdNegotiatedMaxUw !== undefined ? sample.usbPdNegotiatedMaxUw : null)
      : (prevDoc ? prevDoc.usbPdNegotiatedMaxUw : null),
    usbPdUnderpowered: nextUnderpowered,
    daemonRunning: true,
    daemonActiveLeases: prevDoc ? prevDoc.daemonActiveLeases : null,
    pkgTempMc: hasField("pkgTempMc", "pkgTempMc")
      ? (sample.pkgTempMc !== undefined ? sample.pkgTempMc : null)
      : (prevDoc ? prevDoc.pkgTempMc : null),
    effectivePl1Uw: prevDoc ? prevDoc.effectivePl1Uw : null,
    thermaldClamp: prevDoc ? prevDoc.thermaldClamp === true : false,
    ppdProfile: prevDoc ? (prevDoc.ppdProfile || "") : "",
    ppdDrift: prevDoc ? prevDoc.ppdDrift === true : false,
    fan1Rpm: hasField("fan1Rpm", "fan1Rpm")
      ? (sample.fan1Rpm !== undefined ? sample.fan1Rpm : null)
      : (prevDoc ? prevDoc.fan1Rpm : null),
    fan2Rpm: hasField("fan2Rpm", "fan2Rpm")
      ? (sample.fan2Rpm !== undefined ? sample.fan2Rpm : null)
      : (prevDoc ? prevDoc.fan2Rpm : null),
    profile: hasField("platformProfile", "platformProfile")
      ? (sample.platformProfile || "")
      : (prevDoc ? prevDoc.profile : ""),
    dgpuStatus: dgpuStatus,
    okCount: prevDoc ? prevDoc.okCount : 0,
    warnCount: prevDoc ? prevDoc.warnCount : 0,
    failCount: prevDoc ? prevDoc.failCount : 0,
    needsRootCount: prevDoc ? prevDoc.needsRootCount : 0,
    findings: prevDoc ? prevDoc.findings : []
  }

  var nextCtl = null
  if (prevCtl) {
    nextCtl = {
      isTargetModel: prevCtl.isTargetModel,
      conservation: sample.conservationMode !== null && sample.conservationMode !== undefined
        ? sample.conservationMode
        : prevCtl.conservation,
      camera: prevCtl.camera,
      fnLock: prevCtl.fnLock,
      usbCharging: prevCtl.usbCharging,
      profile: hasField("platformProfile", "platformProfile")
        ? (sample.platformProfile || "")
        : prevCtl.profile,
      profileChoices: prevCtl.profileChoices,
      activePreset: hasField("activePreset", "activePreset")
        ? (sample.activePreset || "")
        : prevCtl.activePreset,
      presetChoices: prevCtl.presetChoices,
      supportsPresets: prevCtl.supportsPresets,
      eppSummary: hasField("cpuEpp", "cpuEpp")
        ? (sample.cpuEpp || "")
        : prevCtl.eppSummary,
      kbdBrightness: prevCtl.kbdBrightness,
      kbdMaxBrightness: prevCtl.kbdMaxBrightness,
      chargeStartThreshold: prevCtl.chargeStartThreshold,
      chargeEndThreshold: prevCtl.chargeEndThreshold,
      writable: prevCtl.writable,
      anyWritable: prevCtl.anyWritable
    }
  }

  var nextGpu = {
    present: prevGpu && typeof prevGpu.present === "boolean" ? prevGpu.present : dgpuPresent,
    dgpuPresent: prevGpu && typeof prevGpu.present === "boolean" ? prevGpu.present : dgpuPresent,
    dgpuStatus: sample.dgpuStatus || (prevGpu ? prevGpu.dgpuStatus : "unknown"),
    powerControl: sample.dgpuPowerControl || (prevGpu ? prevGpu.powerControl : ""),
    unreadablePids: sample.dgpuUnreadablePids !== undefined
      ? nonNegInt(sample.dgpuUnreadablePids)
      : (prevGpu ? prevGpu.unreadablePids : 0),
    observabilityGap: hasField("observabilityGap", "dgpuObservabilityGap")
      ? (sample.dgpuObservabilityGap || "")
      : (prevGpu ? (prevGpu.observabilityGap || "") : ""),
    clients: Array.isArray(sample.dgpuClients) ? sample.dgpuClients : [],
    totalClients: nonNegInt(sample.dgpuClientCount),
    overflowCount: nonNegInt(sample.dgpuOverflowCount),
    clientsHydrated: true
  }

  return {
    doctor: nextDoc,
    ctl: nextCtl,
    audio: prevAudio,
    gpu: nextGpu
  }
}

function parseDaemonLease(obj) {
  var data = typeof obj === "string" ? safeJsonParse(obj, MAX_DAEMON_JSON_BYTES) : obj
  if (!data || typeof data !== "object" || Array.isArray(data)) return null
  var id = nonNegInt(data.id)
  var knob = sanitizePlainText(data.knob || "", 40)
  if (id < 1 || knob.length === 0) return null
  var expiresAtNs = finiteNumberOrNull(
    data.expires_at_ns !== undefined ? data.expires_at_ns : data.expires_monotonic_ns
  )
  var appliedRaw = data.applied !== undefined && data.applied !== null
    ? data.applied
    : (data.value !== undefined && data.value !== null ? data.value : "")
  return {
    id: id,
    knob: knob,
    previous: sanitizePlainText(data.previous || "", 48),
    applied: sanitizePlainText(appliedRaw, 48),
    createdAtNs: finiteNumberOrNull(data.created_at_ns),
    expiresAtNs: expiresAtNs,
    owner: data.owner === "policy" ? "policy" : "manual",
    policyRule: sanitizePlainText(data.policy_rule || "", 64),
    conditionHeld: data.condition_held === true,
    reason: sanitizePlainText(data.reason || "", 120)
  }
}

function parseDaemonStatus(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data || data.ok === false) return null
  return {
    ok: true,
    tickCount: nonNegInt(data.tick_count),
    activeLeases: nonNegInt(data.active_leases),
    expiredRollbacks: nonNegInt(data.expired_rollbacks),
    ringLen: nonNegInt(data.ring_len),
    wakeBurstsCount: nonNegInt(data.wake_bursts_count),
    latestSample: data.latest_sample ? parseWatchSample(data.latest_sample) : null,
    crashRecoveries: nonNegInt(data.crash_recoveries),
    rehydratedLeases: nonNegInt(data.rehydrated_leases)
  }
}

function parseDaemonRing(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data || data.ok === false || !Array.isArray(data.samples)) return null

  var samples = []
  var startIdx = data.samples.length > MAX_RING_SAMPLES
    ? data.samples.length - MAX_RING_SAMPLES
    : 0
  for (var i = startIdx; i < data.samples.length; i++) {
    var parsed = parseWatchSample(data.samples[i])
    if (parsed) samples.push(parsed)
  }

  var wakeBursts = []
  var rawBursts = Array.isArray(data.wake_bursts) ? data.wake_bursts : []
  var burstStart = rawBursts.length > MAX_FINDINGS ? rawBursts.length - MAX_FINDINGS : 0
  for (var b = burstStart; b < rawBursts.length; b++) {
    var wb = _parseWakeBurst(rawBursts[b])
    if (wb) wakeBursts.push(wb)
  }

  return {
    samples: samples,
    wakeBursts: wakeBursts
  }
}

function parseDaemonLeases(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data || data.ok === false || !Array.isArray(data.leases)) return null

  var leases = []
  for (var i = 0; i < data.leases.length && leases.length < MAX_LEASES; i++) {
    var parsed = parseDaemonLease(data.leases[i])
    if (parsed) leases.push(parsed)
  }

  return {
    leases: leases,
    expiredRollbacks: nonNegInt(data.expired_rollbacks),
    failedRollbacks: nonNegInt(data.failed_rollbacks)
  }
}

function _parsePolicyRules(rawRules) {
  var rules = []
  if (!Array.isArray(rawRules)) return rules
  for (var i = 0; i < rawRules.length && rules.length < MAX_POLICY_RULES; i++) {
    var r = rawRules[i]
    if (!r || typeof r !== "object") continue
    var id = sanitizePlainText(r.id || "", 64)
    if (id.length === 0) continue
    rules.push({
      id: id,
      enabled: r.enabled === true,
      description: sanitizePlainText(r.description || "", 120),
      actionKind: sanitizePlainText(r.action_kind || "", 32),
      currentlyMatched: r.currently_matched === true,
      activeLeaseId: finiteNumberOrNull(r.active_lease_id),
      yieldedToManual: r.yielded_to_manual === true
    })
  }
  return rules
}

function parseDaemonPolicyStatus(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data || data.ok === false) return null
  var countRaw = data.rule_count !== undefined ? data.rule_count : data.rules_count
  return {
    policyPath: sanitizePlainText(data.policy_path || data.path || "", 200),
    loaded: data.loaded === true,
    loadError: sanitizePlainText(data.load_error || "", 140),
    ruleCount: nonNegInt(countRaw),
    rules: _parsePolicyRules(data.rules)
  }
}

function parseDaemonPolicyReload(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data) return null
  var hasPolicyField = (
    Object.prototype.hasOwnProperty.call(data, "policy_path") ||
    Object.prototype.hasOwnProperty.call(data, "path") ||
    Object.prototype.hasOwnProperty.call(data, "loaded") ||
    Object.prototype.hasOwnProperty.call(data, "reloaded") ||
    Object.prototype.hasOwnProperty.call(data, "load_error") ||
    Object.prototype.hasOwnProperty.call(data, "rule_count") ||
    Object.prototype.hasOwnProperty.call(data, "rules_count") ||
    Object.prototype.hasOwnProperty.call(data, "rules")
  )
  if (typeof data.ok !== "boolean" && !hasPolicyField) return null
  var countRaw = data.rule_count !== undefined ? data.rule_count : data.rules_count
  var errRaw = ""
  if (typeof data.error === "string") {
    errRaw = data.error
  } else if (data.error && typeof data.error === "object") {
    errRaw = data.error.message || data.error.code || ""
  } else if (typeof data.load_error === "string") {
    errRaw = data.load_error
  }
  return {
    ok: data.ok === true,
    policyPath: sanitizePlainText(data.policy_path || data.path || "", 200),
    loaded: data.loaded === true || data.reloaded === true,
    loadError: sanitizePlainText(errRaw || data.load_error || "", 140),
    ruleCount: nonNegInt(countRaw),
    rules: _parsePolicyRules(data.rules)
  }
}

function extractDaemonRpcError(data, fallbackErr) {
  if (data && typeof data === "object") {
    if (typeof data.error === "string" && data.error.trim().length > 0) {
      var directErr = sanitizePlainText(data.error, 140)
      if (directErr.length > 0) return directErr
    }
    if (data.error && typeof data.error === "object" && (data.error.message || data.error.code)) {
      var objErr = sanitizePlainText(data.error.message || data.error.code, 140)
      if (objErr.length > 0) return objErr
    }
    if (
      data.rollback &&
      typeof data.rollback === "object" &&
      typeof data.rollback.error === "string" &&
      data.rollback.error.trim().length > 0
    ) {
      var rbErr = sanitizePlainText(data.rollback.error, 140)
      if (rbErr.length > 0) return rbErr
    }
    if (typeof data.load_error === "string" && data.load_error.trim().length > 0) {
      var loadErr = sanitizePlainText(data.load_error, 140)
      if (loadErr.length > 0) return loadErr
    }
  }
  if (fallbackErr !== undefined && fallbackErr !== null) {
    var fb = sanitizePlainText(fallbackErr, 140)
    if (fb.length > 0) return fb
  }
  return "daemon request failed"
}

function parseDaemonEvent(raw) {
  var data = safeJsonParse(raw, MAX_DAEMON_JSON_BYTES)
  if (!data) return null

  if (data.cmd === "subscribe" || (data.ok === true && data.result && data.result.subscribed === true)) {
    return {
      kind: data.ok === true ? "subscribe_ack" : "error",
      ok: data.ok === true,
      error: sanitizePlainText(typeof data.error === "string" ? data.error : "", 140)
    }
  }
  if (data.ok === false && data.error) {
    var errMsg = typeof data.error === "string"
      ? data.error
      : (typeof data.error === "object" ? (data.error.message || data.error.code || "") : "")
    return {
      kind: "error",
      ok: false,
      cmd: sanitizePlainText(data.cmd || "", 32),
      error: sanitizePlainText(errMsg, 140)
    }
  }
  var evType = typeof data.event_type === "string"
    ? data.event_type
    : (typeof data.event === "string" ? data.event : "")
  if (evType.length > 0) {
    if (!ALLOWED_DAEMON_EVENTS[evType]) {
      return { kind: "ignored" }
    }
    var payloadData = data.data && typeof data.data === "object" ? data.data : null
    var sampleSrc = data.sample || (evType === "sample" ? payloadData : null)
    var burstSrc = data.wake_burst || (evType === "dgpu_wake_burst" ? payloadData : null)
    var leaseSrc = data.lease || (evType.indexOf("lease_") === 0 ? payloadData : null)
    return {
      kind: "event",
      seq: nonNegInt(data.seq),
      eventType: evType,
      monotonicNs: finiteNumberOrNull(data.monotonic_ns),
      summary: sanitizePlainText(data.summary || "", 140),
      sample: sampleSrc ? parseWatchSample(sampleSrc) : null,
      wakeBurst: burstSrc ? _parseWakeBurst(burstSrc) : null,
      lease: leaseSrc ? parseDaemonLease(leaseSrc) : null,
      rollback: data.rollback ? _parseRollbackEvent(data.rollback) : null,
      policyRule: data.policy_rule ? sanitizePlainText(data.policy_rule, 64) : ""
    }
  }
  return { kind: "ignored" }
}

// Parses `prana profile list --json` (schema_version: 2).
function parseProfileList(raw) {
  var data = safeJsonParse(raw)
  if (!data) return null
  var rawScenes = null
  if (data.schema_version === 2 && Array.isArray(data.scenes)) {
    rawScenes = data.scenes
  } else if (Array.isArray(data.profiles)) {
    rawScenes = data.profiles
  }
  if (!rawScenes) return null

  var scenes = []
  for (var i = 0; i < rawScenes.length && scenes.length < MAX_SCENES; i++) {
    var item = rawScenes[i]
    if (!item || typeof item !== "object") continue
    var spec = item.spec && typeof item.spec === "object" ? item.spec : item
    if (!spec || !isValidSceneName(spec.name)) continue
    var act = spec.actions && typeof spec.actions === "object" ? spec.actions : spec

    var rawPreset = sanitizePlainText(act.preset || "", 24)
    var preset = ALLOWED_PRESETS[rawPreset] ? rawPreset : ""
    var displayHz = finiteNumberOrNull(act.display_hz)
    var vrr = typeof act.vrr === "boolean" ? (act.vrr ? 1 : 0) : finiteNumberOrNull(act.vrr)
    var brightnessPct = finiteNumberOrNull(act.brightness_pct)
    var kbdLevel = finiteNumberOrNull(act.kbd_level !== undefined ? act.kbd_level : act.kbd_backlight)
    var rawAudio = sanitizePlainText(act.audio_mode || "", 24)
    var audioMode = ALLOWED_AUDIO_MODES[rawAudio] ? rawAudio : ""
    var conservation = optionalBool(act.conservation !== undefined ? act.conservation : act.conservation_mode)
    var chargeStart = finiteNumberOrNull(act.charge_start_threshold)
    var chargeEnd = finiteNumberOrNull(act.charge_end_threshold)

    var isSysfsOnly = displayHz === null && vrr === null && audioMode === ""
    var hasSysfsTarget = (
      preset !== "" ||
      brightnessPct !== null ||
      kbdLevel !== null ||
      conservation !== null ||
      chargeStart !== null ||
      chargeEnd !== null
    )
    var source = item.source === "config" || item.builtin === false ? "config" : "builtin"

    scenes.push({
      name: spec.name,
      label: humanizeToken(spec.name),
      description: sanitizePlainText(spec.description || "", 120),
      source: source,
      overridesBuiltin: item.overrides_builtin === true,
      preset: preset,
      displayHz: displayHz,
      vrr: vrr,
      brightnessPct: brightnessPct,
      kbdLevel: kbdLevel,
      audioMode: audioMode,
      conservation: conservation,
      chargeStartThreshold: chargeStart,
      chargeEndThreshold: chargeEnd,
      isSysfsOnly: isSysfsOnly,
      hasSysfsTarget: hasSysfsTarget,
      supportsTtl: isSysfsOnly && hasSysfsTarget
    })
  }

  return {
    configPath: sanitizePlainText(data.config_path || "", 200),
    configLoaded: data.config_loaded === true,
    scenes: scenes,
    profiles: scenes
  }
}

// Parses `prana profile apply <scene> --json` output (either structured
// ErrorEnvelope or ApplyReport).
function parseProfileApplyResult(raw, exitCode) {
  var err = parseControlError(raw, exitCode)
  if (err) {
    return {
      ok: false,
      code: err.code,
      message: err.message,
      detail: err.detail,
      rolledBack: false
    }
  }
  var data = safeJsonParse(raw)
  if (!data) return null
  var hasSucceeded = typeof data.succeeded === "boolean"
  var hasOk = typeof data.ok === "boolean"
  if (!hasSucceeded && !hasOk) return null
  var succeeded = hasSucceeded ? data.succeeded === true : data.ok === true

  var leaseIds = []
  if (Array.isArray(data.lease_ids)) {
    for (var i = 0; i < data.lease_ids.length && leaseIds.length < MAX_LEASES; i++) {
      var id = nonNegInt(data.lease_ids[i])
      if (id >= 1) leaseIds.push(id)
    }
  }

  return {
    ok: succeeded,
    name: sanitizePlainText(data.name || data.profile || "", 64),
    leaseMode: data.lease_mode === true,
    leaseIds: leaseIds,
    rolledBack: data.rolled_back === true,
    rollbackSucceeded: data.rollback_succeeded === true,
    message: sanitizePlainText(data.error || data.note || "", 140),
    detail: sanitizePlainText(data.rollback_error || "", 140),
    code: succeeded ? "" : "APPLY_FAILED"
  }
}

// -----------------------------------------------------------------------------
// Phase 3 Parsers (Triage / Explain / Fix / Audio v3 / Display / Bundle)
// -----------------------------------------------------------------------------

// Parses `prana explain --json` (schema_version: 2).
function parseExplain(raw) {
  var data = _asJsonObject(raw)
  if (!data) return null
  if (data.ok === false && data.error) return null
  if (!Array.isArray(data.chains)) return null

  var chains = []
  for (var i = 0; i < data.chains.length && chains.length < MAX_CHAINS; i++) {
    var c = data.chains[i]
    if (!c || typeof c !== "object" || Array.isArray(c)) continue

    var confRaw = finiteNumberOrNull(
      c.confidence_pct !== undefined ? c.confidence_pct : c.confidence
    )
    var confidencePct = confRaw !== null
      ? Math.max(0, Math.min(100, Math.round(confRaw)))
      : 0

    var evidence = []
    if (Array.isArray(c.evidence)) {
      for (var ei = 0; ei < c.evidence.length && evidence.length < MAX_EVIDENCE; ei++) {
        var evLine = sanitizePlainText(c.evidence[ei], 160)
        if (evLine.length > 0) evidence.push(evLine)
      }
    }

    var remediations = []
    if (Array.isArray(c.remediations)) {
      for (var ri = 0; ri < c.remediations.length && remediations.length < MAX_REMEDIATIONS; ri++) {
        var r = c.remediations[ri]
        if (!r || typeof r !== "object" || Array.isArray(r)) continue
        var remId = isValidRemediationId(r.id) ? r.id : ""
        var tier = r.tier === "autonomous_safe"
          ? "autonomous_safe"
          : (r.tier === "human_gated" ? "human_gated" : "observe")
        var remTitle = sanitizePlainText(r.title || r.summary || "", 120)
        var remSummary = sanitizePlainText(r.summary || r.title || "", 160)
        var argvStr = Array.isArray(r.argv) ? r.argv.join(" ") : ""
        remediations.push({
          id: remId,
          tier: tier,
          title: remTitle,
          summary: remSummary,
          requiresReboot: r.requires_reboot === true,
          polkitReason: sanitizePlainText(r.polkit_reason || "", 160),
          argvPreview: sanitizePlainText(argvStr, 160),
          canApplySafe: tier === "autonomous_safe" && remId.length > 0
        })
      }
    }

    chains.push({
      id: sanitizePlainText(c.id || "", 64),
      title: sanitizePlainText(c.title || "", 120),
      severity: c.severity === "fail" ? "fail" : "warn",
      confidencePct: confidencePct,
      summary: sanitizePlainText(c.summary || "", 200),
      evidence: evidence,
      remediations: remediations
    })
  }

  var observabilityGaps = []
  if (Array.isArray(data.observability_gaps)) {
    for (var gi = 0; gi < data.observability_gaps.length && observabilityGaps.length < MAX_OBSERVABILITY_GAPS; gi++) {
      var gap = sanitizePlainText(data.observability_gaps[gi], 160)
      if (gap.length > 0) observabilityGaps.push(gap)
    }
  } else if (typeof data.observability_gap === "string") {
    var singleGap = sanitizePlainText(data.observability_gap, 160)
    if (singleGap.length > 0) observabilityGaps.push(singleGap)
  }

  return {
    ok: data.ok === true,
    root: sanitizePlainText(data.root || "", 160),
    chains: chains,
    observabilityGaps: observabilityGaps,
    observabilityGap: observabilityGaps.length > 0 ? observabilityGaps[0] : ""
  }
}

function _parseFixItems(rawList) {
  var out = []
  if (!Array.isArray(rawList)) return out
  for (var i = 0; i < rawList.length && out.length < MAX_REMEDIATIONS; i++) {
    var item = rawList[i]
    if (!item || typeof item !== "object" || Array.isArray(item)) continue
    out.push({
      id: isValidRemediationId(item.id) ? item.id : sanitizePlainText(item.id || "", 64),
      chainId: sanitizePlainText(item.chain_id || "", 64),
      tier: sanitizePlainText(item.tier || "", 24),
      title: sanitizePlainText(item.title || "", 120),
      status: sanitizePlainText(item.status || "", 32),
      rolledBack: item.rolled_back === true,
      polkitReason: sanitizePlainText(item.polkit_reason || "", 160),
      detail: sanitizePlainText(item.detail || "", 160)
    })
  }
  return out
}

// Parses `prana fix --apply-safe --id <id> -y --json`.
function parseFixReport(raw, exitCode) {
  var err = parseControlError(raw, exitCode)
  if (err) {
    return {
      ok: false,
      applySafe: false,
      isErrorEnvelope: true,
      code: err.code,
      message: err.message,
      detail: err.detail,
      appliedCount: 0,
      rolledBackCount: 0,
      refusedCount: 0,
      failedCount: 1,
      unknownIds: [],
      tier1Safe: [],
      tier2HumanGated: [],
      observe: [],
      firstDetail: err.message
    }
  }
  var data = _asJsonObject(raw)
  if (
    !data ||
    typeof data.apply_safe !== "boolean" ||
    (!Array.isArray(data.tier1_safe) && typeof data.applied_count !== "number")
  ) {
    return null
  }

  var tier1Safe = _parseFixItems(data.tier1_safe)
  var tier2HumanGated = _parseFixItems(data.tier2_human_gated)
  var observe = _parseFixItems(data.observe)

  var unknownIds = []
  if (Array.isArray(data.unknown_ids)) {
    for (var ui = 0; ui < data.unknown_ids.length && unknownIds.length < MAX_REMEDIATIONS; ui++) {
      var u = sanitizePlainText(data.unknown_ids[ui], 64)
      if (u.length > 0) unknownIds.push(u)
    }
  }

  var firstDetail = ""
  for (var t1 = 0; t1 < tier1Safe.length; t1++) {
    if (tier1Safe[t1].detail) {
      firstDetail = tier1Safe[t1].detail
      break
    }
  }
  if (!firstDetail) {
    for (var t2 = 0; t2 < tier2HumanGated.length; t2++) {
      if (tier2HumanGated[t2].detail) {
        firstDetail = tier2HumanGated[t2].detail
        break
      }
    }
  }
  if (!firstDetail && unknownIds.length > 0) {
    firstDetail = sanitizePlainText("Unknown remediation ID: " + unknownIds.join(", "), 160)
  }

  return {
    ok: data.ok === true,
    applySafe: data.apply_safe === true,
    isErrorEnvelope: false,
    code: "",
    message: "",
    detail: "",
    appliedCount: nonNegInt(data.applied_count),
    rolledBackCount: nonNegInt(data.rolled_back_count),
    refusedCount: nonNegInt(data.refused_count),
    failedCount: nonNegInt(data.failed_count),
    unknownIds: unknownIds,
    tier1Safe: tier1Safe,
    tier2HumanGated: tier2HumanGated,
    observe: observe,
    firstDetail: firstDetail
  }
}

// Parses `prana audio health --json` (valid JSON even when exit code is 1).
function parseAudioHealth(raw) {
  var data = _asJsonObject(raw)
  if (!data) return null
  if (data.ok === false && data.error) return null
  if (typeof data.healthy !== "boolean") return null

  var issues = []
  if (Array.isArray(data.issues)) {
    for (var i = 0; i < data.issues.length && issues.length < MAX_FINDINGS; i++) {
      var line = sanitizePlainText(data.issues[i], 140)
      if (line.length > 0) issues.push(line)
    }
  }

  return {
    healthy: data.healthy === true,
    dummyOutputActive: data.dummy_output_active === true,
    sinkCount: nonNegInt(data.sink_count),
    sourceCount: nonNegInt(data.source_count),
    totalXruns: nonNegInt(data.total_xruns),
    totalErrors: nonNegInt(data.total_errors),
    defaultSink: sanitizePlainText(data.default_sink || "", 120),
    defaultSource: sanitizePlainText(data.default_source || "", 120),
    clockRate: finiteNumberOrNull(data.default_clock_rate),
    clockQuantum: finiteNumberOrNull(data.default_clock_quantum),
    btDeviceCount: nonNegInt(data.bt_device_count),
    btHfpStuckCount: nonNegInt(data.bt_hfp_stuck_count),
    issues: issues
  }
}

// Parses `prana audio bt --json`.
function parseAudioBt(raw) {
  var data = _asJsonObject(raw)
  if (!data) return null
  if (data.ok === false && data.error) return null
  if (!Array.isArray(data.devices)) return null

  var devices = []
  var anyStuck = false
  for (var i = 0; i < data.devices.length && devices.length < MAX_BT_DEVICES; i++) {
    var d = data.devices[i]
    if (!d || typeof d !== "object" || Array.isArray(d)) continue

    var codecSet = {}
    var rawProfiles = Array.isArray(d.available_profiles) ? d.available_profiles : []
    var profileLimit = Math.min(rawProfiles.length, MAX_BT_PROFILES * 2)
    for (var pi = 0; pi < profileLimit; pi++) {
      var p = rawProfiles[pi]
      if (!p || typeof p !== "object" || Array.isArray(p)) continue
      if (p.available === false) continue
      if (typeof p.name === "string" && /^(?:headset[-_]head[-_]unit|handsfree)/i.test(p.name)) continue
      var slug = normalizeBtCodec(typeof p.codec === "string" ? p.codec : "")
      if (slug) codecSet[slug] = true
    }

    var availableCodecs = []
    var availableCodecOptions = []
    for (var oi = 0; oi < BT_CODEC_ORDER.length; oi++) {
      var cSlug = BT_CODEC_ORDER[oi]
      if (codecSet[cSlug]) {
        availableCodecs.push(cSlug)
        availableCodecOptions.push({
          value: cSlug,
          label: BT_CODEC_LABELS[cSlug]
        })
      }
    }

    var deviceName = sanitizePlainText(d.device_name || "", 120)
    var description = sanitizePlainText(d.description || d.device_name || "", 120)
    var activeCodec = sanitizePlainText(d.active_codec || "", 32)
    var activeCodecSlug = normalizeBtCodec(typeof d.active_codec === "string" ? d.active_codec : "")
    var stuck = d.hfp_stuck_warning === true
    if (stuck) anyStuck = true

    devices.push({
      deviceId: nonNegInt(d.device_id),
      deviceName: deviceName,
      description: description,
      nodeName: sanitizePlainText(d.node_name || "", 120),
      activeProfile: sanitizePlainText(d.active_profile || "", 80),
      activeCodec: activeCodec,
      activeCodecSlug: activeCodecSlug,
      hfpStuckWarning: stuck,
      availableCodecs: availableCodecs,
      availableCodecOptions: availableCodecOptions,
      bestA2dpCodec: availableCodecs.length > 0 ? availableCodecs[0] : "a2dp"
    })
  }

  var hfpStuckCount = nonNegInt(data.hfp_stuck_count)
  return {
    hfpStuckCount: hfpStuckCount,
    hasStuckDevice: hfpStuckCount > 0 || anyStuck,
    devices: devices
  }
}

// Parses `prana audio bt codec ... --json` (ErrorEnvelope or BtCodecReport).
function parseAudioBtCodecReport(raw, exitCode) {
  var err = parseControlError(raw, exitCode)
  if (err) {
    return {
      ok: false,
      verified: false,
      applied: false,
      dryRun: false,
      deviceId: 0,
      description: "",
      requestedCodec: "",
      activeCodec: "",
      targetCodec: "",
      code: err.code,
      message: err.message,
      note: err.detail
    }
  }
  var data = _asJsonObject(raw)
  if (
    !data ||
    (typeof data.ok !== "boolean" && typeof data.applied !== "boolean" && typeof data.verified !== "boolean" && typeof data.dry_run !== "boolean")
  ) {
    return null
  }
  var exitOk = (exitCode === undefined || exitCode === null || exitCode === 0)
  var ok = typeof data.ok === "boolean"
    ? data.ok === true
    : (data.dry_run === true ? exitOk : (data.verified === true && exitOk))
  return {
    ok: ok,
    verified: data.verified === true,
    applied: data.applied === true,
    dryRun: data.dry_run === true,
    deviceId: nonNegInt(data.device_id),
    description: sanitizePlainText(data.description || data.device_name || "", 120),
    requestedCodec: sanitizePlainText(data.requested_codec || "", 32),
    activeCodec: sanitizePlainText(data.active_codec || "", 32),
    targetCodec: sanitizePlainText(data.target_codec || data.requested_codec || "", 32),
    code: sanitizePlainText(data.code || "", 48),
    message: sanitizePlainText(data.message || data.error || "", 140),
    note: sanitizePlainText(data.note || "", 140)
  }
}

// Parses `prana audio list --json`.
function parseAudioList(raw) {
  var data = _asJsonObject(raw)
  if (!data) return null
  if (data.ok === false && data.error) return null
  if (!Array.isArray(data.presets)) return null

  var presets = []
  var availableModes = []
  var customPresets = []
  var seen = {}

  for (var i = 0; i < data.presets.length && presets.length < MAX_AUDIO_PRESETS; i++) {
    var p = data.presets[i]
    if (!p || typeof p !== "object" || Array.isArray(p)) continue
    var name = p.name
    if (typeof name !== "string") continue
    var accepted = name === "music" || name === "dynamic" || name === "off" || isValidAudioPresetName(name)
    if (!accepted || seen[name]) continue
    seen[name] = true

    var kind = p.kind === "dolby" || p.kind === "user" || p.kind === "bypass"
      ? p.kind
      : (name === "off" ? "bypass" : ((name === "music" || name === "dynamic") ? "dolby" : "user"))
    var label = sanitizePlainText(p.label || humanizeToken(name), 48) || humanizeToken(name)

    presets.push({
      name: name,
      label: label,
      kind: kind,
      active: p.active === true
    })
    availableModes.push(name)
    if (kind === "user" && !ALLOWED_AUDIO_MODES[name]) {
      customPresets.push(name)
    }
  }

  var rawActive = typeof data.active === "string"
    ? data.active
    : (typeof data.active_mode === "string" ? data.active_mode : "")
  var active = rawActive === "mixed" || seen[rawActive] ? rawActive : ""

  return {
    active: active,
    presets: presets,
    availableModes: availableModes,
    customPresets: customPresets,
    filterUnit: sanitizePlainText(data.filter_unit || "", 80),
    restartFree: data.restart_free === true
  }
}

// Parses `prana display status --json`.
function parseDisplayStatus(raw) {
  var data = _asJsonObject(raw)
  if (!data) return null
  if (data.ok === false && data.error) return null
  if (typeof data.compositor !== "string") return null
  if (!Array.isArray(data.monitors) && !Array.isArray(data.connectors)) return null

  var connectorList = []
  var connectorByPort = {}
  var dgpuWiredOutputs = []
  var dgpuSeen = {}

  function addDgpuOutput(port) {
    if (port && !dgpuSeen[port]) {
      dgpuSeen[port] = true
      dgpuWiredOutputs.push(port)
    }
  }

  if (Array.isArray(data.connectors)) {
    for (var ci = 0; ci < data.connectors.length && connectorList.length < MAX_DISPLAY_CONNECTORS; ci++) {
      var c = data.connectors[ci]
      if (!c || typeof c !== "object" || Array.isArray(c)) continue
      var portName = sanitizePlainText(c.port_name || c.name || "", 32)
      if (!portName) continue
      var isInternal = typeof c.is_internal === "boolean"
        ? c.is_internal
        : /^(eDP|LVDS|DSI)/i.test(portName)
      var connObj = {
        portName: portName,
        status: sanitizePlainText(c.status || "", 24),
        enabled: c.enabled === "enabled" || c.enabled === true,
        isInternal: isInternal,
        gpuDriver: sanitizePlainText(c.gpu_driver || "", 32),
        gpuIsDgpu: c.gpu_is_dgpu === true,
        vrrMinHz: finiteNumberOrNull(c.vrr_min_hz),
        vrrMaxHz: finiteNumberOrNull(c.vrr_max_hz),
        hdrStaticMetadataPresent: c.hdr_static_metadata_present === true,
        displayName: sanitizePlainText(c.display_name || "", 64),
        preferredTiming: c.preferred_timing && typeof c.preferred_timing === "object" ? c.preferred_timing : null
      }
      connectorList.push(connObj)
      connectorByPort[portName] = connObj
      if (connObj.gpuIsDgpu && (connObj.status === "connected" || connObj.enabled)) {
        addDgpuOutput(portName)
      }
    }
  }

  var monitors = []
  if (Array.isArray(data.monitors)) {
    for (var mi = 0; mi < data.monitors.length && monitors.length < MAX_DISPLAY_MONITORS; mi++) {
      var m = data.monitors[mi]
      if (!m || typeof m !== "object" || Array.isArray(m)) continue
      var name = sanitizePlainText(m.name || m.port_name || "", 32)
      if (!name) continue
      var conn = Object.prototype.hasOwnProperty.call(connectorByPort, name) ? connectorByPort[name] : null
      var monInternal = conn
        ? conn.isInternal
        : (typeof m.is_internal === "boolean" ? m.is_internal : /^(eDP|LVDS|DSI)/i.test(name))
      var disabled = m.disabled === true
      var dgpuWired = (conn && conn.gpuIsDgpu === true) || m.gpu_is_dgpu === true
      var gpuDriver = (conn && conn.gpuDriver) || sanitizePlainText(m.gpu_driver || "", 32)

      var pref = conn ? conn.preferredTiming : null
      var width = nonNegInt(m.width || (pref ? pref.width : 0))
      var height = nonNegInt(m.height || (pref ? pref.height : 0))
      var hzX100 = finiteNumberOrNull(m.refresh_hz_x100)
      if (hzX100 === null && pref) hzX100 = finiteNumberOrNull(pref.refresh_hz_x100)
      var refreshHz = hzX100 !== null
        ? hzX100 / 100.0
        : finiteNumberOrNull(m.refresh_hz)
      var refreshHzRounded = refreshHz !== null ? Math.round(refreshHz) : null

      var scale = ""
      if (m.scale !== undefined && m.scale !== null && m.scale !== "") {
        scale = sanitizePlainText(String(m.scale), 16)
      } else if (finiteNumberOrNull(m.scale_x100) !== null) {
        scale = sanitizePlainText(String(m.scale_x100 / 100.0), 16)
      }

      var vrrActive = m.vrr === true || m.vrr_active === true || (typeof m.vrr === "number" && m.vrr > 0)
      var vrrMinHz = conn && conn.vrrMinHz !== null ? conn.vrrMinHz : finiteNumberOrNull(m.vrr_min_hz)
      var vrrMaxHz = conn && conn.vrrMaxHz !== null ? conn.vrrMaxHz : finiteNumberOrNull(m.vrr_max_hz)
      var vrrSupported = m.vrr_supported === true || vrrActive || (vrrMaxHz !== null && vrrMaxHz > 0)
      var hdrSupported = (conn && conn.hdrStaticMetadataPresent === true) ||
        m.hdr_supported === true ||
        m.hdr_static_metadata_present === true
      var displayName = sanitizePlainText(
        m.description || m.display_name || (conn ? conn.displayName : "") || name,
        64
      )

      if (dgpuWired && !disabled) addDgpuOutput(name)

      monitors.push({
        name: name,
        displayName: displayName,
        isInternal: monInternal,
        disabled: disabled,
        focused: m.focused === true,
        width: width,
        height: height,
        refreshHz: refreshHz,
        refreshHzRounded: refreshHzRounded,
        scale: scale,
        vrrActive: vrrActive,
        vrrSupported: vrrSupported,
        vrrMinHz: vrrMinHz,
        vrrMaxHz: vrrMaxHz,
        hdrSupported: hdrSupported,
        dgpuWired: dgpuWired,
        gpuDriver: gpuDriver
      })
    }
  }

  var primary = null
  for (var p1 = 0; p1 < monitors.length; p1++) {
    if (!monitors[p1].disabled && monitors[p1].isInternal) {
      primary = monitors[p1]
      break
    }
  }
  if (!primary) {
    for (var p2 = 0; p2 < monitors.length; p2++) {
      if (!monitors[p2].disabled) {
        primary = monitors[p2]
        break
      }
    }
  }
  if (!primary) {
    for (var p3 = 0; p3 < connectorList.length; p3++) {
      var ic = connectorList[p3]
      if (ic.isInternal && (ic.status === "connected" || ic.enabled)) {
        var ipref = ic.preferredTiming
        var iHzX100 = ipref ? finiteNumberOrNull(ipref.refresh_hz_x100) : null
        var iHz = iHzX100 !== null ? iHzX100 / 100.0 : null
        primary = {
          name: ic.portName,
          displayName: ic.displayName || ic.portName,
          isInternal: true,
          disabled: false,
          focused: false,
          width: nonNegInt(ipref ? ipref.width : 0),
          height: nonNegInt(ipref ? ipref.height : 0),
          refreshHz: iHz,
          refreshHzRounded: iHz !== null ? Math.round(iHz) : null,
          scale: "",
          vrrActive: false,
          vrrSupported: ic.vrrMaxHz !== null && ic.vrrMaxHz > 0,
          vrrMinHz: ic.vrrMinHz,
          vrrMaxHz: ic.vrrMaxHz,
          hdrSupported: ic.hdrStaticMetadataPresent,
          dgpuWired: ic.gpuIsDgpu,
          gpuDriver: ic.gpuDriver
        }
        break
      }
    }
  }

  return {
    compositor: sanitizePlainText(data.compositor, 32),
    hyprlandAvailable: data.compositor === "hyprland",
    compositorError: sanitizePlainText(data.compositor_error || "", 140),
    monitors: monitors,
    primary: primary,
    anyDgpuWired: dgpuWiredOutputs.length > 0,
    dgpuWiredOutputs: dgpuWiredOutputs,
    hasOutputs: monitors.length > 0 || primary !== null
  }
}

// Parses `prana display ac-switch ... --json` (ErrorEnvelope or DisplayAcSwitchReport).
function parseDisplayAcSwitchReport(raw, exitCode) {
  var err = parseControlError(raw, exitCode)
  if (err) {
    return {
      ok: false,
      applied: false,
      skippedReason: "",
      requestedMode: "",
      resolvedMode: "",
      output: "",
      targetMode: "",
      targetHz: null,
      targetVrr: null,
      code: err.code,
      message: err.message
    }
  }
  var data = _asJsonObject(raw)
  if (
    !data ||
    (typeof data.ok !== "boolean" && typeof data.applied !== "boolean" && typeof data.requested_mode !== "string")
  ) {
    return null
  }
  return {
    ok: typeof data.ok === "boolean" ? data.ok === true : (data.applied === true || !data.error),
    applied: data.applied === true,
    skippedReason: sanitizePlainText(data.skipped_reason || "", 140),
    requestedMode: sanitizePlainText(data.requested_mode || "", 24),
    resolvedMode: sanitizePlainText(data.resolved_mode || "", 24),
    output: sanitizePlainText(data.output || "", 32),
    targetMode: sanitizePlainText(data.target_mode || "", 48),
    targetHz: finiteNumberOrNull(data.target_hz),
    targetVrr: typeof data.target_vrr === "boolean" ? (data.target_vrr ? 1 : 0) : finiteNumberOrNull(data.target_vrr),
    code: sanitizePlainText(data.code || "", 48),
    message: sanitizePlainText(data.message || data.error || "", 140)
  }
}

// Parses `prana bundle --out <dir> --json` (ErrorEnvelope or BundleReport).
function parseBundleReport(raw, exitCode) {
  var err = parseControlError(raw, exitCode)
  if (err) {
    return {
      ok: false,
      bundleWritten: false,
      outDir: "",
      files: [],
      fileCount: 0,
      issueCount: 0,
      chainCount: 0,
      remediationCount: 0,
      redactionPolicy: "",
      code: err.code,
      message: err.message
    }
  }
  var data = _asJsonObject(raw)
  if (!data || (typeof data.out_dir !== "string" && !Array.isArray(data.files))) return null

  var outDir = sanitizePlainText(data.out_dir || "", 240)
  var files = []
  if (Array.isArray(data.files)) {
    for (var i = 0; i < data.files.length && files.length < 64; i++) {
      var f = sanitizePlainText(data.files[i], 120)
      if (f.length > 0) files.push(f)
    }
  }
  var fileCount = typeof data.file_count === "number" ? nonNegInt(data.file_count) : files.length

  return {
    ok: data.ok === true,
    bundleWritten: outDir.length > 0,
    outDir: outDir,
    files: files,
    fileCount: fileCount,
    issueCount: nonNegInt(data.issue_count),
    chainCount: nonNegInt(data.chain_count),
    remediationCount: nonNegInt(data.remediation_count),
    redactionPolicy: sanitizePlainText(
      data.redaction && typeof data.redaction === "object" && typeof data.redaction.policy === "string"
        ? data.redaction.policy
        : (data.redaction_policy || ""),
      80
    ),
    code: "",
    message: sanitizePlainText(data.message || "", 140)
  }
}

// -----------------------------------------------------------------------------
// Strict CLI & Daemon RPC Builders
// -----------------------------------------------------------------------------

function buildToggleCommand(binary, knob, enabled) {
  var bin = resolveBinary(binary)
  if (!ALLOWED_TOGGLES[knob]) return null
  return [bin, "ctl", knob, enabled ? "on" : "off", "--json"]
}

function buildProfileCommand(binary, profile) {
  var bin = resolveBinary(binary)
  if (!ALLOWED_PROFILES[profile]) return null
  return [bin, "ctl", "profile", profile, "--json"]
}

function buildPresetCommand(binary, preset) {
  var bin = resolveBinary(binary)
  if (!ALLOWED_PRESETS[preset]) return null
  return [bin, "ctl", "preset", preset, "--json"]
}

function buildAudioCommand(binary, mode, allowedCustomPresets) {
  var binArg = binary
  var modeArg = mode
  var customArg = allowedCustomPresets
  if (arguments.length === 1) {
    modeArg = binary
    binArg = "prana"
    customArg = null
  }
  if (typeof modeArg !== "string") return null
  var allowed = false
  if (ALLOWED_AUDIO_MODES[modeArg]) {
    allowed = true
  } else if (isValidAudioPresetName(modeArg) && Array.isArray(customArg)) {
    for (var i = 0; i < customArg.length; i++) {
      if (customArg[i] === modeArg) {
        allowed = true
        break
      }
    }
  }
  if (!allowed) return null
  return [resolveBinary(binArg), "audio", "set", modeArg, "--json"]
}

function buildAudioModeCommand(binary, mode, allowedCustomPresets) {
  return buildAudioCommand(binary, mode, allowedCustomPresets)
}

function buildSafeFixCommand(binary, remId) {
  var binArg = binary
  var idArg = remId
  if (arguments.length === 1) {
    idArg = binary
    binArg = "prana"
  }
  if (!isValidRemediationId(idArg)) return null
  return [resolveBinary(binArg), "fix", "--apply-safe", "--id", idArg, "-y", "--json"]
}

function buildBtCodecCommand(binary, codec, deviceId) {
  var cleanCodec = normalizeBtCodec(codec)
  if (!cleanCodec) return null
  var argv = [resolveBinary(binary), "audio", "bt", "codec", cleanCodec]
  if (deviceId !== undefined && deviceId !== null && deviceId !== "") {
    var devId = -1
    if (typeof deviceId === "number") {
      if (!isFinite(deviceId) || Math.floor(deviceId) !== deviceId) return null
      devId = deviceId
    } else if (typeof deviceId === "string") {
      if (!/^\d+$/.test(deviceId)) return null
      devId = Number(deviceId)
    } else {
      return null
    }
    if (!isFinite(devId) || devId < 0 || devId > 4294967295) return null
    argv.push("--device", String(devId))
  }
  argv.push("--json")
  return argv
}

function buildDisplaySwitchCommand(binary, mode) {
  var binArg = binary
  var modeArg = mode
  if (arguments.length === 1) {
    modeArg = binary
    binArg = "prana"
  }
  if (typeof modeArg !== "string" || !ALLOWED_DISPLAY_SWITCH_MODES[modeArg]) return null
  return [resolveBinary(binArg), "display", "ac-switch", modeArg, "--json"]
}

function _pad2(n) {
  return n < 10 ? "0" + String(n) : String(n)
}

function _validBundleBaseDir(dir) {
  var base = _cleanAbsoluteBaseDir(dir)
  if (!base || /[\s;&|`$"'\\]/.test(base)) return ""
  return base
}

function buildBundleOutputPath(homeDir, nowMs, xdgStateHome, xdgRuntimeDir) {
  var base = _validBundleBaseDir(homeDir)
    || _validBundleBaseDir(xdgStateHome)
    || _validBundleBaseDir(xdgRuntimeDir)
  if (!base) return ""
  var ts = typeof nowMs === "number" && isFinite(nowMs) ? nowMs : Date.now()
  var d = new Date(ts)
  var stamp = String(d.getFullYear()) +
    _pad2(d.getMonth() + 1) +
    _pad2(d.getDate()) + "-" +
    _pad2(d.getHours()) +
    _pad2(d.getMinutes()) +
    _pad2(d.getSeconds())
  return base + "/prana-bundle-" + stamp
}

function buildBundleCommand(binary, outDir) {
  var cleanDir = _cleanAbsoluteBaseDir(outDir)
  if (!cleanDir || cleanDir === "/" || /[\s;&|`$"'\\]/.test(cleanDir)) return null
  return [resolveBinary(binary), "bundle", "--out", cleanDir, "--json"]
}

function buildPassportCommand(binary) {
  return [resolveBinary(binary), "passport", "--markdown"]
}

function buildWatchArgs(daemonConnected, supportsV3) {
  return (daemonConnected === true && supportsV3 !== false)
    ? ["watch", "--daemon"]
    : ["watch"]
}

function buildQuickToolArgs(toolKey) {
  if (typeof toolKey !== "string" || !Object.prototype.hasOwnProperty.call(ALLOWED_QUICK_TOOLS, toolKey)) {
    return null
  }
  return ALLOWED_QUICK_TOOLS[toolKey].slice()
}

function buildKbdCommand(binary, level, maxLevel) {
  var bin = resolveBinary(binary)
  var cap = typeof maxLevel === "number" && isFinite(maxLevel) && maxLevel >= 0 && maxLevel <= 10
    ? Math.floor(maxLevel)
    : 2
  var next = parseInt(String(level), 10)
  if (isNaN(next) || next < 0 || next > cap) return null
  return [bin, "ctl", "kbd", String(next), "--json"]
}

function nextKbdLevel(current, maxLevel) {
  if (typeof maxLevel === "number" && isFinite(maxLevel) && maxLevel <= 0) return 0
  var cap = typeof maxLevel === "number" && isFinite(maxLevel) && maxLevel > 0 ? Math.floor(maxLevel) : 2
  var cur = typeof current === "number" && isFinite(current) && current >= 0 ? Math.floor(current) : 0
  return (cur + 1) % (cap + 1)
}

function canonicalChargeThresholdKnob(kind) {
  if (kind === "start" || kind === "charge-start-threshold") return "charge_control_start_threshold"
  if (kind === "end" || kind === "charge-end-threshold") return "charge_control_end_threshold"
  return null
}

function buildChargeThresholdCommand(binary, kind, percent) {
  var bin = resolveBinary(binary)
  var knob = canonicalChargeThresholdKnob(kind)
  if (!knob) return null
  if (percent === undefined || percent === null || typeof percent === "boolean") return null
  if (typeof percent === "string" && percent.trim() === "") return null
  var p = Number(percent)
  if (!isFinite(p) || Math.floor(p) !== p) return null
  if (knob === "charge_control_start_threshold") {
    if (p < 0 || p > 99) return null
    return [bin, "ctl", "charge-start-threshold", String(p), "--json"]
  }
  if (p < 1 || p > 100) return null
  return [bin, "ctl", "charge-end-threshold", String(p), "--json"]
}

function buildProfileListCommand(binary) {
  return [resolveBinary(binary), "profile", "list", "--json"]
}

function buildProfileApplyCommand(binary, sceneName, ttlMs) {
  if (!isValidSceneName(sceneName)) return null
  var argv = [resolveBinary(binary), "profile", "apply", sceneName]
  if (ttlMs !== undefined && ttlMs !== null && ttlMs !== 0) {
    if (typeof ttlMs !== "number" || !isFinite(ttlMs) || ttlMs < 1000 || ttlMs > 86400000) {
      return null
    }
    argv.push("--ttl-ms", String(Math.floor(ttlMs)))
  }
  argv.push("--json")
  return argv
}

function buildDaemonSubscribeRpc(filters) {
  var clean = []
  if (Array.isArray(filters)) {
    for (var i = 0; i < filters.length && clean.length < 32; i++) {
      var f = filters[i]
      if (typeof f === "string" && ALLOWED_DAEMON_EVENTS[f] && clean.indexOf(f) === -1) {
        clean.push(f)
      }
    }
  }
  return JSON.stringify({ cmd: "subscribe", filters: clean }) + "\n"
}

function buildDaemonPingRpc() {
  return JSON.stringify({ cmd: "ping" }) + "\n"
}

function buildDaemonStatusRpc() {
  return JSON.stringify({ cmd: "status" }) + "\n"
}

function buildDaemonRingRpc(limit) {
  var rawLim = arguments.length >= 2 ? arguments[1] : limit
  var lim = MAX_RING_SAMPLES
  if (rawLim !== undefined && rawLim !== null) {
    var n = Number(rawLim)
    if (isFinite(n)) lim = Math.max(1, Math.min(MAX_RING_SAMPLES, Math.floor(n)))
  }
  return JSON.stringify({ cmd: "ring", limit: lim }) + "\n"
}

function buildDaemonLeasesRpc() {
  return JSON.stringify({ cmd: "leases" }) + "\n"
}

function buildDaemonLeaseCreateRpc(knob, value, ttlMs) {
  var k = knob
  var v = value
  var t = ttlMs
  if (arguments.length >= 4 && typeof arguments[0] === "number" && typeof arguments[1] === "string") {
    k = arguments[1]
    v = arguments[2]
    t = arguments[3]
  }
  if (typeof k !== "string" || !ALLOWED_LEASE_KNOBS[k]) return null
  if (v === undefined || v === null) return null
  var rawVal = String(v)
  if (/[\u0000-\u001F\u007F;&|`$"'\\<>()\[\]{}]/.test(rawVal)) return null
  var cleanVal = rawVal.trim()
  if (cleanVal.length === 0 || cleanVal.length > 48) return null
  if (typeof t !== "number" || !isFinite(t)) return null
  var ttl = Math.floor(t)
  if (ttl < 1 || ttl > 86400000) return null
  return JSON.stringify({ cmd: "lease_create", knob: k, value: cleanVal, ttl_ms: ttl }) + "\n"
}

function _validLeaseId(id) {
  if (typeof id !== "number" || !isFinite(id)) return 0
  var n = Math.floor(id)
  return n >= 1 && n === id ? n : 0
}

function buildDaemonLeaseExtendRpc(id, ttlMs) {
  var targetId = arguments.length >= 3 ? arguments[1] : id
  var targetTtl = arguments.length >= 3 ? arguments[2] : ttlMs
  var nid = _validLeaseId(targetId)
  if (nid < 1) return null
  if (typeof targetTtl !== "number" || !isFinite(targetTtl)) return null
  var ttl = Math.floor(targetTtl)
  if (ttl < 1 || ttl > 86400000) return null
  return JSON.stringify({ cmd: "lease_extend", id: nid, ttl_ms: ttl }) + "\n"
}

function buildDaemonLeaseRevertRpc(id) {
  var targetId = arguments.length >= 2 ? arguments[1] : id
  var nid = _validLeaseId(targetId)
  if (nid < 1) return null
  return JSON.stringify({ cmd: "lease_revert", id: nid }) + "\n"
}

function buildDaemonLeaseCommitRpc(id) {
  var targetId = arguments.length >= 2 ? arguments[1] : id
  var nid = _validLeaseId(targetId)
  if (nid < 1) return null
  return JSON.stringify({ cmd: "lease_commit", id: nid }) + "\n"
}

function buildDaemonPolicyStatusRpc() {
  return JSON.stringify({ cmd: "policy_status" }) + "\n"
}

function buildDaemonPolicyReloadRpc() {
  return JSON.stringify({ cmd: "policy_reload" }) + "\n"
}

// -----------------------------------------------------------------------------
// IPC State Snapshot & Preview Fixtures
// -----------------------------------------------------------------------------

// Builds a bounded, sanitized JSON snapshot for ShellIpc `state()`.
function buildIpcStateJson(doctorData, ctlData, audioData, gpuData, hasError, legacyFallback, extra) {
  var dgpuPresent = !!(
    gpuData && typeof gpuData.present === "boolean"
      ? gpuData.present
      : (doctorData && doctorData.dgpuPresent === true)
  )
  var batteryCount = doctorData && typeof doctorData.batteryCount === "number"
    ? nonNegInt(doctorData.batteryCount)
    : (doctorData && doctorData.batCapacity !== null ? 1 : 0)

  var payload = {
    schema_version: 2,
    ok: !hasError,
    legacy_fallback: legacyFallback === true,
    severity: severityTier(doctorData, gpuData, hasError),
    model: doctorData ? sanitizePlainText(doctorData.model || "", 64) : "",
    ac_online: doctorData ? doctorData.acOnline === true : null,
    battery_count: batteryCount,
    battery_pct: doctorData ? finiteNumberOrNull(doctorData.batCapacity) : null,
    charge_type: doctorData && doctorData.chargeType ? sanitizePlainText(doctorData.chargeType, 24) : null,
    pkg_temp_mc: doctorData ? finiteNumberOrNull(doctorData.pkgTempMc) : null,
    thermald_clamp: !!(doctorData && doctorData.thermaldClamp === true),
    usb_pd_underpowered: !!(doctorData && doctorData.usbPdUnderpowered === true),
    profile: ctlData && ctlData.profile
      ? sanitizePlainText(ctlData.profile, 24)
      : (doctorData && doctorData.profile ? sanitizePlainText(doctorData.profile, 24) : null),
    active_preset: ctlData && ctlData.activePreset ? sanitizePlainText(ctlData.activePreset, 24) : null,
    ppd_profile: doctorData && doctorData.ppdProfile ? sanitizePlainText(doctorData.ppdProfile, 24) : null,
    ppd_drift: !!(doctorData && doctorData.ppdDrift === true),
    dgpu_present: dgpuPresent,
    dgpu_status: gpuData
      ? sanitizePlainText(gpuData.dgpuStatus || "unknown", 24)
      : (doctorData ? sanitizePlainText(doctorData.dgpuStatus || "unknown", 24) : "unknown"),
    dgpu_client_count: gpuData ? nonNegInt(gpuData.totalClients) : 0,
    audio_mode: audioData && audioData.activeMode ? sanitizePlainText(audioData.activeMode, 24) : null,
    daemon_connected: !!(extra && extra.daemonConnected === true),
    active_lease_count: extra ? nonNegInt(extra.activeLeaseCount) : 0,
    summary: {
      ok: doctorData ? nonNegInt(doctorData.okCount) : 0,
      warn: doctorData ? nonNegInt(doctorData.warnCount) : 0,
      fail: doctorData ? nonNegInt(doctorData.failCount) : 0,
      needs_root: doctorData ? nonNegInt(doctorData.needsRootCount) : 0
    }
  }
  return JSON.stringify(payload)
}

function _buildDaemonRichRingSamples(refMonotonicNs) {
  var samples = []
  var count = 28
  var stepNs = 2000000000
  var startNs = refMonotonicNs - (count - 1) * stepNs
  for (var i = 0; i < count; i++) {
    var wave = Math.sin(i * 0.45)
    var burst = (i >= 18 && i <= 23)
    var pkgTempMc = Math.round(54000 + i * 550 + wave * 2800 + (burst ? 7500 : 0))
    var batPowerUw = Math.round(14500000 + wave * 3200000 + (burst ? 9400000 : 0))
    var raplUw = Math.round(8200000 + wave * 2100000 + (burst ? 6500000 : 0))
    var fan1 = Math.round(2100 + i * 35 + (burst ? 700 : 0))
    var fan2 = Math.round(2000 + i * 35 + (burst ? 650 : 0))
    var sec = 10 + i * 2
    var mm = Math.floor(sec / 60)
    var ss = sec % 60
    var localTime = "14:" + (mm < 10 ? "0" : "") + mm + ":" + (ss < 10 ? "0" : "") + ss
    samples.push({
      sampleIndex: i + 1,
      monotonicNs: startNs + i * stepNs,
      elapsedMs: i * 2000,
      localTime: localTime,
      model: "Yoga Pro 9 16IMH9",
      acOnline: true,
      batteryStatus: "Charging",
      batteryPct: 68 + Math.floor(i / 7),
      batteryPowerUw: batPowerUw,
      batPowerUw: batPowerUw,
      conservationMode: true,
      raplPkgPowerUw: raplUw,
      pkgTempMc: pkgTempMc,
      platformProfile: "performance",
      cpuEpp: "performance",
      activePreset: "performance",
      fan1Rpm: fan1,
      fan2Rpm: fan2,
      dgpuStatus: burst ? "active" : "suspended",
      dgpuPowerControl: "auto",
      dgpuDeltaActiveMs: burst ? 1600 : 0,
      dgpuDeltaSuspendedMs: burst ? 400 : 2000,
      dgpuActivePct: burst ? 80 : 0,
      dgpuPct: burst ? 80 : 0,
      dgpuClients: burst ? [{ pid: 4120, comm: "blender", deviceCount: 2 }] : [],
      dgpuClientCount: burst ? 1 : 0,
      dgpuOverflowCount: 0,
      dgpuUnreadablePids: 0,
      dgpuObservabilityGap: "",
      usbPdPowerUw: 24000000,
      usbPdNegotiatedMaxUw: 27000000,
      pkgThrottleCountDelta: 0,
      coreThrottleCountDelta: 0,
      alerts: []
    })
  }
  return samples
}

// Synthetic snapshots for `omarchy agent look plugin --set previewState=...`.
function previewSnapshot(mode) {
  if (mode === "loading") {
    return {
      doctor: null,
      ctl: null,
      audio: null,
      gpu: null,
      initialLoading: true,
      errorKey: "",
      daemonConnected: false,
      ringSamples: [],
      wakeBursts: [],
      leases: [],
      policyStatus: null,
      scenes: [],
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: 0,
      refWallMs: 0
    }
  }
  if (mode === "error") {
    return {
      doctor: null,
      ctl: null,
      audio: null,
      gpu: null,
      initialLoading: false,
      errorKey: "error.binaryMissing",
      daemonConnected: false,
      ringSamples: [],
      wakeBursts: [],
      leases: [],
      policyStatus: null,
      scenes: [],
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: 0,
      refWallMs: 0
    }
  }
  if (mode === "desktop-igpu") {
    return {
      doctor: {
        model: "Framework Desktop AMD",
        bios: "03.05",
        batteryCount: 0,
        batteryName: "",
        dgpuPresent: false,
        acOnline: true,
        discharging: false,
        batCapacity: null,
        batHealthX10: null,
        batPowerUw: null,
        batStatus: "",
        chargeType: "",
        chargeStartThreshold: null,
        chargeEndThreshold: null,
        usbPdPowerUw: null,
        usbPdNegotiatedMaxUw: null,
        usbPdUnderpowered: false,
        daemonRunning: false,
        daemonActiveLeases: 0,
        pkgTempMc: 46000,
        effectivePl1Uw: 65000000,
        thermaldClamp: false,
        ppdProfile: "balanced",
        ppdDrift: false,
        fan1Rpm: 1850,
        fan2Rpm: null,
        profile: "balanced",
        dgpuStatus: "absent",
        okCount: 10,
        warnCount: 0,
        failCount: 0,
        needsRootCount: 0,
        findings: []
      },
      ctl: {
        isTargetModel: false,
        conservation: null,
        camera: null,
        fnLock: null,
        usbCharging: null,
        profile: "balanced",
        profileChoices: ["low-power", "balanced", "performance"],
        activePreset: "balanced",
        presetChoices: ["quiet", "balanced", "performance"],
        supportsPresets: true,
        eppSummary: "balance_performance",
        kbdBrightness: null,
        kbdMaxBrightness: null,
        chargeStartThreshold: null,
        chargeEndThreshold: null,
        writable: {
          platform_profile: true,
          cpu_epp: true
        },
        anyWritable: true
      },
      audio: {
        activeMode: "",
        availableModes: [],
        backend: "generic_pipewire",
        restartFree: false,
        noSuspendInstalled: false,
        quadAmpReady: false,
        ready: false
      },
      gpu: {
        present: false,
        dgpuPresent: false,
        dgpuStatus: "absent",
        powerControl: "",
        unreadablePids: 0,
        clients: [],
        totalClients: 0,
        overflowCount: 0,
        clientsHydrated: true
      },
      initialLoading: false,
      errorKey: "",
      daemonConnected: false,
      ringSamples: [],
      wakeBursts: [],
      leases: [],
      policyStatus: null,
      scenes: [],
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: 0,
      refWallMs: 0
    }
  }
  if (mode === "triage-rich") {
    var triageMonoNs = 1000000000000
    var triageWallMs = Date.now()
    var primaryMon = {
      name: "eDP-1",
      displayName: "LEN160-3.2K",
      isInternal: true,
      disabled: false,
      focused: true,
      width: 3200,
      height: 2000,
      refreshHz: 165,
      refreshHzRounded: 165,
      scale: "2",
      vrrActive: true,
      vrrSupported: true,
      vrrMinHz: 48,
      vrrMaxHz: 165,
      hdrSupported: true,
      dgpuWired: false,
      gpuDriver: "i915"
    }
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN35WW",
        batteryCount: 1,
        batteryName: "BAT0",
        dgpuPresent: true,
        acOnline: false,
        discharging: true,
        batCapacity: 74,
        batHealthX10: 938,
        batPowerUw: 19800000,
        batStatus: "Discharging",
        chargeType: "Fast",
        chargeStartThreshold: 40,
        chargeEndThreshold: 80,
        usbPdPowerUw: null,
        usbPdNegotiatedMaxUw: null,
        usbPdUnderpowered: false,
        daemonRunning: true,
        daemonActiveLeases: 2,
        pkgTempMc: 76000,
        effectivePl1Uw: 28000000,
        thermaldClamp: false,
        ppdProfile: "balanced",
        ppdDrift: false,
        fan1Rpm: 2800,
        fan2Rpm: 2700,
        profile: "balanced",
        dgpuStatus: "active",
        okCount: 13,
        warnCount: 2,
        failCount: 0,
        needsRootCount: 1,
        findings: [
          {
            id: "BAT_RAPID_CHARGE",
            severity: "warn",
            category: "battery",
            title: "Rapid Charge active on battery",
            detail: "charge_type=Fast while discharging at 19.8 W",
            hint: "Switch charge_type to Long_Life to reduce thermal wear"
          },
          {
            id: "GPU_DGPU_ACTIVE_ON_BAT",
            severity: "warn",
            category: "gpu",
            title: "dGPU active while discharging",
            detail: "2 clients visible; 12 root PIDs unreadable",
            hint: "Close dGPU-bound apps or disconnect dGPU-wired DP-1"
          }
        ]
      },
      ctl: {
        isTargetModel: true,
        conservation: true,
        camera: true,
        fnLock: false,
        usbCharging: true,
        profile: "balanced",
        profileChoices: ["low-power", "balanced", "performance"],
        activePreset: "balanced",
        presetChoices: ["quiet", "balanced", "performance"],
        supportsPresets: true,
        eppSummary: "balance_performance",
        kbdBrightness: 1,
        kbdMaxBrightness: 2,
        chargeStartThreshold: 40,
        chargeEndThreshold: 80,
        writable: {
          conservation_mode: true,
          camera_power: true,
          fn_lock: true,
          usb_charging: true,
          platform_profile: true,
          cpu_epp: true,
          kbd_backlight: true,
          charge_type: false,
          charge_control_start_threshold: true,
          charge_control_end_threshold: true
        },
        anyWritable: true
      },
      audio: {
        activeMode: "music",
        availableModes: ["music", "dynamic", "studio-flat", "off"],
        backend: "lenovo_yoga_dsp",
        restartFree: true,
        noSuspendInstalled: true,
        quadAmpReady: true,
        ready: true
      },
      gpu: {
        present: true,
        dgpuPresent: true,
        dgpuStatus: "active",
        powerControl: "auto",
        unreadablePids: 12,
        observabilityGap: "12 root-owned PIDs unreadable without root",
        clients: [
          { pid: 1573, comm: "Hyprland", deviceCount: 3 },
          { pid: 4120, comm: "blender", deviceCount: 2 }
        ],
        totalClients: 2,
        overflowCount: 0,
        clientsHydrated: true
      },
      initialLoading: false,
      errorKey: "",
      daemonConnected: true,
      ringSamples: _buildDaemonRichRingSamples(triageMonoNs),
      wakeBursts: [
        {
          sampleIndex: 19,
          monotonicNs: triageMonoNs - 18000000000,
          deltaActiveMs: 1600,
          clients: ["blender(4120)"]
        }
      ],
      scenes: [
        {
          name: "travel",
          label: "Travel",
          description: "Battery endurance on the go: quiet preset, 60 Hz, VRR off",
          source: "builtin",
          overridesBuiltin: false,
          preset: "quiet",
          displayHz: 60,
          vrr: 0,
          brightnessPct: 40,
          kbdLevel: 0,
          audioMode: "",
          conservation: null,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "docked",
          label: "Docked",
          description: "Desk AC workflow: balanced preset, 120 Hz, VRR on, conservation enabled",
          source: "builtin",
          overridesBuiltin: false,
          preset: "balanced",
          displayHz: 120,
          vrr: 1,
          brightnessPct: 75,
          kbdLevel: 1,
          audioMode: "",
          conservation: true,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "studio",
          label: "Studio",
          description: "Creative and music listening: balanced preset, 120 Hz, music audio mode",
          source: "builtin",
          overridesBuiltin: false,
          preset: "balanced",
          displayHz: 120,
          vrr: 0,
          brightnessPct: 70,
          kbdLevel: 1,
          audioMode: "music",
          conservation: null,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "focus-boost",
          label: "Focus Boost",
          description: "Temporary performance boost with keyboard backlight on",
          source: "config",
          overridesBuiltin: false,
          preset: "performance",
          displayHz: null,
          vrr: null,
          brightnessPct: null,
          kbdLevel: 2,
          audioMode: "",
          conservation: true,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: true,
          hasSysfsTarget: true,
          supportsTtl: true
        }
      ],
      leases: [
        {
          id: 1,
          knob: "preset",
          previous: "quiet",
          applied: "balanced",
          createdAtNs: 900000000000,
          expiresAtNs: 2700000000000,
          owner: "manual",
          policyRule: "",
          conditionHeld: false
        },
        {
          id: 2,
          knob: "conservation_mode",
          previous: "off",
          applied: "on",
          createdAtNs: 800000000000,
          expiresAtNs: 4600000000000,
          owner: "policy",
          policyRule: "ac-preserve-battery",
          conditionHeld: true
        }
      ],
      policyStatus: {
        policyPath: "/home/user/.config/prana/policy.json",
        loaded: true,
        loadError: "",
        ruleCount: 2,
        rules: [
          {
            id: "ac-preserve-battery",
            enabled: true,
            description: "Enable conservation mode when AC is connected above 70%",
            actionKind: "lease",
            currentlyMatched: true,
            activeLeaseId: 2,
            yieldedToManual: false
          },
          {
            id: "battery-quiet-preset",
            enabled: true,
            description: "Switch to quiet preset when discharging on battery",
            actionKind: "lease",
            currentlyMatched: true,
            activeLeaseId: null,
            yieldedToManual: true
          }
        ]
      },
      explain: {
        ok: true,
        root: "Rapid charge policy and dGPU-wired wake chains active on battery",
        chains: [
          {
            id: "BAT_RAPID_CHARGE",
            title: "Rapid Charge enabled while running warm",
            severity: "warn",
            confidencePct: 92,
            summary: "Fast charge accelerates battery cell aging during sustained 76 °C thermal loads.",
            evidence: [
              "BAT0 charge_type=Fast at 74% capacity",
              "CPU package temperature 76 °C while discharging at 19.8 W"
            ],
            remediations: [
              {
                id: "REM_SET_CHARGE_TYPE_LONG_LIFE",
                tier: "autonomous_safe",
                title: "Switch charge type to Long Life",
                summary: "Sets charge_type=Long_Life via verified safe remediation.",
                requiresReboot: false,
                polkitReason: "",
                argvPreview: "prana ctl charge-type Long_Life --json",
                canApplySafe: true
              }
            ]
          },
          {
            id: "GPU_DISPLAY_WIRED_WAKE",
            title: "dGPU wake chain driven by DP-1 and active clients",
            severity: "warn",
            confidencePct: 86,
            summary: "DisplayPort DP-1 is wired directly to the dGPU while Hyprland and blender hold DRM handles.",
            evidence: [
              "DP-1 wired to nvidia_drm prevents D3cold suspend",
              "Active dGPU clients: Hyprland (pid 1573), blender (pid 4120)"
            ],
            remediations: [
              {
                id: "REM_ROOT_GPU_CLIENTS",
                tier: "human_gated",
                title: "Inspect root-owned dGPU clients",
                summary: "Elevate with sudo to reveal processes owned by root holding /dev/nvidia*.",
                requiresReboot: false,
                polkitReason: "Cross-UID /proc/<pid>/fd inspection requires root privileges.",
                argvPreview: "sudo prana gpu clients",
                canApplySafe: false
              },
              {
                id: "REM_LIST_GPU_CLIENTS",
                tier: "observe",
                title: "List user-visible dGPU clients",
                summary: "Read-only query of processes using /dev/nvidia*.",
                requiresReboot: false,
                polkitReason: "",
                argvPreview: "prana gpu clients --json",
                canApplySafe: false
              }
            ]
          }
        ],
        observabilityGaps: ["12 root-owned PIDs unreadable without root"],
        observabilityGap: "12 root-owned PIDs unreadable without root"
      },
      audioHealth: {
        healthy: false,
        dummyOutputActive: false,
        sinkCount: 2,
        sourceCount: 2,
        totalXruns: 14,
        totalErrors: 0,
        defaultSink: "bluez_output.AA_BB_CC_DD_EE_FF.1",
        defaultSource: "bluez_input.AA_BB_CC_DD_EE_FF.0",
        clockRate: 48000,
        clockQuantum: 1024,
        btDeviceCount: 1,
        btHfpStuckCount: 1,
        issues: ["Bluetooth headset WH-1000XM5 stuck in HFP/mSBC"]
      },
      audioBt: {
        hfpStuckCount: 1,
        hasStuckDevice: true,
        devices: [
          {
            deviceId: 84,
            deviceName: "bluez_card.AA_BB_CC_DD_EE_FF",
            description: "Sony WH-1000XM5",
            nodeName: "bluez_output.AA_BB_CC_DD_EE_FF.1",
            activeProfile: "headset-head-unit-msbc",
            activeCodec: "mSBC",
            activeCodecSlug: "",
            hfpStuckWarning: true,
            availableCodecs: ["ldac", "aac", "sbc"],
            availableCodecOptions: [
              { value: "ldac", label: "LDAC" },
              { value: "aac", label: "AAC" },
              { value: "sbc", label: "SBC" }
            ],
            bestA2dpCodec: "ldac"
          }
        ]
      },
      audioList: {
        active: "music",
        presets: [
          { name: "music", label: "Music", kind: "dolby", active: true },
          { name: "dynamic", label: "Dynamic", kind: "dolby", active: false },
          { name: "studio-flat", label: "Studio Flat", kind: "user", active: false },
          { name: "off", label: "Off", kind: "bypass", active: false }
        ],
        availableModes: ["music", "dynamic", "studio-flat", "off"],
        customPresets: ["studio-flat"],
        filterUnit: "prana-speaker-tuning.service",
        restartFree: true
      },
      displayStatus: {
        compositor: "hyprland",
        hyprlandAvailable: true,
        compositorError: "",
        hasOutputs: true,
        anyDgpuWired: true,
        dgpuWiredOutputs: ["DP-1"],
        primary: primaryMon,
        monitors: [primaryMon]
      },
      refMonotonicNs: triageMonoNs,
      refWallMs: triageWallMs
    }
  }
  if (mode === "daemon-rich") {
    var refMonotonicNs = 1000000000000
    var refWallMs = Date.now()
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN35WW",
        batteryCount: 1,
        batteryName: "BAT0",
        dgpuPresent: true,
        acOnline: true,
        discharging: false,
        batCapacity: 72,
        batHealthX10: 938,
        batPowerUw: 21400000,
        batStatus: "Charging",
        chargeType: "Long_Life",
        chargeStartThreshold: 40,
        chargeEndThreshold: 80,
        usbPdPowerUw: 24000000,
        usbPdNegotiatedMaxUw: 27000000,
        usbPdUnderpowered: true,
        daemonRunning: true,
        daemonActiveLeases: 2,
        pkgTempMc: 69000,
        effectivePl1Uw: 45000000,
        thermaldClamp: false,
        ppdProfile: "performance",
        ppdDrift: false,
        fan1Rpm: 3050,
        fan2Rpm: 2950,
        profile: "performance",
        dgpuStatus: "suspended",
        okCount: 15,
        warnCount: 1,
        failCount: 0,
        needsRootCount: 2,
        findings: [
          {
            id: "PWR_UNDERPOWERED_CHARGER",
            severity: "warn",
            category: "power",
            title: "USB-PD charger below 45 W",
            detail: "Negotiated max 27.0 W",
            hint: "Use a 100 W+ USB-PD or Lenovo Slim Tip adapter under load"
          }
        ]
      },
      ctl: {
        isTargetModel: true,
        conservation: true,
        camera: true,
        fnLock: false,
        usbCharging: true,
        profile: "performance",
        profileChoices: ["low-power", "balanced", "performance"],
        activePreset: "performance",
        presetChoices: ["quiet", "balanced", "performance"],
        supportsPresets: true,
        eppSummary: "performance",
        kbdBrightness: 2,
        kbdMaxBrightness: 2,
        chargeStartThreshold: 40,
        chargeEndThreshold: 80,
        writable: {
          conservation_mode: true,
          camera_power: true,
          fn_lock: true,
          usb_charging: true,
          platform_profile: true,
          cpu_epp: true,
          kbd_backlight: true,
          charge_type: false,
          charge_control_start_threshold: true,
          charge_control_end_threshold: true
        },
        anyWritable: true
      },
      audio: {
        activeMode: "music",
        availableModes: ["music", "dynamic"],
        backend: "lenovo_yoga_dsp",
        restartFree: true,
        noSuspendInstalled: true,
        quadAmpReady: true,
        ready: true
      },
      gpu: {
        present: true,
        dgpuPresent: true,
        dgpuStatus: "suspended",
        powerControl: "auto",
        unreadablePids: 0,
        clients: [],
        totalClients: 0,
        overflowCount: 0,
        clientsHydrated: true
      },
      initialLoading: false,
      errorKey: "",
      daemonConnected: true,
      ringSamples: _buildDaemonRichRingSamples(refMonotonicNs),
      wakeBursts: [
        {
          sampleIndex: 19,
          monotonicNs: refMonotonicNs - 18000000000,
          deltaActiveMs: 1600,
          clients: ["blender(4120)"]
        }
      ],
      scenes: [
        {
          name: "travel",
          label: "Travel",
          description: "Battery endurance on the go: quiet preset, 60 Hz, VRR off",
          source: "builtin",
          overridesBuiltin: false,
          preset: "quiet",
          displayHz: 60,
          vrr: 0,
          brightnessPct: 40,
          kbdLevel: 0,
          audioMode: "",
          conservation: null,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "docked",
          label: "Docked",
          description: "Desk AC workflow: balanced preset, 120 Hz, VRR on, conservation enabled",
          source: "builtin",
          overridesBuiltin: false,
          preset: "balanced",
          displayHz: 120,
          vrr: 1,
          brightnessPct: 75,
          kbdLevel: 1,
          audioMode: "",
          conservation: true,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "studio",
          label: "Studio",
          description: "Creative and music listening: balanced preset, 120 Hz, music audio mode",
          source: "builtin",
          overridesBuiltin: false,
          preset: "balanced",
          displayHz: 120,
          vrr: 0,
          brightnessPct: 70,
          kbdLevel: 1,
          audioMode: "music",
          conservation: null,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "gaming",
          label: "Gaming",
          description: "Maximum responsiveness: performance preset, 165 Hz, VRR fullscreen, dynamic audio",
          source: "builtin",
          overridesBuiltin: false,
          preset: "performance",
          displayHz: 165,
          vrr: 2,
          brightnessPct: 90,
          kbdLevel: 2,
          audioMode: "dynamic",
          conservation: null,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: false,
          hasSysfsTarget: true,
          supportsTtl: false
        },
        {
          name: "focus-boost",
          label: "Focus Boost",
          description: "Temporary performance boost with keyboard backlight on",
          source: "config",
          overridesBuiltin: false,
          preset: "performance",
          displayHz: null,
          vrr: null,
          brightnessPct: null,
          kbdLevel: 2,
          audioMode: "",
          conservation: true,
          chargeStartThreshold: null,
          chargeEndThreshold: null,
          isSysfsOnly: true,
          hasSysfsTarget: true,
          supportsTtl: true
        }
      ],
      leases: [
        {
          id: 1,
          knob: "preset",
          previous: "balanced",
          applied: "performance",
          createdAtNs: 900000000000,
          expiresAtNs: 2700000000000,
          owner: "manual",
          policyRule: "",
          conditionHeld: false
        },
        {
          id: 2,
          knob: "conservation_mode",
          previous: "off",
          applied: "on",
          createdAtNs: 800000000000,
          expiresAtNs: 4600000000000,
          owner: "policy",
          policyRule: "ac-preserve-battery",
          conditionHeld: true
        }
      ],
      policyStatus: {
        policyPath: "/home/user/.config/prana/policy.json",
        loaded: true,
        loadError: "",
        ruleCount: 3,
        rules: [
          {
            id: "ac-preserve-battery",
            enabled: true,
            description: "Enable conservation mode when AC is connected above 70%",
            actionKind: "lease",
            currentlyMatched: true,
            activeLeaseId: 2,
            yieldedToManual: false
          },
          {
            id: "battery-quiet-preset",
            enabled: true,
            description: "Switch to quiet preset when discharging on battery",
            actionKind: "lease",
            currentlyMatched: false,
            activeLeaseId: null,
            yieldedToManual: false
          },
          {
            id: "ac-balanced-default",
            enabled: true,
            description: "Default to balanced preset on AC unless manually overridden",
            actionKind: "lease",
            currentlyMatched: true,
            activeLeaseId: null,
            yieldedToManual: true
          }
        ]
      },
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: refMonotonicNs,
      refWallMs: refWallMs
    }
  }
  if (mode === "dgpu-battery") {
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN32WW",
        batteryCount: 1,
        batteryName: "BAT0",
        dgpuPresent: true,
        acOnline: false,
        discharging: true,
        batCapacity: 74,
        batHealthX10: 938,
        batPowerUw: 24300000,
        batStatus: "Discharging",
        chargeType: "Fast",
        chargeStartThreshold: null,
        chargeEndThreshold: null,
        usbPdPowerUw: null,
        usbPdNegotiatedMaxUw: null,
        usbPdUnderpowered: false,
        daemonRunning: false,
        daemonActiveLeases: 0,
        pkgTempMc: 84000,
        effectivePl1Uw: 15000000,
        thermaldClamp: true,
        ppdProfile: "performance",
        ppdDrift: true,
        fan1Rpm: 3200,
        fan2Rpm: 3100,
        profile: "balanced",
        dgpuStatus: "active",
        okCount: 11,
        warnCount: 2,
        failCount: 0,
        needsRootCount: 3,
        findings: [
          {
            id: "GPU_DGPU_ACTIVE_ON_BAT",
            severity: "warn",
            category: "gpu",
            title: "dGPU active while discharging",
            detail: "runtime_status=active",
            hint: "Close GPU-bound apps or switch to hybrid iGPU rendering"
          },
          {
            id: "GPU_S0IX_PM_DISABLED",
            severity: "warn",
            category: "gpu",
            title: "NVIDIA S0ix power management disabled",
            detail: "EnableS0ixPowerManagement=0",
            hint: "Enable NVreg_EnableS0ixPowerManagement=1 in modprobe.d"
          }
        ]
      },
      ctl: {
        isTargetModel: true,
        conservation: true,
        camera: true,
        fnLock: false,
        usbCharging: true,
        profile: "balanced",
        profileChoices: ["low-power", "balanced", "performance"],
        activePreset: "balanced",
        presetChoices: ["quiet", "balanced", "performance"],
        supportsPresets: true,
        eppSummary: "balance_performance",
        kbdBrightness: 1,
        kbdMaxBrightness: 2,
        chargeStartThreshold: null,
        chargeEndThreshold: null,
        writable: { conservation_mode: true, camera_power: true, fn_lock: true, usb_charging: true, platform_profile: true, cpu_epp: true, kbd_backlight: true, charge_type: false },
        anyWritable: true
      },
      audio: {
        activeMode: "dynamic",
        availableModes: ["music", "dynamic"],
        backend: "lenovo_yoga_dsp",
        restartFree: true,
        noSuspendInstalled: true,
        quadAmpReady: true,
        ready: true
      },
      gpu: {
        present: true,
        dgpuPresent: true,
        dgpuStatus: "active",
        powerControl: "auto",
        unreadablePids: 39,
        clients: [
          { pid: 1573, comm: "Hyprland", deviceCount: 4 },
          { pid: 3918, comm: "chrome", deviceCount: 3 }
        ],
        totalClients: 2,
        overflowCount: 0,
        clientsHydrated: true
      },
      initialLoading: false,
      errorKey: "",
      daemonConnected: false,
      ringSamples: [],
      wakeBursts: [],
      leases: [],
      policyStatus: null,
      scenes: [],
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: 0,
      refWallMs: 0
    }
  }
  if (mode === "alert") {
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN32WW",
        batteryCount: 1,
        batteryName: "BAT0",
        dgpuPresent: true,
        acOnline: true,
        discharging: false,
        batCapacity: 96,
        batHealthX10: 938,
        batPowerUw: 0,
        batStatus: "Not charging",
        chargeType: "Standard",
        chargeStartThreshold: null,
        chargeEndThreshold: null,
        usbPdPowerUw: null,
        usbPdNegotiatedMaxUw: null,
        usbPdUnderpowered: false,
        daemonRunning: false,
        daemonActiveLeases: 0,
        pkgTempMc: 62000,
        effectivePl1Uw: 28000000,
        thermaldClamp: false,
        ppdProfile: "performance",
        ppdDrift: false,
        fan1Rpm: 2600,
        fan2Rpm: 2600,
        profile: "performance",
        dgpuStatus: "suspended",
        okCount: 11,
        warnCount: 1,
        failCount: 1,
        needsRootCount: 0,
        findings: [
          {
            id: "ESRT_READ_ERROR",
            severity: "fail",
            category: "esrt",
            title: "ESRT read error",
            detail: "io error",
            hint: "Run prana fw check with sudo to inspect UEFI capsule state"
          }
        ]
      },
      ctl: null,
      audio: null,
      gpu: {
        present: true,
        dgpuPresent: true,
        dgpuStatus: "suspended",
        powerControl: "auto",
        unreadablePids: 0,
        clients: [],
        totalClients: 0,
        overflowCount: 0,
        clientsHydrated: true
      },
      initialLoading: false,
      errorKey: "",
      daemonConnected: false,
      ringSamples: [],
      wakeBursts: [],
      leases: [],
      policyStatus: null,
      scenes: [],
      explain: null,
      audioHealth: null,
      audioBt: null,
      audioList: null,
      displayStatus: null,
      refMonotonicNs: 0,
      refWallMs: 0
    }
  }
  return {
    doctor: {
      model: "Yoga Pro 9 16IMH9",
      bios: "NKCN32WW",
      batteryCount: 1,
      batteryName: "BAT0",
      dgpuPresent: true,
      acOnline: true,
      discharging: false,
      batCapacity: 96,
      batHealthX10: 938,
      batPowerUw: 0,
      batStatus: "Not charging",
      chargeType: "Long_Life",
      chargeStartThreshold: null,
      chargeEndThreshold: null,
      usbPdPowerUw: null,
      usbPdNegotiatedMaxUw: null,
      usbPdUnderpowered: false,
      daemonRunning: false,
      daemonActiveLeases: 0,
      pkgTempMc: 48000,
      effectivePl1Uw: 28000000,
      thermaldClamp: false,
      ppdProfile: "performance",
      ppdDrift: false,
      fan1Rpm: 2600,
      fan2Rpm: 2600,
      profile: "performance",
      dgpuStatus: "suspended",
      okCount: 12,
      warnCount: 1,
      failCount: 0,
      needsRootCount: 3,
      findings: [
        {
          id: "GPU_S0IX_PM_DISABLED",
          severity: "warn",
          category: "gpu",
          title: "NVIDIA S0ix power management disabled",
          detail: "EnableS0ixPowerManagement=0",
          hint: "Enable NVreg_EnableS0ixPowerManagement=1 in modprobe.d"
        }
      ]
    },
    ctl: {
      isTargetModel: true,
      conservation: false,
      camera: true,
      fnLock: false,
      usbCharging: true,
      profile: "performance",
      profileChoices: ["low-power", "balanced", "performance"],
      activePreset: "performance",
      presetChoices: ["quiet", "balanced", "performance"],
      supportsPresets: true,
      eppSummary: "performance",
      kbdBrightness: 0,
      kbdMaxBrightness: 2,
      chargeStartThreshold: null,
      chargeEndThreshold: null,
      writable: {},
      anyWritable: false
    },
    audio: {
      activeMode: "music",
      availableModes: ["music", "dynamic"],
      backend: "lenovo_yoga_dsp",
      restartFree: true,
      noSuspendInstalled: true,
      quadAmpReady: true,
      ready: true
    },
    gpu: {
      present: true,
      dgpuStatus: "suspended",
      powerControl: "auto",
      unreadablePids: 0,
      clients: [],
      totalClients: 0,
      overflowCount: 0,
      clientsHydrated: true
    },
    initialLoading: false,
    errorKey: "",
    daemonConnected: false,
    ringSamples: [],
    wakeBursts: [],
    leases: [],
    policyStatus: null,
    scenes: [],
    explain: null,
    audioHealth: null,
    audioBt: null,
    audioList: null,
    displayStatus: null,
    refMonotonicNs: 0,
    refWallMs: 0
  }
}
