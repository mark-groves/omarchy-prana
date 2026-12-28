// Pure JavaScript data model, parsers, UI sanitizers, and strict CLI command
// builders for the markgroves.prana Omarchy shell bar widget.
//
// Kept free of Qt/QML dependencies so every parser, allowlist, and UI-safety
// invariant can be verified headlessly with `node --test` in CI.

var MAX_JSON_BYTES = 262144
var MAX_CLIENTS = 6
var MAX_FINDINGS = 5
var MAX_CHOICES = 6
var MAX_KNOBS = 64

// Material Design Nerd Font glyphs (all U+F0000+ code points).
var ICON_LAPTOP = "\u{F0322}"       // md-laptop
var ICON_DGPU = "\u{F08AE}"         // md-expansion_card
var ICON_ALERT = "\u{F0028}"        // md-alert_circle
var ICON_REFRESH = "\u{F0450}"      // md-refresh
var ICON_CONSERVE = "\u{F120F}"     // md-battery_heart
var ICON_CAMERA = "\u{F0100}"       // md-camera
var ICON_FNLOCK = "\u{F033E}"       // md-lock
var ICON_USB = "\u{F11F0}"          // md-usb_port
var ICON_KBD = "\u{F030C}"          // md-keyboard
var ICON_MUSIC = "\u{F0387}"        // md-music_note
var ICON_DYNAMIC = "\u{F0EA2}"      // md-equalizer

var ALLOWED_PROFILES = {
  "low-power": true,
  "balanced": true,
  "performance": true
}

var ALLOWED_PRESETS = {
  "quiet": true,
  "balanced": true,
  "performance": true
}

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

function nonNegInt(value) {
  var parsed = Number(value)
  if (!isFinite(parsed) || parsed <= 0) return 0
  return Math.floor(parsed)
}

function finiteNumberOrNull(value) {
  return typeof value === "number" && isFinite(value) ? value : null
}

// Neutralizes markup characters and control bytes before passing dynamic text
// into any Omarchy-owned component (such as shared bar tooltips) whose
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

// Bounded JSON object parser for prana CLI stdout.
function safeJsonParse(raw) {
  var text = raw === undefined || raw === null ? "" : String(raw)
  if (text.length === 0 || text.length > MAX_JSON_BYTES) return null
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
  // Reject whitespace, shell metacharacters, option-like names, or parent traversal.
  if (/[\s;&|`$"'\\]/.test(candidate)) return "prana"
  if (candidate.charAt(0) === "-") return "prana"
  if (/(^|\/)\.\.(\/|$)/.test(candidate)) return "prana"
  return candidate
}

// Clamps optional background polling interval: 0 = disabled, else 10..3600 seconds.
function clampRefreshSeconds(value) {
  var parsed = parseInt(String(value === undefined || value === null ? "0" : value), 10)
  if (isNaN(parsed) || parsed <= 0) return 0
  return Math.max(10, Math.min(3600, parsed))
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
      severity: item.severity === "fail" ? "fail" : "warn",
      category: sanitizePlainText(item.category, 24),
      title: sanitizePlainText(item.title, 96),
      detail: sanitizePlainText(item.detail, 120)
    })
  }

  var model = sanitizePlainText(dmi.product_family || dmi.product_name || "83DN", 48)
  var bios = sanitizePlainText(dmi.bios_version || "?", 24)
  var batStatus = sanitizePlainText(bat.status || "", 24)
  var dgpuStatus = sanitizePlainText(dgpu.runtime_status || "unknown", 24)

  return {
    model: model,
    bios: bios,
    acOnline: adp.online === true,
    discharging: batStatus === "Discharging",
    batCapacity: finiteNumberOrNull(bat.capacity_pct),
    batHealthX10: finiteNumberOrNull(bat.health_pct_x10),
    batPowerUw: finiteNumberOrNull(bat.power_now_uw),
    batStatus: batStatus,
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

// Parses `prana ctl status --json` output, extracting per-knob writability and
// allowlisted ACPI platform_profile choices.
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
    if (canWrite) anyWritable = true
  }

  var profileChoices = []
  var rawChoices = Array.isArray(data.profile_choices) ? data.profile_choices : []
  for (var j = 0; j < rawChoices.length && profileChoices.length < MAX_CHOICES; j++) {
    var choice = sanitizePlainText(rawChoices[j], 24)
    if (ALLOWED_PROFILES[choice]) profileChoices.push(choice)
  }

  var presetChoices = []
  var rawPresets = Array.isArray(data.preset_choices) ? data.preset_choices : []
  for (var kIdx = 0; kIdx < rawPresets.length && presetChoices.length < MAX_CHOICES; kIdx++) {
    var preset = sanitizePlainText(rawPresets[kIdx], 24)
    if (ALLOWED_PRESETS[preset]) presetChoices.push(preset)
  }

  var rawActivePreset = sanitizePlainText(data.active_preset || "", 24)
  var activePreset = ALLOWED_PRESETS[rawActivePreset] ? rawActivePreset : ""

  var rawMaxKbd = finiteNumberOrNull(data.kbd_max_brightness)

  return {
    isTargetModel: data.is_target_model === true,
    conservation: data.conservation_mode === true,
    camera: data.camera_power === true,
    fnLock: data.fn_lock === true,
    usbCharging: data.usb_charging === true,
    profile: sanitizePlainText(data.platform_profile || "", 24),
    profileChoices: profileChoices,
    activePreset: activePreset,
    presetChoices: presetChoices,
    supportsPresets: presetChoices.length > 0,
    eppSummary: sanitizePlainText(data.epp_summary || "", 32),
    kbdBrightness: nonNegInt(data.kbd_brightness),
    kbdMaxBrightness: rawMaxKbd !== null ? Math.max(0, Math.floor(rawMaxKbd)) : 2,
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
    noSuspendInstalled: data.no_suspend_installed === true,
    quadAmpReady: data.quad_amp_ready === true,
    ready: data.ready === true && availableModes.length > 0
  }
}

// Parses `prana gpu clients --json` output into a bounded list of active dGPU clients.
function parseGpuClients(raw) {
  var data = safeJsonParse(raw)
  if (!data || !Array.isArray(data.clients)) return null

  var clients = []
  var validTotal = 0
  for (var i = 0; i < data.clients.length; i++) {
    var c = data.clients[i]
    if (!c || typeof c !== "object") continue
    validTotal += 1
    if (clients.length < MAX_CLIENTS) {
      clients.push({
        pid: nonNegInt(c.pid),
        comm: sanitizePlainText(c.comm || "unknown", 36),
        deviceCount: Array.isArray(c.device_paths) ? c.device_paths.length : 0
      })
    }
  }

  return {
    dgpuStatus: sanitizePlainText(data.dgpu_runtime_status || "unknown", 24),
    clients: clients,
    totalClients: validTotal,
    overflowCount: Math.max(0, validTotal - clients.length)
  }
}

// Chooses the bar glyph by priority: error/failure > active dGPU > idle laptop.
function barIconGlyph(dgpuStatus, failCount, hasError) {
  if (hasError || failCount > 0) return ICON_ALERT
  if (dgpuStatus === "active") return ICON_DGPU
  return ICON_LAPTOP
}

// Highlights the bar icon in the theme's urgent color on failures, CLI errors,
// or when the discrete GPU remains active while discharging on battery.
function isUrgentState(dgpuStatus, discharging, failCount, hasError) {
  return hasError || failCount > 0 || (dgpuStatus === "active" && discharging === true)
}

// Strict argv builders for opt-in `prana ctl` mutations (never shell-interpolated).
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

// Synthetic snapshots for `omarchy agent look plugin --set previewState=...`.
function previewSnapshot(mode) {
  if (mode === "dgpu-battery") {
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN32WW",
        acOnline: false,
        discharging: true,
        batCapacity: 74,
        batHealthX10: 938,
        batPowerUw: 24300000,
        batStatus: "Discharging",
        fan1Rpm: 3200,
        fan2Rpm: 3100,
        profile: "balanced",
        dgpuStatus: "active",
        okCount: 11,
        warnCount: 2,
        failCount: 0,
        needsRootCount: 3,
        findings: [
          { severity: "warn", category: "gpu", title: "dGPU active while discharging", detail: "runtime_status=active" },
          { severity: "warn", category: "gpu", title: "NVIDIA S0ix power management disabled", detail: "EnableS0ixPowerManagement=0" }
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
        writable: { conservation_mode: true, camera_power: true, fn_lock: true, usb_charging: true, platform_profile: true, cpu_epp: true, kbd_backlight: true },
        anyWritable: true
      },
      audio: {
        activeMode: "dynamic",
        availableModes: ["music", "dynamic"],
        noSuspendInstalled: true,
        quadAmpReady: true,
        ready: true
      },
      gpu: {
        dgpuStatus: "active",
        clients: [
          { pid: 1573, comm: "Hyprland", deviceCount: 4 },
          { pid: 3918, comm: "chrome", deviceCount: 3 }
        ],
        totalClients: 2,
        overflowCount: 0
      }
    }
  }
  if (mode === "alert") {
    return {
      doctor: {
        model: "Yoga Pro 9 16IMH9",
        bios: "NKCN32WW",
        acOnline: true,
        discharging: false,
        batCapacity: 96,
        batHealthX10: 938,
        batPowerUw: 0,
        batStatus: "Not charging",
        fan1Rpm: 2600,
        fan2Rpm: 2600,
        profile: "performance",
        dgpuStatus: "suspended",
        okCount: 11,
        warnCount: 1,
        failCount: 1,
        needsRootCount: 0,
        findings: [
          { severity: "fail", category: "esrt", title: "ESRT read error", detail: "io error" }
        ]
      },
      ctl: null,
      audio: null,
      gpu: { dgpuStatus: "suspended", clients: [], totalClients: 0, overflowCount: 0 }
    }
  }
  return {
    doctor: {
      model: "Yoga Pro 9 16IMH9",
      bios: "NKCN32WW",
      acOnline: true,
      discharging: false,
      batCapacity: 96,
      batHealthX10: 938,
      batPowerUw: 0,
      batStatus: "Not charging",
      fan1Rpm: 2600,
      fan2Rpm: 2600,
      profile: "performance",
      dgpuStatus: "suspended",
      okCount: 12,
      warnCount: 1,
      failCount: 0,
      needsRootCount: 3,
      findings: [
        { severity: "warn", category: "gpu", title: "NVIDIA S0ix power management disabled", detail: "EnableS0ixPowerManagement=0" }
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
      writable: {},
      anyWritable: false
    },
    audio: {
      activeMode: "music",
      availableModes: ["music", "dynamic"],
      noSuspendInstalled: true,
      quadAmpReady: true,
      ready: true
    },
    gpu: { dgpuStatus: "suspended", clients: [], totalClients: 0, overflowCount: 0 }
  }
}
