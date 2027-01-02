import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const modelPath = path.resolve(__dirname, "../Model.js")

function loadModel() {
  const code = fs.readFileSync(modelPath, "utf8")
  const sandbox = {}
  vm.runInNewContext(code, sandbox, { filename: "Model.js" })
  return sandbox
}

const Model = loadModel()

function assertValidNdjsonLine(line) {
  assert.equal(typeof line, "string")
  assert.equal(line.endsWith("\n"), true, "RPC payload must end with a single trailing newline")
  const body = line.slice(0, -1)
  assert.equal(body.includes("\n"), false, "RPC payload must be single-line NDJSON")
  assert.equal(body.includes("\r"), false, "RPC payload must not contain CR")
  const parsed = JSON.parse(body)
  assert.equal(typeof parsed, "object")
  assert.notEqual(parsed, null)
  assert.equal(Array.isArray(parsed), false)
  return parsed
}

// ---------------------------------------------------------------------------
// 1. Core sanitizers, JSON bounds, binary validation & setting clamps
// ---------------------------------------------------------------------------

test("sanitizePlainText neutralizes markup-shaped input and control chars", () => {
  const evil = "<img src=\"https://example.invalid/tracker\">\n\t<b>bold</b>\x00\x7f"
  const safe = Model.sanitizePlainText(evil, 120)
  assert.equal(safe.includes("<"), false)
  assert.equal(safe.includes(">"), false)
  assert.equal(safe.includes("\n"), false)
  assert.equal(safe.includes("\t"), false)
  assert.equal(safe.includes("\x00"), false)
  assert.match(safe, /img src=/)
  assert.equal(Model.sanitizePlainText(null), "")
  assert.equal(Model.sanitizePlainText(undefined), "")
})

test("sanitizePlainText bounds length with ellipsis", () => {
  const longText = "a".repeat(200)
  const out = Model.sanitizePlainText(longText, 32)
  assert.equal(out.length, 32)
  assert.equal(out.endsWith("\u2026"), true)
})

test("safeJsonParse rejects oversized, non-object, or malformed JSON", () => {
  assert.equal(Model.safeJsonParse(""), null)
  assert.equal(Model.safeJsonParse("not json"), null)
  assert.equal(Model.safeJsonParse("[]"), null)
  assert.equal(Model.safeJsonParse("42"), null)
  assert.equal(Model.safeJsonParse("null"), null)
  assert.equal(Model.safeJsonParse("x".repeat(Model.MAX_JSON_BYTES + 1)), null)
  assert.equal(Model.safeJsonParse('{"ok":true}', 4), null)
  const okObj = Model.safeJsonParse('{"ok":true,"n":7}')
  assert.ok(okObj)
  assert.equal(okObj.ok, true)
  assert.equal(okObj.n, 7)
})

test("resolveBinary validates binary path and rejects shell metacharacters or traversal", () => {
  assert.equal(Model.resolveBinary(""), "prana")
  assert.equal(Model.resolveBinary("prana; id"), "prana")
  assert.equal(Model.resolveBinary("--version"), "prana")
  assert.equal(Model.resolveBinary("../prana"), "prana")
  assert.equal(Model.resolveBinary("/usr/local/../bin/prana"), "prana")
  assert.equal(Model.resolveBinary("/home/grovr/.local/bin/prana"), "/home/grovr/.local/bin/prana")
})

test("clampRefreshSeconds enforces disabled (0) or 10..300s bounds", () => {
  assert.equal(Model.clampRefreshSeconds(0), 0)
  assert.equal(Model.clampRefreshSeconds(-5), 0)
  assert.equal(Model.clampRefreshSeconds("invalid"), 0)
  assert.equal(Model.clampRefreshSeconds(3), 10)
  assert.equal(Model.clampRefreshSeconds(10), 10)
  assert.equal(Model.clampRefreshSeconds("30"), 30)
  assert.equal(Model.clampRefreshSeconds(300), 300)
  assert.equal(Model.clampRefreshSeconds(99999), 300)
})

test("clampDefaultLeaseMinutes enforces 5..240 minute bounds", () => {
  assert.equal(Model.clampDefaultLeaseMinutes(1), 5)
  assert.equal(Model.clampDefaultLeaseMinutes(3), 5)
  assert.equal(Model.clampDefaultLeaseMinutes(5), 5)
  assert.equal(Model.clampDefaultLeaseMinutes(30), 30)
  assert.equal(Model.clampDefaultLeaseMinutes("60"), 60)
  assert.equal(Model.clampDefaultLeaseMinutes(240), 240)
  assert.equal(Model.clampDefaultLeaseMinutes(999), 240)
  assert.equal(Model.clampDefaultLeaseMinutes("invalid"), 30)
  assert.equal(Model.clampDefaultLeaseMinutes(null), 30)
  assert.equal(Model.clampDefaultLeaseMinutes(undefined), 30)
  assert.equal(Model.clampDefaultLeaseMinutes(-10), 5)
})

test("normalizeBarMetric accepts allowlisted bar metrics and falls back to off", () => {
  assert.equal(Model.normalizeBarMetric("off"), "off")
  assert.equal(Model.normalizeBarMetric("temp"), "temp")
  assert.equal(Model.normalizeBarMetric("watts"), "watts")
  assert.equal(Model.normalizeBarMetric("lease"), "lease")
  assert.equal(Model.normalizeBarMetric("TEMP"), "temp")
  assert.equal(Model.normalizeBarMetric(""), "off")
  assert.equal(Model.normalizeBarMetric(null), "off")
  assert.equal(Model.normalizeBarMetric("unknown"), "off")
  assert.equal(Model.normalizeBarMetric("temp;id"), "off")
})

// ---------------------------------------------------------------------------
// 2. Daemon Unix socket precedence & path safety
// ---------------------------------------------------------------------------

test("resolveDaemonSocketPaths enforces v0.3 precedence, deduplication, path safety, and never uses /tmp", () => {
  const ordered = Array.from(
    Model.resolveDaemonSocketPaths("/run/user/1000", "/var/lib/state", "/home/alice")
  )
  assert.deepEqual(ordered, [
    "/run/user/1000/prana.sock",
    "/var/lib/state/prana/prana.sock",
    "/home/alice/.local/state/prana/prana.sock"
  ])
  assert.equal(ordered.some((p) => p.startsWith("/tmp")), false)

  // Deduplicates when XDG_STATE_HOME equals HOME/.local/state (including trailing slashes).
  const deduped = Array.from(
    Model.resolveDaemonSocketPaths("/run/user/1000/", "/home/alice/.local/state/", "/home/alice/")
  )
  assert.deepEqual(deduped, [
    "/run/user/1000/prana.sock",
    "/home/alice/.local/state/prana/prana.sock"
  ])

  // Rejects relative paths, control chars, and `..` traversal components.
  const rejected = Array.from(
    Model.resolveDaemonSocketPaths("relative/run", "/var/state/../evil", "/home/alice/..")
  )
  assert.deepEqual(rejected, [])

  // Empty env never falls back to /tmp/prana.sock.
  const empty = Array.from(Model.resolveDaemonSocketPaths("", "", ""))
  assert.deepEqual(empty, [])
  assert.equal(empty.includes("/tmp/prana.sock"), false)
})

// ---------------------------------------------------------------------------
// 3. Token humanization & profile summary deduplication
// ---------------------------------------------------------------------------

test("humanizeToken maps known hardware tokens, title-cases unknowns, and sanitizes markup", () => {
  assert.equal(Model.humanizeToken("Long_Life"), "Long Life")
  assert.equal(Model.humanizeToken("balance_performance"), "Balance Perf")
  assert.equal(Model.humanizeToken("low-power"), "Low Power")
  assert.equal(Model.humanizeToken("custom_turbo_mode"), "Custom Turbo Mode")
  assert.equal(Model.humanizeToken("ultra-quiet"), "Ultra Quiet")
  assert.equal(Model.humanizeToken(""), "")
  assert.equal(Model.humanizeToken(null), "")

  const safe = Model.humanizeToken("<b>fast_mode</b>")
  assert.equal(safe.includes("<"), false)
  assert.equal(safe.includes(">"), false)
})

test("formatProfileSummary deduplicates matching profile/EPP tokens cleanly", () => {
  assert.equal(Model.formatProfileSummary("performance", "performance"), "Performance")
  assert.equal(Model.formatProfileSummary("balanced", "balance_performance"), "Balanced \u00B7 Balance Perf")
  assert.equal(Model.formatProfileSummary("balanced", ""), "Balanced")
  assert.equal(Model.formatProfileSummary("", "power"), "Power")
  assert.equal(Model.formatProfileSummary("", ""), "")
})

// ---------------------------------------------------------------------------
// 4. Cycling helpers & icon glyphs
// ---------------------------------------------------------------------------

test("nextPreset, nextBarMetric, nextKbdLevel, presetIconGlyph, and barIconGlyph work cleanly", () => {
  assert.equal(Model.nextPreset("quiet"), "balanced")
  assert.equal(Model.nextPreset("balanced"), "performance")
  assert.equal(Model.nextPreset("performance"), "quiet")
  assert.equal(Model.nextPreset("unknown"), "balanced")

  assert.equal(Model.nextBarMetric("off"), "temp")
  assert.equal(Model.nextBarMetric("temp"), "watts")
  assert.equal(Model.nextBarMetric("watts"), "lease")
  assert.equal(Model.nextBarMetric("lease"), "off")
  assert.equal(Model.nextBarMetric("bogus"), "temp")

  assert.equal(Model.presetIconGlyph("quiet"), Model.ICON_QUIET)
  assert.equal(Model.presetIconGlyph("balanced"), Model.ICON_BALANCED)
  assert.equal(Model.presetIconGlyph("performance"), Model.ICON_PERF)
  assert.equal(Model.presetIconGlyph("low-power"), Model.ICON_QUIET)
  assert.equal(Model.presetIconGlyph("unknown"), Model.ICON_BALANCED)
  assert.notEqual(Model.ICON_QUIET, Model.ICON_BALANCED)
  assert.notEqual(Model.ICON_BALANCED, Model.ICON_PERF)
  assert.notEqual(Model.ICON_QUIET, Model.ICON_PERF)

  assert.equal(Model.nextKbdLevel(0, 2), 1)
  assert.equal(Model.nextKbdLevel(1, 2), 2)
  assert.equal(Model.nextKbdLevel(2, 2), 0)
  assert.equal(Model.nextKbdLevel(0, 0), 0)
  assert.equal(Model.nextKbdLevel(-1, 2), 1)

  assert.equal(Model.barIconGlyph("suspended", 0, false), Model.ICON_LAPTOP)
  assert.equal(Model.barIconGlyph("active", 0, false), Model.ICON_DGPU)
  assert.equal(Model.barIconGlyph("suspended", 1, false), Model.ICON_ALERT)
  assert.equal(Model.barIconGlyph("suspended", 0, true), Model.ICON_ALERT)
})

// ---------------------------------------------------------------------------
// 5. Legacy CLI parsers & parseStatus v0.3.0 / v0.2.0 / cross-OEM gating
// ---------------------------------------------------------------------------

test("parseDoctor parses live-shaped report, filters warn/fail, caps findings, and neutralizes markup", () => {
  const sample = JSON.stringify({
    summary: { ok: 12, warn: 1, fail: 0, needs_root: 3 },
    dmi: { product_family: "<script>Yoga Pro 9</script>", bios_version: "NKCN32WW" },
    power: {
      adp0: { online: true },
      bat0: { capacity_pct: 96, health_pct_x10: 938, power_now_uw: 0, status: "Not charging" },
      fans: { fan1_rpm: 3300, fan2_rpm: 3100 },
      platform_profile: { current: "performance" }
    },
    gpu: { dgpu: { runtime_status: "suspended" } },
    findings: [
      { severity: "ok", category: "dmi", title: "Target laptop detected", detail: "ok" },
      { severity: "needs_root", category: "esrt", title: "ESRT requires root", detail: "denied" },
      { severity: "warn", category: "gpu", title: "<img src=x>NVIDIA S0ix disabled", detail: "EnableS0ix=0" }
    ]
  })
  const parsed = Model.parseDoctor(sample)
  assert.ok(parsed)
  assert.equal(parsed.model.includes("<"), false)
  assert.equal(parsed.bios, "NKCN32WW")
  assert.equal(parsed.batCapacity, 96)
  assert.equal(parsed.batHealthX10, 938)
  assert.equal(parsed.fan1Rpm, 3300)
  assert.equal(parsed.dgpuStatus, "suspended")
  assert.equal(parsed.findings.length, 1)
  assert.equal(parsed.findings[0].title.includes("<"), false)
  assert.equal(parsed.findings[0].title.includes(">"), false)

  const manyFindings = Array.from({ length: 12 }, (_, i) => ({
    severity: i % 2 === 0 ? "warn" : "fail",
    category: "gpu",
    title: `Finding ${i}`,
    detail: "detail"
  }))
  const capped = Model.parseDoctor(JSON.stringify({
    summary: { ok: 1, warn: 6, fail: 6, needs_root: 0 },
    dmi: { product_name: "83DN" },
    power: {},
    gpu: {},
    findings: manyFindings
  }))
  assert.ok(capped)
  assert.equal(capped.findings.length, Model.MAX_FINDINGS)
  assert.equal(Model.parseDoctor(JSON.stringify({ summary: {} })), null)
})

test("parseGpuClients bounds list size, skips malformed rows, and neutralizes markup in comm", () => {
  const clients = [null, "bad-entry"]
  for (let i = 0; i < 10; i++) {
    clients.push({ pid: 1000 + i, comm: `<a href="x">proc-${i}</a>`, device_paths: ["/dev/nvidia0"] })
  }
  const parsed = Model.parseGpuClients(JSON.stringify({
    dgpu_runtime_status: "active",
    clients
  }))
  assert.ok(parsed)
  assert.equal(parsed.dgpuStatus, "active")
  assert.equal(parsed.clients.length, Model.MAX_CLIENTS)
  assert.equal(parsed.totalClients, 10)
  assert.equal(parsed.overflowCount, 10 - Model.MAX_CLIENTS)
  assert.equal(parsed.clientsHydrated, true)
  assert.equal(parsed.clients[0].comm.includes("<"), false)
  assert.equal(parsed.clients[0].comm.includes(">"), false)
})

test("parseCtlStatus extracts writability map, presets, nullables, and allowlisted profile choices", () => {
  const parsed = Model.parseCtlStatus(JSON.stringify({
    is_target_model: true,
    conservation_mode: true,
    camera_power: false,
    fn_lock: null,
    usb_charging: null,
    platform_profile: "balanced",
    profile_choices: ["low-power", "balanced", "performance", "evil;rm"],
    active_preset: "balanced",
    preset_choices: ["quiet", "balanced", "performance", "turbo;id"],
    epp_summary: "balance_performance",
    kbd_brightness: 1,
    kbd_max_brightness: 2,
    knobs: [
      { name: "conservation_mode", writable: true },
      { name: "camera_power", writable: false }
    ]
  }))
  assert.ok(parsed)
  assert.equal(parsed.conservation, true)
  assert.equal(parsed.camera, false)
  assert.equal(parsed.fnLock, null)
  assert.equal(parsed.usbCharging, null)
  assert.deepEqual(Array.from(parsed.profileChoices), ["low-power", "balanced", "performance"])
  assert.deepEqual(Array.from(parsed.presetChoices), ["quiet", "balanced", "performance"])
  assert.equal(parsed.activePreset, "balanced")
  assert.equal(parsed.supportsPresets, true)
  assert.equal(parsed.writable.conservation_mode, true)
  assert.equal(parsed.writable.camera_power, false)
  assert.equal(parsed.anyWritable, true)
  assert.equal(Model.parseCtlStatus(JSON.stringify({ is_target_model: "yes" })), null)
})

test("parseAudioStatus filters to allowlisted music/dynamic modes and rejects legacy or bad payloads", () => {
  const parsed = Model.parseAudioStatus(JSON.stringify({
    active_mode: "music",
    available_modes: ["music", "dynamic", "legacy", "<img src=x>", "music"],
    no_suspend_installed: true,
    quad_amp_ready: true,
    ready: true
  }))
  assert.ok(parsed)
  assert.equal(parsed.activeMode, "music")
  assert.deepEqual(Array.from(parsed.availableModes), ["music", "dynamic"])
  assert.equal(parsed.noSuspendInstalled, true)
  assert.equal(parsed.quadAmpReady, true)
  assert.equal(parsed.ready, true)

  const legacyActive = Model.parseAudioStatus(JSON.stringify({
    active_mode: "legacy",
    available_modes: ["music"],
    ready: true
  }))
  assert.equal(legacyActive.activeMode, "")
  assert.equal(Model.parseAudioStatus(JSON.stringify({ ready: true })), null)
})

test("parseControlError extracts structured v2 error JSON and rejects non-errors", () => {
  const parsed = Model.parseControlError(JSON.stringify({
    schema_version: 2,
    ok: false,
    command: "ctl preset",
    error: {
      code: "STATE_CONFLICT",
      message: "<b>Previous value mismatch</b>\nexpected=quiet",
      detail: "actual=performance"
    }
  }), 4)
  assert.ok(parsed)
  assert.equal(parsed.code, "STATE_CONFLICT")
  assert.equal(parsed.message.includes("<"), false)
  assert.equal(parsed.message.includes("\n"), false)
  assert.equal(parsed.exitCode, 4)

  assert.equal(Model.parseControlError(JSON.stringify({ schema_version: 2, ok: true }), 0), null)
  assert.equal(Model.parseControlError("plain text error", 1), null)
})

test("parseStatus preserves null EC booleans, handles cross-OEM desktop/iGPU and v0.2 inference", () => {
  // Desktop / iGPU-only v0.3 payload with null EC booleans and single fan.
  const desktop = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "ThinkStation P3",
    ac_online: true,
    battery_count: 0,
    battery_pct: null,
    dgpu_present: false,
    dgpu_status: null,
    conservation_mode: null,
    fan1_rpm: 1850,
    fan2_rpm: null,
    pkg_temp_mc: 47000,
    effective_pl1_uw: 65000000,
    ctl_writable: {},
    ctl_values: {
      camera: null,
      fn_lock: null,
      usb_charging: null
    },
    summary: { ok: 8, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(desktop)
  assert.equal(desktop.ctl.conservation, null, "null conservation_mode must not coerce to false")
  assert.equal(desktop.ctl.camera, null, "null camera must not coerce to false")
  assert.equal(desktop.ctl.fnLock, null, "null fn_lock must not coerce to false")
  assert.equal(desktop.ctl.usbCharging, null, "null usb_charging must not coerce to false")
  assert.equal(desktop.doctor.batteryCount, 0)
  assert.equal(desktop.doctor.dgpuPresent, false)
  assert.equal(desktop.gpu.present, false)
  assert.equal(desktop.doctor.fan1Rpm, 1850)
  assert.equal(desktop.doctor.fan2Rpm, null)

  // v0.2.0 payload omitting dgpu_present and battery_count infers both cleanly.
  const legacyLaptop = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "Yoga Pro 9 16IMH9",
    ac_online: true,
    battery_pct: 84,
    battery_status: "Not charging",
    dgpu_status: "suspended",
    ctl_writable: {},
    ctl_values: {},
    summary: { ok: 10, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(legacyLaptop)
  assert.equal(legacyLaptop.doctor.batteryCount, 1)
  assert.equal(legacyLaptop.doctor.dgpuPresent, true)
  assert.equal(legacyLaptop.gpu.present, true)

  const legacyMinimal = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "Generic Box",
    ac_online: true,
    battery_pct: null,
    dgpu_status: null,
    ctl_writable: {},
    ctl_values: {},
    summary: { ok: 5, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(legacyMinimal)
  assert.equal(legacyMinimal.doctor.batteryCount, 0)
  assert.equal(legacyMinimal.doctor.dgpuPresent, false)

  assert.equal(Model.parseStatus(JSON.stringify({ schema_version: 1, summary: {} })), null)
  assert.equal(Model.parseStatus(JSON.stringify({ schema_version: 2 })), null)
})

test("parseStatus handles charge thresholds, USB-PD telemetry, and inline vs deferred dgpu_clients", () => {
  // Charge_type alone stays excluded from anyWritable.
  const chargeTypeOnly = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "LENOVO 83DN",
    ctl_writable: {
      conservation: false,
      camera: false,
      fn_lock: false,
      usb_charging: false,
      profile: false,
      epp: false,
      kbd: false,
      charge_type: true,
      charge_start_threshold: false,
      charge_end_threshold: false
    },
    ctl_values: {},
    summary: { ok: 1, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(chargeTypeOnly)
  assert.equal(chargeTypeOnly.ctl.writable.charge_type, true)
  assert.equal(chargeTypeOnly.ctl.anyWritable, false)

  // Inline dgpu_clients (both device_paths and device_count forms), thresholds, and USB-PD.
  const inlineClients = [
    { pid: 1001, comm: "<b>Hyprland</b>", device_paths: ["/dev/nvidia0", "/dev/nvidiactl"] },
    { pid: 1002, comm: "<img src=x>chrome", device_count: 3 }
  ]
  for (let i = 2; i < 9; i++) {
    inlineClients.push({ pid: 2000 + i, comm: `worker-${i}`, device_count: 1 })
  }

  const rich = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "<img src=x>ThinkPad T14",
    ac_online: true,
    battery_count: 1,
    battery_pct: 75,
    battery_status: "Charging",
    charge_start_threshold: 40,
    charge_end_threshold: 80,
    usb_pd_power_uw: 45000000,
    usb_pd_negotiated_max_uw: 100000000,
    usb_pd_underpowered: true,
    dgpu_present: true,
    dgpu_status: "active",
    dgpu_client_count: 9,
    dgpu_clients: inlineClients,
    ctl_writable: {
      conservation: false,
      camera: false,
      fn_lock: false,
      usb_charging: false,
      profile: false,
      epp: false,
      kbd: false,
      charge_type: false,
      charge_start_threshold: true,
      charge_end_threshold: true
    },
    ctl_values: {},
    summary: { ok: 10, warn: 1, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(rich)
  assert.equal(rich.doctor.model.includes("<"), false)
  assert.equal(rich.doctor.usbPdPowerUw, 45000000)
  assert.equal(rich.doctor.usbPdNegotiatedMaxUw, 100000000)
  assert.equal(rich.doctor.usbPdUnderpowered, true)
  assert.equal(rich.doctor.chargeStartThreshold, 40)
  assert.equal(rich.doctor.chargeEndThreshold, 80)
  assert.equal(rich.ctl.chargeStartThreshold, 40)
  assert.equal(rich.ctl.chargeEndThreshold, 80)
  assert.equal(rich.ctl.writable.charge_control_start_threshold, true)
  assert.equal(rich.ctl.writable.charge_control_end_threshold, true)
  assert.equal(rich.ctl.anyWritable, true)
  assert.equal(rich.gpu.clientsHydrated, true)
  assert.equal(rich.gpu.clients.length, Model.MAX_CLIENTS)
  assert.equal(rich.gpu.totalClients, 9)
  assert.equal(rich.gpu.overflowCount, 9 - Model.MAX_CLIENTS)
  assert.equal(rich.gpu.clients[0].deviceCount, 2)
  assert.equal(rich.gpu.clients[1].deviceCount, 3)
  assert.equal(rich.gpu.clients[0].comm.includes("<"), false)
  assert.equal(rich.gpu.clients[1].comm.includes("<"), false)

  // Absent inline dgpu_clients with non-zero count must NOT flicker overflowCount.
  const deferred = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "Yoga Pro 9 16IMH9",
    dgpu_present: true,
    dgpu_status: "active",
    dgpu_client_count: 4,
    ctl_writable: {},
    ctl_values: {},
    summary: { ok: 8, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(deferred)
  assert.equal(deferred.gpu.clientsHydrated, false)
  assert.equal(deferred.gpu.clients.length, 0)
  assert.equal(deferred.gpu.totalClients, 4)
  assert.equal(deferred.gpu.overflowCount, 0)
})

// ---------------------------------------------------------------------------
// 6. 3-tier severity classification (urgent / warning / normal)
// ---------------------------------------------------------------------------

test("severityTier, isUrgentState, and isWarningState classify all 3 tiers accurately", () => {
  // isUrgentState
  assert.equal(Model.isUrgentState("suspended", false, 0, false, 50000), false)
  assert.equal(Model.isUrgentState("active", false, 0, false, 70000), false)
  assert.equal(Model.isUrgentState("active", true, 0, false, 70000), true)
  assert.equal(Model.isUrgentState("suspended", false, 1, false, 50000), true)
  assert.equal(Model.isUrgentState("suspended", false, 0, true, 50000), true)
  assert.equal(Model.isUrgentState("suspended", false, 0, false, 95000), true)
  assert.equal(Model.isUrgentState("suspended", false, 0, false, 94999), false)

  const healthyDoc = {
    discharging: false,
    failCount: 0,
    warnCount: 0,
    pkgTempMc: 52000,
    thermaldClamp: false,
    ppdDrift: false,
    usbPdUnderpowered: false,
    chargeType: "Standard",
    dgpuStatus: "suspended"
  }
  const idleGpu = { dgpuStatus: "suspended" }

  // Normal state
  assert.equal(Model.isWarningState(healthyDoc, false), false)
  assert.equal(Model.severityTier(healthyDoc, idleGpu, false), "normal")

  // Warning triggers
  assert.equal(Model.isWarningState({ ...healthyDoc, warnCount: 1 }, false), true)
  assert.equal(Model.severityTier({ ...healthyDoc, warnCount: 1 }, idleGpu, false), "warning")
  assert.equal(Model.isWarningState({ ...healthyDoc, thermaldClamp: true }, false), true)
  assert.equal(Model.severityTier({ ...healthyDoc, thermaldClamp: true }, idleGpu, false), "warning")
  assert.equal(Model.isWarningState({ ...healthyDoc, ppdDrift: true }, false), true)
  assert.equal(Model.severityTier({ ...healthyDoc, ppdDrift: true }, idleGpu, false), "warning")
  assert.equal(Model.isWarningState({ ...healthyDoc, usbPdUnderpowered: true }, false), true)
  assert.equal(Model.severityTier({ ...healthyDoc, usbPdUnderpowered: true }, idleGpu, false), "warning")
  assert.equal(Model.isWarningState({ ...healthyDoc, chargeType: "Fast" }, false), true)
  assert.equal(Model.severityTier({ ...healthyDoc, chargeType: "Fast" }, idleGpu, false), "warning")

  // hasError suppresses warning in favor of urgent
  assert.equal(Model.isWarningState({ ...healthyDoc, warnCount: 2 }, true), false)
  assert.equal(Model.severityTier({ ...healthyDoc, warnCount: 2 }, idleGpu, true), "urgent")

  // Urgent triggers (always take precedence over warning)
  assert.equal(Model.severityTier({ ...healthyDoc, failCount: 1, warnCount: 2 }, idleGpu, false), "urgent")
  assert.equal(Model.severityTier(healthyDoc, idleGpu, true), "urgent")
  assert.equal(Model.severityTier({ ...healthyDoc, discharging: true }, { dgpuStatus: "active" }, false), "urgent")
  assert.equal(Model.severityTier({ ...healthyDoc, pkgTempMc: 95000 }, idleGpu, false), "urgent")
})

// ---------------------------------------------------------------------------
// 7. Daemon parsers, event handling, sample merging, leases & bar metric
// ---------------------------------------------------------------------------

test("parseWatchSample calculates dGPU active %, parses USB-PD/throttle/clients, and sanitizes alerts", () => {
  const sample = Model.parseWatchSample(JSON.stringify({
    sample_index: 12,
    monotonic_ns: 120000000000,
    elapsed_ms: 24000,
    local_time: "14:02:10",
    model: "<b>Yoga Pro 9</b>",
    ac_online: false,
    battery_pct: 66,
    battery_status: "Discharging",
    battery_power_uw: 21400000,
    usb_pd_power_uw: 45000000,
    usb_pd_negotiated_max_uw: 100000000,
    pkg_temp_mc: 84500,
    fan1_rpm: 3500,
    fan2_rpm: 3400,
    platform_profile: "balanced",
    cpu_epp: "balance_performance",
    active_preset: "balanced",
    dgpu_status: "active",
    dgpu_delta_active_ms: 3000,
    dgpu_delta_suspended_ms: 1000,
    dgpu_clients: [
      { pid: 1573, comm: "<b>Hyprland</b>", device_paths: ["/dev/nvidia0", "/dev/nvidiactl"] },
      { pid: 3918, comm: "<img src=x>chrome", device_count: 2 }
    ],
    pkg_throttle_count_delta: 2,
    core_throttle_count_delta: 4,
    alerts: [
      { id: "PWR_UNDERPOWERED_CHARGER", severity: "warn", message: "<script>Underpowered</script>" }
    ]
  }))
  assert.ok(sample)
  assert.equal(sample.model.includes("<"), false)
  assert.equal(sample.pkgTempMc, 84500)
  assert.equal(sample.batteryPowerUw, 21400000)
  assert.equal(sample.fan1Rpm, 3500)
  assert.equal(sample.fan2Rpm, 3400)
  assert.equal(sample.usbPdPowerUw, 45000000)
  assert.equal(sample.usbPdNegotiatedMaxUw, 100000000)
  assert.equal(sample.pkgThrottleCountDelta, 2)
  assert.equal(sample.coreThrottleCountDelta, 4)
  assert.equal(sample.dgpuActivePct, 75)
  assert.equal(sample.dgpuClients.length, 2)
  assert.equal(sample.dgpuClients[0].deviceCount, 2)
  assert.equal(sample.dgpuClients[1].deviceCount, 2)
  assert.equal(sample.dgpuClients[0].comm.includes("<"), false)
  assert.equal(sample.dgpuClients[1].comm.includes("<"), false)
  assert.equal(sample.alerts.length, 1)
  assert.equal(sample.alerts[0].id, "PWR_UNDERPOWERED_CHARGER")
  assert.equal(sample.alerts[0].message.includes("<"), false)

  // When delta timers are absent, falls back to 100% for active and 0% for suspended.
  const activeFallback = Model.parseWatchSample({ dgpu_status: "active" })
  assert.equal(activeFallback.dgpuActivePct, 100)
  const idleFallback = Model.parseWatchSample({ dgpu_status: "suspended" })
  assert.equal(idleFallback.dgpuActivePct, 0)

  assert.equal(Model.parseWatchSample("not-json"), null)
  assert.equal(Model.parseWatchSample("[]"), null)
})

test("mergeSampleIntoState updates live telemetry while preserving static controls, PL1, findings, and audio", () => {
  const base = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "Yoga Pro 9 16IMH9",
    ac_online: true,
    battery_count: 1,
    battery_pct: 90,
    battery_status: "Not charging",
    battery_power_uw: 0,
    pkg_temp_mc: 50000,
    effective_pl1_uw: 28000000,
    thermald_clamp: false,
    fan1_rpm: 2400,
    fan2_rpm: 2400,
    dgpu_present: true,
    dgpu_status: "suspended",
    dgpu_client_count: 0,
    audio_mode: "music",
    audio_available_modes: ["music", "dynamic"],
    audio_ready: true,
    ctl_writable: {
      conservation: true,
      camera: false,
      fn_lock: true,
      usb_charging: true,
      profile: true,
      epp: true,
      kbd: true
    },
    ctl_values: {
      camera: false,
      fn_lock: true,
      usb_charging: true,
      kbd_level: 1,
      kbd_max: 2
    },
    summary: { ok: 12, warn: 1, fail: 0, needs_root: 0 },
    issues: [
      { id: "WARN_1", severity: "warn", category: "gpu", title: "Existing finding", detail: "kept" }
    ]
  }))
  assert.ok(base)

  const sample = Model.parseWatchSample({
    sample_index: 5,
    ac_online: false,
    battery_pct: 88,
    battery_status: "Discharging",
    battery_power_uw: 24500000,
    pkg_temp_mc: 86000,
    fan1_rpm: 4100,
    fan2_rpm: 4000,
    dgpu_status: "active",
    dgpu_clients: [{ pid: 1573, comm: "Hyprland", device_paths: ["/dev/nvidia0"] }],
    alerts: [{ id: "PWR_UNDERPOWERED_CHARGER", severity: "warn", message: "Underpowered" }]
  })
  assert.ok(sample)

  const merged = Model.mergeSampleIntoState(base, sample)
  assert.ok(merged)

  // Live telemetry updated
  assert.equal(merged.doctor.pkgTempMc, 86000)
  assert.equal(merged.doctor.batPowerUw, 24500000)
  assert.equal(merged.doctor.fan1Rpm, 4100)
  assert.equal(merged.doctor.fan2Rpm, 4000)
  assert.equal(merged.doctor.acOnline, false)
  assert.equal(merged.doctor.discharging, true)
  assert.equal(merged.doctor.usbPdUnderpowered, true)
  assert.equal(merged.gpu.dgpuStatus, "active")
  assert.equal(merged.gpu.clients.length, 1)
  assert.equal(merged.gpu.clientsHydrated, true)

  // Non-sample fields preserved intact
  assert.equal(merged.doctor.effectivePl1Uw, 28000000)
  assert.equal(merged.doctor.findings.length, 1)
  assert.equal(merged.doctor.findings[0].id, "WARN_1")
  assert.equal(merged.ctl.writable.conservation_mode, true)
  assert.equal(merged.ctl.writable.camera_power, false)
  assert.equal(merged.ctl.camera, false)
  assert.equal(merged.ctl.fnLock, true)
  assert.equal(merged.ctl.usbCharging, true)
  assert.equal(merged.audio.activeMode, "music")
  assert.equal(merged.audio.ready, true)
})

test("daemon response parsers handle status, bounded ring, leases, and policy responses", () => {
  const daemonStatus = Model.parseDaemonStatus(JSON.stringify({
    ok: true,
    tick_count: 140,
    active_leases: 2,
    expired_rollbacks: 1,
    ring_len: 60,
    wake_bursts_count: 3,
    crash_recoveries: 0,
    rehydrated_leases: 1,
    latest_sample: { sample_index: 140, pkg_temp_mc: 58000, dgpu_status: "suspended" }
  }))
  assert.ok(daemonStatus)
  assert.equal(daemonStatus.tickCount, 140)
  assert.equal(daemonStatus.activeLeases, 2)
  assert.equal(daemonStatus.latestSample.pkgTempMc, 58000)
  assert.equal(Model.parseDaemonStatus(JSON.stringify({ ok: false })), null)

  // Ring response bounded to MAX_RING_SAMPLES (retaining latest entries).
  const overLimit = Model.MAX_RING_SAMPLES + 25
  const rawSamples = Array.from({ length: overLimit }, (_, i) => ({
    sample_index: i + 1,
    pkg_temp_mc: 50000 + i * 100,
    battery_power_uw: 10000000 + i * 10000,
    fan1_rpm: 2000 + i,
    dgpu_status: "suspended"
  }))
  const ring = Model.parseDaemonRing(JSON.stringify({
    ok: true,
    samples: rawSamples,
    wake_bursts: [
      { sample_index: 5, monotonic_ns: 1000, delta_active_ms: 1200, clients: ["<b>chrome</b>"] }
    ]
  }))
  assert.ok(ring)
  assert.equal(ring.samples.length, Model.MAX_RING_SAMPLES)
  assert.equal(ring.samples[ring.samples.length - 1].sampleIndex, overLimit)
  assert.equal(ring.wakeBursts.length, 1)
  assert.equal(ring.wakeBursts[0].clients[0].includes("<"), false)
  assert.equal(Model.parseDaemonRing(JSON.stringify({ ok: false, samples: [] })), null)

  // Single lease parser
  const lease = Model.parseDaemonLease({
    id: 42,
    knob: "preset",
    previous: "balanced",
    applied: "<b>performance</b>",
    created_at_ns: 100000000000,
    expires_at_ns: 1000000000000,
    owner: "manual",
    policy_rule: "",
    condition_held: false
  })
  assert.ok(lease)
  assert.equal(lease.id, 42)
  assert.equal(lease.knob, "preset")
  assert.equal(lease.owner, "manual")
  assert.equal(lease.applied.includes("<"), false)
  assert.equal(lease.expiresAtNs, 1000000000000)
  assert.equal(Model.parseDaemonLease(null), null)
  assert.equal(Model.parseDaemonLease({ id: 0, knob: "preset" }), null)
  assert.equal(Model.parseDaemonLease({ id: 1, knob: "" }), null)

  // Leases list parser skips malformed entries
  const leasesParsed = Model.parseDaemonLeases(JSON.stringify({
    ok: true,
    expired_rollbacks: 3,
    failed_rollbacks: 1,
    leases: [
      { id: 1, knob: "preset", applied: "quiet", owner: "manual", expires_at_ns: 800000000000 },
      null,
      { id: 0, knob: "bad" },
      { id: 2, knob: "conservation_mode", applied: "on", owner: "policy", policy_rule: "ac-rule", expires_at_ns: 1100000000000 }
    ]
  }))
  assert.ok(leasesParsed)
  assert.equal(leasesParsed.leases.length, 2)
  assert.equal(leasesParsed.leases[1].owner, "policy")
  assert.equal(leasesParsed.expiredRollbacks, 3)
  assert.equal(leasesParsed.failedRollbacks, 1)

  // Policy status & reload parsers
  const policyStatus = Model.parseDaemonPolicyStatus(JSON.stringify({
    ok: true,
    loaded: true,
    policy_path: "/etc/prana/policy.json",
    load_error: "",
    rule_count: 2,
    rules: [
      { id: "r1", enabled: true, description: "<b>Rule 1</b>", action_kind: "lease", currently_matched: true, active_lease_id: 2, yielded_to_manual: false },
      { id: "", enabled: true }
    ]
  }))
  assert.ok(policyStatus)
  assert.equal(policyStatus.loaded, true)
  assert.equal(policyStatus.ruleCount, 2)
  assert.equal(policyStatus.rules.length, 1)
  assert.equal(policyStatus.rules[0].description.includes("<"), false)

  const policyReload = Model.parseDaemonPolicyReload(JSON.stringify({
    ok: true,
    loaded: true,
    policy_path: "/etc/prana/policy.json",
    rule_count: 5,
    rules: []
  }))
  assert.ok(policyReload)
  assert.equal(policyReload.ok, true)
  assert.equal(policyReload.loaded, true)
  assert.equal(policyReload.ruleCount, 5)

  // ok: false policy_reload must preserve sanitized error details instead of returning null.
  const failedReload = Model.parseDaemonPolicyReload(JSON.stringify({
    ok: false,
    loaded: false,
    policy_path: "/etc/prana/policy.json",
    rule_count: 2,
    error: "<b>invalid rule syntax on line 4</b>"
  }))
  assert.ok(failedReload)
  assert.equal(failedReload.ok, false)
  assert.equal(failedReload.loaded, false)
  assert.equal(failedReload.ruleCount, 2)
  assert.equal(failedReload.loadError.includes("<"), false)
  assert.match(failedReload.loadError, /invalid rule syntax/)
  assert.equal(Model.parseDaemonPolicyReload("not json"), null)
  assert.equal(Model.parseDaemonPolicyReload(JSON.stringify({})), null)

  // extractDaemonRpcError preserves lease_revert rollback.error and top-level error.
  assert.equal(
    Model.extractDaemonRpcError({ ok: false, rollback: { succeeded: false, error: "<i>EACCES sysfs</i>" } }, ""),
    "\u2039i\u203AEACCES sysfs\u2039/i\u203A"
  )
  assert.equal(
    Model.extractDaemonRpcError({ ok: false, error: "lease not found" }, "fallback"),
    "lease not found"
  )
  assert.equal(
    Model.extractDaemonRpcError(null, "daemon rpc timeout"),
    "daemon rpc timeout"
  )
})

test("parseDaemonEvent classifies subscribe ack, error, sample, leases, wake burst, and ignores unknown events", () => {
  const ack = Model.parseDaemonEvent(JSON.stringify({ cmd: "subscribe", ok: true }))
  assert.ok(ack)
  assert.equal(ack.kind, "subscribe_ack")
  assert.equal(ack.ok, true)

  const subErr = Model.parseDaemonEvent(JSON.stringify({
    cmd: "subscribe",
    ok: false,
    error: "<b>denied</b>"
  }))
  assert.ok(subErr)
  assert.equal(subErr.kind, "error")
  assert.equal(subErr.ok, false)
  assert.equal(subErr.error.includes("<"), false)

  const err = Model.parseDaemonEvent(JSON.stringify({
    cmd: "ring",
    ok: false,
    error: "<script>boom</script>"
  }))
  assert.ok(err)
  assert.equal(err.kind, "error")
  assert.equal(err.error.includes("<"), false)

  const sampleEv = Model.parseDaemonEvent(JSON.stringify({
    event_type: "sample",
    seq: 10,
    monotonic_ns: 500000000000,
    sample: { sample_index: 10, pkg_temp_mc: 65000, battery_power_uw: 15000000, dgpu_status: "suspended" }
  }))
  assert.ok(sampleEv)
  assert.equal(sampleEv.kind, "event")
  assert.equal(sampleEv.eventType, "sample")
  assert.equal(sampleEv.sample.pkgTempMc, 65000)

  const leaseCreated = Model.parseDaemonEvent(JSON.stringify({
    event_type: "lease_created",
    seq: 11,
    monotonic_ns: 501000000000,
    lease: { id: 7, knob: "preset", applied: "performance", owner: "manual", expires_at_ns: 900000000000 }
  }))
  assert.ok(leaseCreated)
  assert.equal(leaseCreated.kind, "event")
  assert.equal(leaseCreated.eventType, "lease_created")
  assert.equal(leaseCreated.lease.id, 7)

  const leaseExpired = Model.parseDaemonEvent(JSON.stringify({
    event_type: "lease_expired",
    seq: 12,
    monotonic_ns: 900000000000,
    rollback: { id: 7, knob: "preset", restored_to: "balanced", succeeded: true, reason: "expired" }
  }))
  assert.ok(leaseExpired)
  assert.equal(leaseExpired.kind, "event")
  assert.equal(leaseExpired.eventType, "lease_expired")
  assert.equal(leaseExpired.rollback.succeeded, true)

  const wakeBurst = Model.parseDaemonEvent(JSON.stringify({
    event_type: "dgpu_wake_burst",
    seq: 13,
    monotonic_ns: 910000000000,
    wake_burst: { sample_index: 13, monotonic_ns: 910000000000, delta_active_ms: 1500, clients: ["<img src=x>chrome"] }
  }))
  assert.ok(wakeBurst)
  assert.equal(wakeBurst.kind, "event")
  assert.equal(wakeBurst.eventType, "dgpu_wake_burst")
  assert.equal(wakeBurst.wakeBurst.deltaActiveMs, 1500)
  assert.equal(wakeBurst.wakeBurst.clients[0].includes("<"), false)

  const unknown = Model.parseDaemonEvent(JSON.stringify({
    event_type: "unknown_future_event",
    seq: 14
  }))
  assert.equal(unknown.kind, "ignored")
  assert.equal(Model.parseDaemonEvent("not json"), null)
})

test("leaseRemainingMs anchors monotonic clock with wall-clock elapsed delta and clamps at 0", () => {
  const refMonoNs = 1_000_000_000_000
  const refWallMs = 1_700_000_000_000
  const lease = {
    id: 1,
    knob: "preset",
    createdAtNs: refMonoNs - 30_000 * 1_000_000,
    expiresAtNs: refMonoNs + 60_000 * 1_000_000
  }

  assert.equal(Model.leaseRemainingMs(lease, refMonoNs, refWallMs, refWallMs), 60_000)
  assert.equal(Model.leaseRemainingMs(lease, refMonoNs, refWallMs, refWallMs + 15_000), 45_000)
  assert.equal(Model.leaseRemainingMs(lease, refMonoNs, refWallMs, refWallMs + 90_000), 0)
  // Backward wall-clock jump must not inflate remaining time beyond monotonic anchor.
  assert.equal(Model.leaseRemainingMs(lease, refMonoNs, refWallMs, refWallMs - 10_000), 60_000)
  // Missing monotonic anchor falls back cleanly to (expiresAtNs - createdAtNs).
  assert.equal(Model.leaseRemainingMs(lease, 0, refWallMs, refWallMs), 90_000)
  // Condition-held lease without expiry returns null (not 0 / "1s").
  assert.equal(
    Model.leaseRemainingMs({ id: 9, knob: "conservation_mode", conditionHeld: true, expiresAtNs: null }, refMonoNs, refWallMs, refWallMs),
    null
  )
  assert.equal(
    Model.leaseRemainingMs({ id: 9, knob: "conservation_mode", conditionHeld: true, expiresAtNs: 0 }, refMonoNs, refWallMs, refWallMs),
    null
  )
  assert.equal(Model.leaseRemainingMs(null, refMonoNs, refWallMs, refWallMs), 0)
})

test("durationParts formats sub-minute, minute, hour, and hour+minute buckets cleanly", () => {
  const sec = Model.durationParts(45_000)
  assert.equal(sec.hours, 0)
  assert.equal(sec.minutes, 0)
  assert.equal(sec.seconds, 45)

  const mins = Model.durationParts(15 * 60_000)
  assert.equal(mins.hours, 0)
  assert.equal(mins.minutes, 15)
  assert.equal(mins.seconds, 0)

  const exactHrs = Model.durationParts(2 * 3_600_000)
  assert.equal(exactHrs.hours, 2)
  assert.equal(exactHrs.minutes, 0)
  assert.equal(exactHrs.seconds, 0)

  const hrsMins = Model.durationParts(90 * 60_000)
  assert.equal(hrsMins.hours, 1)
  assert.equal(hrsMins.minutes, 30)
  assert.equal(hrsMins.seconds, 0)

  const clamped = Model.durationParts(-5000)
  assert.equal(clamped.hours, 0)
  assert.equal(clamped.minutes, 0)
  assert.equal(clamped.seconds, 0)
})

test("barMetricData computes pill data for off, temp, watts, and lease modes", () => {
  const doctor = {
    pkgTempMc: 64200,
    batPowerUw: 18400000,
    usbPdPowerUw: 45000000,
    discharging: true,
    acOnline: false
  }
  const refMonoNs = 1_000_000_000_000
  const refWallMs = 1_700_000_000_000
  const leases = [
    { id: 1, knob: "preset", expiresAtNs: refMonoNs + 900_000 * 1_000_000 },
    { id: 2, knob: "conservation_mode", expiresAtNs: refMonoNs + 300_000 * 1_000_000 }
  ]

  const offRes = Model.barMetricData("off", doctor, leases, refMonoNs, refWallMs, refWallMs)
  assert.equal(offRes.kind, "off")
  assert.equal(offRes.value, null)

  const tempRes = Model.barMetricData("temp", doctor, leases, refMonoNs, refWallMs, refWallMs)
  assert.equal(tempRes.kind, "temp")
  assert.equal(tempRes.value, 64)

  const wattsRes = Model.barMetricData("watts", doctor, leases, refMonoNs, refWallMs, refWallMs)
  assert.equal(wattsRes.kind, "watts")
  assert.equal(wattsRes.value, 18.4)

  // Falls back to USB-PD power when battery power is 0/null.
  const usbWatts = Model.barMetricData("watts", { batPowerUw: 0, usbPdPowerUw: 45000000 }, leases, refMonoNs, refWallMs, refWallMs)
  assert.equal(usbWatts.kind, "watts")
  assert.equal(usbWatts.value, 45)

  const leaseRes = Model.barMetricData("lease", doctor, leases, refMonoNs, refWallMs, refWallMs)
  assert.equal(leaseRes.kind, "lease")
  assert.equal(leaseRes.remainingMs, 300_000)

  // One locally-expired (0ms) lease or condition-held lease must NOT hide remaining active leases.
  const mixedLeases = [
    { id: 10, knob: "preset", expiresAtNs: refMonoNs - 5_000 * 1_000_000 },
    { id: 11, knob: "conservation_mode", conditionHeld: true, expiresAtNs: null },
    { id: 12, knob: "kbd_backlight", expiresAtNs: refMonoNs + 420_000 * 1_000_000 }
  ]
  const mixedRes = Model.barMetricData("lease", doctor, mixedLeases, refMonoNs, refWallMs, refWallMs)
  assert.equal(mixedRes.kind, "lease")
  assert.equal(mixedRes.visible, true)
  assert.equal(mixedRes.remainingMs, 420_000)

  const allExpiredRes = Model.barMetricData(
    "lease",
    doctor,
    [{ id: 10, knob: "preset", expiresAtNs: refMonoNs - 1_000 * 1_000_000 }],
    refMonoNs,
    refWallMs,
    refWallMs
  )
  assert.equal(allExpiredRes.visible, false)
  assert.equal(allExpiredRes.remainingMs, null)

  const noLeaseRes = Model.barMetricData("lease", doctor, [], refMonoNs, refWallMs, refWallMs)
  assert.equal(noLeaseRes.kind, "lease")
  assert.equal(noLeaseRes.remainingMs, null)
})

// ---------------------------------------------------------------------------
// 8. Scenes & CLI / Daemon RPC allowlisted command builders
// ---------------------------------------------------------------------------

test("parseProfileList marks built-ins with display/audio as permanent-only, allows TTL for sysfs-only custom scenes, and sanitizes", () => {
  const parsed = Model.parseProfileList(JSON.stringify({
    schema_version: 2,
    config_path: "/home/user/.config/prana/profiles.json",
    config_loaded: true,
    scenes: [
      {
        source: "builtin",
        overrides_builtin: false,
        spec: { name: "travel", description: "<b>Battery endurance on the go</b>", preset: "quiet", display_hz: 60, vrr: 0, brightness_pct: 40, kbd_level: 0 }
      },
      {
        source: "builtin",
        overrides_builtin: false,
        spec: { name: "docked", description: "Desk AC workflow", preset: "balanced", display_hz: 120, vrr: 1, conservation: true }
      },
      {
        source: "builtin",
        overrides_builtin: false,
        spec: { name: "studio", description: "Creative and music listening", preset: "balanced", display_hz: 120, vrr: 0, audio_mode: "music" }
      },
      {
        source: "builtin",
        overrides_builtin: false,
        spec: { name: "gaming", description: "Maximum responsiveness", preset: "performance", display_hz: 165, vrr: 2, audio_mode: "dynamic" }
      },
      {
        source: "config",
        overrides_builtin: false,
        spec: { name: "silent-compile", description: "<img src=x>Sysfs-only compile", preset: "quiet", conservation: true, kbd_level: 0 }
      },
      { source: "config", spec: { name: "evil;id", description: "bad", preset: "quiet" } },
      { source: "config", spec: { name: "../escape", description: "bad", preset: "quiet" } }
    ]
  }))
  assert.ok(parsed)
  assert.equal(parsed.configLoaded, true)
  assert.equal(parsed.scenes.length, 5)

  for (const builtinName of ["travel", "docked", "studio", "gaming"]) {
    const item = parsed.scenes.find((p) => p.name === builtinName)
    assert.ok(item, `expected built-in scene '${builtinName}'`)
    assert.equal(item.supportsTtl, false, `scene '${builtinName}' must have supportsTtl: false`)
  }

  const travel = parsed.scenes.find((p) => p.name === "travel")
  assert.equal(travel.description.includes("<"), false)

  const custom = parsed.scenes.find((p) => p.name === "silent-compile")
  assert.ok(custom)
  assert.equal(custom.source, "config")
  assert.equal(custom.isSysfsOnly, true)
  assert.equal(custom.supportsTtl, true)
  assert.equal(custom.description.includes("<"), false)

  assert.equal(Model.parseProfileList(JSON.stringify({ schema_version: 1, scenes: [] })), null)
})

test("parseProfileApplyResult handles success ApplyReport, failed rollback ApplyReport, and ErrorEnvelope", () => {
  const okReport = Model.parseProfileApplyResult(JSON.stringify({
    succeeded: true,
    name: "travel",
    lease_mode: true,
    lease_ids: [1, 2],
    rolled_back: false
  }), 0)
  assert.ok(okReport)
  assert.equal(okReport.ok, true)
  assert.equal(okReport.name, "travel")
  assert.equal(okReport.leaseMode, true)
  assert.deepEqual(Array.from(okReport.leaseIds), [1, 2])
  assert.equal(okReport.rolledBack, false)

  const rollbackReport = Model.parseProfileApplyResult(JSON.stringify({
    succeeded: false,
    name: "gaming",
    rolled_back: true,
    rollback_succeeded: true,
    error: "<script>display mode rejected</script>",
    rollback_error: ""
  }), 1)
  assert.ok(rollbackReport)
  assert.equal(rollbackReport.ok, false)
  assert.equal(rollbackReport.rolledBack, true)
  assert.equal(rollbackReport.rollbackSucceeded, true)
  assert.equal(rollbackReport.code, "APPLY_FAILED")
  assert.equal(rollbackReport.message.includes("<"), false)

  const envelope = Model.parseProfileApplyResult(JSON.stringify({
    schema_version: 2,
    ok: false,
    command: "profile apply",
    error: {
      code: "NOT_FOUND",
      message: "<b>Unknown scene</b>",
      detail: "missing.json"
    }
  }), 2)
  assert.ok(envelope)
  assert.equal(envelope.ok, false)
  assert.equal(envelope.code, "NOT_FOUND")
  assert.equal(envelope.message.includes("<"), false)
  assert.equal(envelope.rolledBack, false)
})

test("CLI command builders enforce strict allowlists, bounds, and reject injection", () => {
  // Existing v0.2 builders
  assert.deepEqual(Array.from(Model.buildToggleCommand("prana", "conservation", true)), ["prana", "ctl", "conservation", "on", "--json"])
  assert.deepEqual(Array.from(Model.buildToggleCommand("prana", "fn-lock", false)), ["prana", "ctl", "fn-lock", "off", "--json"])
  assert.equal(Model.buildToggleCommand("prana", "fan-mode", true), null)
  assert.deepEqual(Array.from(Model.buildProfileCommand("prana", "balanced")), ["prana", "ctl", "profile", "balanced", "--json"])
  assert.equal(Model.buildProfileCommand("prana", "turbo;id"), null)
  assert.deepEqual(Array.from(Model.buildPresetCommand("prana", "quiet")), ["prana", "ctl", "preset", "quiet", "--json"])
  assert.deepEqual(Array.from(Model.buildPresetCommand("prana", "performance")), ["prana", "ctl", "preset", "performance", "--json"])
  assert.equal(Model.buildPresetCommand("prana", "turbo;id"), null)
  assert.deepEqual(Array.from(Model.buildAudioModeCommand("prana", "music")), ["prana", "audio", "set", "music", "--json"])
  assert.deepEqual(Array.from(Model.buildAudioModeCommand("prana", "dynamic")), ["prana", "audio", "set", "dynamic", "--json"])
  assert.equal(Model.buildAudioModeCommand("prana", "legacy"), null)
  assert.equal(Model.buildAudioModeCommand("prana", "music;id"), null)
  assert.deepEqual(Array.from(Model.buildKbdCommand("prana", 2, 2)), ["prana", "ctl", "kbd", "2", "--json"])
  assert.equal(Model.buildKbdCommand("prana", 3, 2), null)
  assert.equal(Model.buildKbdCommand("prana", -1, 2), null)

  // Charge threshold command builder & canonical knob mapping ("start"/"charge-start-threshold" 0..99, "end"/"charge-end-threshold" 1..100)
  assert.equal(Model.canonicalChargeThresholdKnob("start"), "charge_control_start_threshold")
  assert.equal(Model.canonicalChargeThresholdKnob("charge-start-threshold"), "charge_control_start_threshold")
  assert.equal(Model.canonicalChargeThresholdKnob("end"), "charge_control_end_threshold")
  assert.equal(Model.canonicalChargeThresholdKnob("charge-end-threshold"), "charge_control_end_threshold")
  assert.equal(Model.canonicalChargeThresholdKnob("invalid"), null)

  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "start", 0)),
    ["prana", "ctl", "charge-start-threshold", "0", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "charge-start-threshold", 40)),
    ["prana", "ctl", "charge-start-threshold", "40", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "start", 99)),
    ["prana", "ctl", "charge-start-threshold", "99", "--json"]
  )
  assert.equal(Model.buildChargeThresholdCommand("prana", "start", -1), null)
  assert.equal(Model.buildChargeThresholdCommand("prana", "start", 100), null)
  assert.equal(Model.buildChargeThresholdCommand("prana", "start", 40.5), null)

  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "end", 1)),
    ["prana", "ctl", "charge-end-threshold", "1", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "charge-end-threshold", 80)),
    ["prana", "ctl", "charge-end-threshold", "80", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildChargeThresholdCommand("prana", "end", 100)),
    ["prana", "ctl", "charge-end-threshold", "100", "--json"]
  )
  assert.equal(Model.buildChargeThresholdCommand("prana", "end", 0), null)
  assert.equal(Model.buildChargeThresholdCommand("prana", "end", 101), null)
  assert.equal(Model.buildChargeThresholdCommand("prana", "invalid", 50), null)

  // Profile list & apply command builders
  assert.deepEqual(
    Array.from(Model.buildProfileListCommand("prana")),
    ["prana", "profile", "list", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildProfileApplyCommand("prana", "travel")),
    ["prana", "profile", "apply", "travel", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildProfileApplyCommand("prana", "silent-compile", 1000)),
    ["prana", "profile", "apply", "silent-compile", "--ttl-ms", "1000", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildProfileApplyCommand("prana", "silent-compile", 86400000)),
    ["prana", "profile", "apply", "silent-compile", "--ttl-ms", "86400000", "--json"]
  )
  assert.deepEqual(
    Array.from(Model.buildProfileApplyCommand("prana", "silent-compile", 0)),
    ["prana", "profile", "apply", "silent-compile", "--json"]
  )
  // Out-of-bounds TTL must never emit --ttl-ms (either rejected as null or omitted).
  for (const badTtl of [999, 86400001, -1000]) {
    const cmd = Model.buildProfileApplyCommand("prana", "silent-compile", badTtl)
    assert.equal(cmd === null || !cmd.includes("--ttl-ms"), true)
  }

  // Rejects scene name injection & traversal.
  assert.equal(Model.buildProfileApplyCommand("prana", "travel;id"), null)
  assert.equal(Model.buildProfileApplyCommand("prana", "../evil"), null)
  assert.equal(Model.buildProfileApplyCommand("prana", ".."), null)
  assert.equal(Model.buildProfileApplyCommand("prana", ""), null)
})

test("daemon RPC builders emit valid single-line NDJSON and enforce strict allowlists", () => {
  const sub = assertValidNdjsonLine(Model.buildDaemonSubscribeRpc(["sample", "lease_created", "evil_event", "sample"]))
  assert.equal(sub.cmd, "subscribe")
  assert.deepEqual(sub.filters, ["sample", "lease_created"])

  const ring = assertValidNdjsonLine(Model.buildDaemonRingRpc(999))
  assert.equal(ring.cmd, "ring")
  assert.equal(ring.limit, Model.MAX_RING_SAMPLES)
  const ringLow = assertValidNdjsonLine(Model.buildDaemonRingRpc(0))
  assert.equal(ringLow.limit, 1)

  const create = assertValidNdjsonLine(Model.buildDaemonLeaseCreateRpc("preset", "performance", 900000))
  assert.equal(create.cmd, "lease_create")
  assert.equal(create.knob, "preset")
  assert.equal(create.value, "performance")
  assert.equal(create.ttl_ms, 900000)

  const extend = assertValidNdjsonLine(Model.buildDaemonLeaseExtendRpc(7, 900000))
  assert.equal(extend.cmd, "lease_extend")
  assert.equal(extend.id, 7)
  assert.equal(extend.ttl_ms, 900000)

  const revert = assertValidNdjsonLine(Model.buildDaemonLeaseRevertRpc(7))
  assert.equal(revert.cmd, "lease_revert")
  assert.equal(revert.id, 7)

  const commit = assertValidNdjsonLine(Model.buildDaemonLeaseCommitRpc(7))
  assert.equal(commit.cmd, "lease_commit")
  assert.equal(commit.id, 7)

  const polStatus = assertValidNdjsonLine(Model.buildDaemonPolicyStatusRpc())
  assert.equal(polStatus.cmd, "policy_status")

  const polReload = assertValidNdjsonLine(Model.buildDaemonPolicyReloadRpc())
  assert.equal(polReload.cmd, "policy_reload")

  // Strict allowlist & bounds rejections
  assert.equal(Model.buildDaemonLeaseCreateRpc("evil;knob", "on", 60000), null)
  assert.equal(Model.buildDaemonLeaseCreateRpc("preset", "turbo;id", 60000), null)
  assert.equal(Model.buildDaemonLeaseCreateRpc("preset", "", 60000), null)
  assert.equal(Model.buildDaemonLeaseCreateRpc("preset", "quiet", 0), null)
  assert.equal(Model.buildDaemonLeaseCreateRpc("preset", "quiet", 86400001), null)
  assert.equal(Model.buildDaemonLeaseExtendRpc(0, 60000), null)
  assert.equal(Model.buildDaemonLeaseExtendRpc(7, 0), null)
  assert.equal(Model.buildDaemonLeaseExtendRpc(7, 86400001), null)
  assert.equal(Model.buildDaemonLeaseRevertRpc(-1), null)
  assert.equal(Model.buildDaemonLeaseRevertRpc(1.5), null)
  assert.equal(Model.buildDaemonLeaseCommitRpc(0), null)
})

// ---------------------------------------------------------------------------
// 9. Preview snapshots for all 7 modes
// ---------------------------------------------------------------------------

test("previewSnapshot returns well-formed snapshots for all 7 modes plus fallback", () => {
  const allModes = [
    "healthy",
    "dgpu-battery",
    "alert",
    "daemon-rich",
    "desktop-igpu",
    "loading",
    "error",
    "unknown-fallback"
  ]

  for (const mode of allModes) {
    const snap = Model.previewSnapshot(mode)
    assert.ok(snap && typeof snap === "object", `previewSnapshot('${mode}') must return an object`)
  }

  const healthy = Model.previewSnapshot("healthy")
  assert.ok(healthy.doctor)
  assert.ok(healthy.gpu)
  assert.equal(healthy.initialLoading, false)
  assert.equal(healthy.errorKey, "")

  const dgpuSnap = Model.previewSnapshot("dgpu-battery")
  assert.equal(
    Model.isUrgentState(dgpuSnap.gpu.dgpuStatus, dgpuSnap.doctor.discharging, dgpuSnap.doctor.failCount, false, dgpuSnap.doctor.pkgTempMc),
    true
  )

  const alertSnap = Model.previewSnapshot("alert")
  assert.equal(
    Model.barIconGlyph(alertSnap.gpu.dgpuStatus, alertSnap.doctor.failCount, false),
    Model.ICON_ALERT
  )

  const daemonRich = Model.previewSnapshot("daemon-rich")
  assert.ok(daemonRich.doctor)
  assert.equal(daemonRich.daemonConnected, true)
  assert.ok(Array.isArray(daemonRich.ringSamples) && daemonRich.ringSamples.length > 0)
  assert.ok(Array.isArray(daemonRich.leases) && daemonRich.leases.length > 0)
  assert.ok(Array.isArray(daemonRich.scenes) && daemonRich.scenes.length > 0)
  assert.ok(daemonRich.policyStatus && daemonRich.policyStatus.loaded === true)

  const desktopIgpu = Model.previewSnapshot("desktop-igpu")
  assert.ok(desktopIgpu.doctor)
  assert.equal(desktopIgpu.doctor.batteryCount, 0)
  assert.equal(desktopIgpu.doctor.dgpuPresent, false)
  assert.equal(desktopIgpu.ctl.conservation, null)
  assert.ok(desktopIgpu.doctor.fan1Rpm > 0)
  assert.equal(desktopIgpu.doctor.fan2Rpm, null)

  const loadingSnap = Model.previewSnapshot("loading")
  assert.equal(loadingSnap.initialLoading, true)
  assert.equal(loadingSnap.doctor, null)

  const errorSnap = Model.previewSnapshot("error")
  assert.equal(errorSnap.initialLoading, false)
  assert.equal(errorSnap.errorKey, "error.binaryMissing")
})

// ---------------------------------------------------------------------------
// 10. ShellIpc JSON snapshot (v2 legacy + v0.3.0 fields)
// ---------------------------------------------------------------------------

test("buildIpcStateJson emits both legacy v2 fields and new v0.3.0 fields", () => {
  const snap = Model.previewSnapshot("dgpu-battery")
  const raw = Model.buildIpcStateJson(
    snap.doctor,
    snap.ctl,
    snap.audio,
    snap.gpu,
    false,
    false,
    { daemonConnected: true, activeLeaseCount: 2 }
  )
  const parsed = JSON.parse(raw)

  // Legacy v2 fields
  assert.equal(parsed.schema_version, 2)
  assert.equal(parsed.ok, true)
  assert.equal(parsed.legacy_fallback, false)
  assert.equal(parsed.thermald_clamp, true)
  assert.equal(parsed.ppd_drift, true)
  assert.equal(parsed.charge_type, "Fast")
  assert.equal(parsed.dgpu_client_count, 2)
  assert.equal(typeof parsed.summary, "object")

  // New v0.3.0 fields
  assert.equal(parsed.severity, "urgent")
  assert.equal(parsed.daemon_connected, true)
  assert.equal(parsed.active_lease_count, 2)
  assert.equal(parsed.usb_pd_underpowered, false)
  assert.equal(parsed.dgpu_present, true)
  assert.equal(parsed.battery_count, 1)
})

// ---------------------------------------------------------------------------
// 11. PR #6 Review Regressions (un-latching, TTL buckets, profile cycling, templates)
// ---------------------------------------------------------------------------

test("mergeSampleIntoState clears latched null/false fields when watch sample emits them explicitly", () => {
  const initial = Model.previewSnapshot("daemon-rich")
  initial.doctor.usbPdUnderpowered = true
  initial.doctor.usbPdPowerUw = 27_000_000
  initial.doctor.usbPdNegotiatedMaxUw = 27_000_000
  initial.doctor.fan1Rpm = 3100
  initial.doctor.fan2Rpm = 3000
  initial.ctl.activePreset = "performance"
  initial.gpu.observabilityGap = "400 root PIDs unreadable"

  const clearedSample = Model.parseWatchSample({
    sample_index: 50,
    monotonic_ns: 2_000_000_000_000,
    ac_online: true,
    battery_status: "Not charging",
    battery_pct: 80,
    battery_power_uw: 0,
    pkg_temp_mc: 46000,
    platform_profile: "balanced",
    cpu_epp: "balance_performance",
    active_preset: null,
    fan1_rpm: null,
    fan2_rpm: null,
    dgpu_status: "suspended",
    dgpu_clients: [],
    dgpu_unreadable_pids: 0,
    dgpu_observability_gap: null,
    usb_pd_power_uw: null,
    usb_pd_negotiated_max_uw: null,
    usb_pd_underpowered: false,
    alerts: []
  })
  assert.ok(clearedSample)
  assert.equal(clearedSample.usbPdUnderpowered, false)

  const merged = Model.mergeSampleIntoState(initial, clearedSample)
  assert.equal(merged.doctor.usbPdUnderpowered, false)
  assert.equal(merged.doctor.usbPdPowerUw, null)
  assert.equal(merged.doctor.usbPdNegotiatedMaxUw, null)
  assert.equal(merged.doctor.fan1Rpm, null)
  assert.equal(merged.doctor.fan2Rpm, null)
  assert.equal(merged.ctl.activePreset, "")
  assert.equal(merged.gpu.observabilityGap, "")
  assert.equal(merged.gpu.unreadablePids, 0)
  // Static metadata from status.Report must remain preserved.
  assert.equal(merged.doctor.effectivePl1Uw, initial.doctor.effectivePl1Uw)
  assert.equal(merged.ctl.writable.conservation_mode, true)
})

test("buildTtlBuckets, nextProfileChoice, formatTemplate, and parseAudioStatus backend_label work cleanly", () => {
  // buildTtlBuckets always starts with 0 (Perm), has 4 sorted unique items, and includes clamped default.
  assert.deepEqual(Array.from(Model.buildTtlBuckets(30)), [0, 15, 30, 60])
  assert.deepEqual(Array.from(Model.buildTtlBuckets(45)), [0, 15, 45, 60])
  assert.deepEqual(Array.from(Model.buildTtlBuckets(10)), [0, 10, 30, 60])
  assert.deepEqual(Array.from(Model.buildTtlBuckets(120)), [0, 15, 60, 120])
  assert.deepEqual(Array.from(Model.buildTtlBuckets(999)), [0, 15, 60, 240])

  // nextProfileChoice cycles cleanly on profile-only hosts.
  const choices = ["low-power", "balanced", "performance"]
  assert.equal(Model.nextProfileChoice("low-power", choices), "balanced")
  assert.equal(Model.nextProfileChoice("balanced", choices), "performance")
  assert.equal(Model.nextProfileChoice("performance", choices), "low-power")
  assert.equal(Model.nextProfileChoice("unknown", choices), "low-power")
  assert.equal(Model.nextProfileChoice("balanced", []), "")

  // formatTemplate substitutes in a single pass so %2 inside untrusted %1 is never expanded.
  assert.equal(
    Model.formatTemplate("%1 (PID %2)", ["evil-%2-proc", "4242"]),
    "evil-%2-proc (PID 4242)"
  )

  // parseAudioStatus prefers backend_label and falls back to audio_backend.
  const withLabel = Model.parseAudioStatus(JSON.stringify({
    active_mode: "music",
    available_modes: ["music", "dynamic"],
    backend_label: "<b>Dolby TAS2781</b>",
    audio_backend: "lenovo_yoga_dolby",
    ready: true
  }))
  assert.ok(withLabel)
  assert.equal(withLabel.backend.includes("<"), false)
  assert.match(withLabel.backend, /Dolby TAS2781/)

  const fallbackBackend = Model.parseAudioStatus(JSON.stringify({
    active_mode: "music",
    available_modes: ["music"],
    audio_backend: "generic_pipewire",
    ready: true
  }))
  assert.ok(fallbackBackend)
  assert.equal(fallbackBackend.backend, "generic_pipewire")
})
