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
  "dynamic": true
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
// `prana audio set ... --json`, or `prana profile apply ... --json`.
function parseControlError(raw, exitCode) {
  var data = safeJsonParse(raw)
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

function buildAudioModeCommand(binary, mode) {
  var bin = resolveBinary(binary)
  if (!ALLOWED_AUDIO_MODES[mode]) return null
  return [bin, "audio", "set", mode, "--json"]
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
      refMonotonicNs: 0,
      refWallMs: 0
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
            detail: "Negotiated max 27.0 W"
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
          { id: "GPU_DGPU_ACTIVE_ON_BAT", severity: "warn", category: "gpu", title: "dGPU active while discharging", detail: "runtime_status=active" },
          { id: "GPU_S0IX_PM_DISABLED", severity: "warn", category: "gpu", title: "NVIDIA S0ix power management disabled", detail: "EnableS0ixPowerManagement=0" }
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
          { id: "ESRT_READ_ERROR", severity: "fail", category: "esrt", title: "ESRT read error", detail: "io error" }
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
        { id: "GPU_S0IX_PM_DISABLED", severity: "warn", category: "gpu", title: "NVIDIA S0ix power management disabled", detail: "EnableS0ixPowerManagement=0" }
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
    refMonotonicNs: 0,
    refWallMs: 0
  }
}
