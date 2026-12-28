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

test("sanitizePlainText neutralizes markup-shaped input and control chars", () => {
  const evil = "<img src=\"https://example.invalid/tracker\">\n\t<b>bold</b>"
  const safe = Model.sanitizePlainText(evil, 120)
  assert.equal(safe.includes("<"), false)
  assert.equal(safe.includes(">"), false)
  assert.equal(safe.includes("\n"), false)
  assert.equal(safe.includes("\t"), false)
  assert.match(safe, /img src=/)
})

test("sanitizePlainText bounds length with ellipsis", () => {
  const longText = "a".repeat(200)
  const out = Model.sanitizePlainText(longText, 32)
  assert.equal(out.length, 32)
  assert.equal(out.endsWith("\u2026"), true)
})

test("parseDoctor parses live-shaped report, filters warn/fail, and neutralizes markup", () => {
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
})

test("parseDoctor caps findings at MAX_FINDINGS and rejects incomplete payloads", () => {
  const manyFindings = Array.from({ length: 12 }, (_, i) => ({
    severity: i % 2 === 0 ? "warn" : "fail",
    category: "gpu",
    title: `Finding ${i}`,
    detail: "detail"
  }))
  const parsed = Model.parseDoctor(JSON.stringify({
    summary: { ok: 1, warn: 6, fail: 6, needs_root: 0 },
    dmi: { product_name: "83DN" },
    power: {},
    gpu: {},
    findings: manyFindings
  }))
  assert.ok(parsed)
  assert.equal(parsed.findings.length, Model.MAX_FINDINGS)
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
  assert.equal(parsed.overflowCount, 4)
  assert.equal(parsed.clients[0].comm.includes("<"), false)
  assert.equal(parsed.clients[0].comm.includes(">"), false)
})

test("parseCtlStatus extracts writability map, presets, and allowlisted profile choices", () => {
  const parsed = Model.parseCtlStatus(JSON.stringify({
    is_target_model: true,
    conservation_mode: true,
    camera_power: false,
    fn_lock: true,
    usb_charging: false,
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

test("safeJsonParse rejects oversized, non-object, or malformed JSON", () => {
  assert.equal(Model.safeJsonParse(""), null)
  assert.equal(Model.safeJsonParse("not json"), null)
  assert.equal(Model.safeJsonParse("[]"), null)
  assert.equal(Model.safeJsonParse("42"), null)
  assert.equal(Model.safeJsonParse("null"), null)
  assert.equal(Model.safeJsonParse("x".repeat(Model.MAX_JSON_BYTES + 1)), null)
})

test("barIconGlyph and isUrgentState classify states cleanly", () => {
  assert.equal(Model.barIconGlyph("suspended", 0, false), Model.ICON_LAPTOP)
  assert.equal(Model.barIconGlyph("active", 0, false), Model.ICON_DGPU)
  assert.equal(Model.barIconGlyph("suspended", 1, false), Model.ICON_ALERT)
  assert.equal(Model.barIconGlyph("suspended", 0, true), Model.ICON_ALERT)

  assert.equal(Model.isUrgentState("suspended", true, 0, false), false)
  assert.equal(Model.isUrgentState("active", false, 0, false), false)
  assert.equal(Model.isUrgentState("active", true, 0, false), true)
  assert.equal(Model.isUrgentState("suspended", false, 1, false), true)
  assert.equal(Model.isUrgentState("suspended", false, 0, true), true)
})

test("clampRefreshSeconds enforces disabled or 10..3600s bounds", () => {
  assert.equal(Model.clampRefreshSeconds(0), 0)
  assert.equal(Model.clampRefreshSeconds(-5), 0)
  assert.equal(Model.clampRefreshSeconds("invalid"), 0)
  assert.equal(Model.clampRefreshSeconds(3), 10)
  assert.equal(Model.clampRefreshSeconds("30"), 30)
  assert.equal(Model.clampRefreshSeconds(99999), 3600)
})

test("nextKbdLevel cycles within bounds and handles zero max brightness", () => {
  assert.equal(Model.nextKbdLevel(0, 2), 1)
  assert.equal(Model.nextKbdLevel(1, 2), 2)
  assert.equal(Model.nextKbdLevel(2, 2), 0)
  assert.equal(Model.nextKbdLevel(0, 0), 0)
  assert.equal(Model.nextKbdLevel(-1, 2), 1)
})

test("command builders enforce strict allowlists and reject injection", () => {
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
  assert.equal(Model.resolveBinary(""), "prana")
  assert.equal(Model.resolveBinary("prana; id"), "prana")
  assert.equal(Model.resolveBinary("--version"), "prana")
  assert.equal(Model.resolveBinary("../prana"), "prana")
  assert.equal(Model.resolveBinary("/usr/local/../bin/prana"), "prana")
  assert.equal(Model.resolveBinary("/home/grovr/.local/bin/prana"), "/home/grovr/.local/bin/prana")
})

test("previewSnapshot returns well-formed snapshots for every preview mode", () => {
  for (const mode of ["healthy", "dgpu-battery", "alert", "unknown-fallback"]) {
    const snap = Model.previewSnapshot(mode)
    assert.ok(snap.doctor)
    assert.ok(snap.gpu)
    assert.equal(typeof snap.doctor.model, "string")
    assert.equal(Array.isArray(snap.gpu.clients), true)
  }
  const dgpuSnap = Model.previewSnapshot("dgpu-battery")
  assert.equal(
    Model.isUrgentState(dgpuSnap.gpu.dgpuStatus, dgpuSnap.doctor.discharging, dgpuSnap.doctor.failCount, false),
    true
  )
  const alertSnap = Model.previewSnapshot("alert")
  assert.equal(
    Model.barIconGlyph(alertSnap.gpu.dgpuStatus, alertSnap.doctor.failCount, false),
    Model.ICON_ALERT
  )
})
