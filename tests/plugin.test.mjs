import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(__dirname, "..")

const VALID_BAR_SECTIONS = new Set([
  "left",
  "centerBegin",
  "center",
  "centerEnd",
  "tray",
  "right"
])

const KIND_TO_ENTRY_POINT = {
  "bar": "bar",
  "bar-widget": "barWidget",
  "menu": "menu",
  "overlay": "overlay",
  "panel": "panel",
  "service": "service"
}

function loadModel() {
  const code = fs.readFileSync(path.join(repoRoot, "Model.js"), "utf8")
  const sandbox = {}
  vm.runInNewContext(code, sandbox, { filename: "Model.js" })
  return sandbox
}

function walkFiles(dir, results = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === ".git") continue
    const full = path.join(dir, entry.name)
    results.push({ full, entry })
    if (entry.isDirectory()) {
      walkFiles(full, results)
    }
  }
  return results
}

test("manifest.json satisfies the Omarchy plugin validator contract", () => {
  const manifestPath = path.join(repoRoot, "manifest.json")
  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"))

  assert.equal(manifest.schemaVersion, 1)
  for (const field of ["id", "name", "version", "kinds", "entryPoints"]) {
    assert.ok(Object.hasOwn(manifest, field), `manifest missing required field '${field}'`)
  }

  assert.match(manifest.id, /^[A-Za-z0-9][A-Za-z0-9._-]*$/)
  assert.equal(manifest.id.includes(".."), false)
  assert.equal(manifest.id.startsWith("omarchy."), false)

  assert.equal(Array.isArray(manifest.kinds), true)
  assert.ok(manifest.kinds.length > 0)
  assert.equal(typeof manifest.entryPoints, "object")
  assert.notEqual(manifest.entryPoints, null)

  if (manifest.barWidget && Object.hasOwn(manifest.barWidget, "defaultSection")) {
    assert.equal(
      VALID_BAR_SECTIONS.has(manifest.barWidget.defaultSection),
      true,
      `invalid barWidget.defaultSection: ${manifest.barWidget.defaultSection}`
    )
  }

  for (const [key, ep] of Object.entries(manifest.entryPoints)) {
    assert.equal(typeof ep, "string", `entryPoints.${key} must be a string`)
    assert.ok(ep.length > 0, `entryPoints.${key} is empty`)
    assert.equal(ep.includes("\n"), false)
    assert.equal(ep.startsWith("/"), false, `entryPoints.${key} must be relative`)
    assert.equal(ep.includes(".."), false, `entryPoints.${key} must not contain '..'`)
    assert.equal(fs.statSync(path.join(repoRoot, ep)).isFile(), true, `missing entry point '${ep}'`)
  }

  for (const kind of manifest.kinds) {
    if (Object.hasOwn(KIND_TO_ENTRY_POINT, kind)) {
      const epKey = KIND_TO_ENTRY_POINT[kind]
      assert.ok(
        Object.hasOwn(manifest.entryPoints, epKey),
        `kind '${kind}' requires entryPoints.${epKey}`
      )
    }
  }
})

test("plugin folder contains no symlinks", () => {
  const symlinks = walkFiles(repoRoot)
    .filter(({ entry }) => entry.isSymbolicLink())
    .map(({ full }) => path.relative(repoRoot, full))
  assert.deepEqual(symlinks, [])
})

test("i18n catalogs are valid and match every key used by BarWidget.qml", () => {
  const i18nDir = path.join(repoRoot, "i18n")
  const enCatalog = JSON.parse(fs.readFileSync(path.join(i18nDir, "en.json"), "utf8"))
  const qml = fs.readFileSync(path.join(repoRoot, "BarWidget.qml"), "utf8")
  const Model = loadModel()

  const referencedKeys = new Set()

  // Static strings.t("...") and strings.tn("...", ...) calls.
  for (const match of qml.matchAll(/strings\.tn?\(\s*"([^"]+)"/g)) {
    referencedKeys.add(match[1])
  }
  // Ternary finding keys: strings.t(cond ? "finding.fail" : "finding.warn")
  for (const match of qml.matchAll(/"((?:finding|error)\.[A-Za-z0-9_.-]+)"/g)) {
    referencedKeys.add(match[1])
  }
  // Dynamic preset and audio mode labels from Model allowlists.
  for (const preset of Object.keys(Model.ALLOWED_PRESETS)) {
    referencedKeys.add(`preset.${preset}`)
  }
  for (const mode of Object.keys(Model.ALLOWED_AUDIO_MODES)) {
    referencedKeys.add(`audio.${mode}`)
  }

  for (const key of referencedKeys) {
    assert.ok(Object.hasOwn(enCatalog, key), `missing i18n/en.json key '${key}'`)
  }
  for (const key of Object.keys(enCatalog)) {
    assert.ok(referencedKeys.has(key), `unused i18n/en.json key '${key}'`)
  }

  // Validate every shipped locale file in i18n/.
  const localeFiles = fs.readdirSync(i18nDir).filter((f) => f.endsWith(".json"))
  assert.ok(localeFiles.includes("en.json"))

  for (const file of localeFiles) {
    const catalog = JSON.parse(fs.readFileSync(path.join(i18nDir, file), "utf8"))
    assert.equal(typeof catalog, "object")
    assert.equal(Array.isArray(catalog), false)
    for (const [key, val] of Object.entries(catalog)) {
      assert.ok(Object.hasOwn(enCatalog, key), `${file} has unknown key '${key}'`)
      const enIsPlural = typeof enCatalog[key] === "object"
      if (enIsPlural) {
        assert.equal(typeof val, "object", `${file}:${key} must be a plural object`)
        assert.equal(typeof val.other, "string", `${file}:${key} must include 'other'`)
        for (const [form, text] of Object.entries(val)) {
          assert.equal(typeof text, "string", `${file}:${key}.${form} must be a string`)
          assert.ok(text.trim().length > 0, `${file}:${key}.${form} must not be empty`)
        }
      } else {
        assert.equal(typeof val, "string", `${file}:${key} must be a string`)
        assert.ok(val.trim().length > 0, `${file}:${key} must not be empty`)
      }
    }
  }
})

test("QML enforces PlainText rendering, sanitized tooltips, and no shell execution", () => {
  const barWidget = fs.readFileSync(path.join(repoRoot, "BarWidget.qml"), "utf8")
  const plainText = fs.readFileSync(path.join(repoRoot, "PlainText.qml"), "utf8")

  // PlainText wrapper must force Text.PlainText.
  assert.match(plainText, /textFormat:\s*Text\.PlainText/)

  // BarWidget.qml must not instantiate raw AutoText `Text { ... }` elements.
  assert.equal(/\bText\s*\{/.test(barWidget), false, "use PlainText instead of raw Text in BarWidget.qml")

  // Every tooltipText binding must route through buildTooltip() or Model.sanitizePlainText().
  const tooltipBindings = [...barWidget.matchAll(/tooltipText:\s*([^\n]+)/g)]
  assert.ok(tooltipBindings.length > 0)
  for (const [, expr] of tooltipBindings) {
    assert.match(
      expr.trim(),
      /^(root\.buildTooltip\(\)|Model\.sanitizePlainText\()/,
      `unsanitized tooltipText sink: ${expr.trim()}`
    )
  }

  // Never execute shell strings via bar.run() or sh -c / bash -c.
  assert.equal(/\bbar\.run\s*\(/.test(barWidget), false, "do not shell-exec via bar.run()")
  assert.equal(/["'](?:ba)?sh["']\s*,\s*["']-c["']/.test(barWidget), false, "do not invoke shell -c")
})

test("parseStatus parses schema v2 payload, normalizes writable keys, and sanitizes markup", () => {
  const Model = loadModel()
  const rawIssues = Array.from({ length: 8 }, (_, i) => ({
    id: `ISSUE_${i}`,
    severity: i === 0 ? "fail" : "warn",
    category: "thermal",
    title: `<script>Issue ${i}</script>`,
    detail: "detail\nline",
    hint: "hint"
  }))
  const parsed = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    root: "/",
    model: "<img src=x>Yoga Pro 9 16IMH9",
    ac_online: false,
    battery_pct: 68,
    battery_status: "Discharging",
    battery_power_uw: 19200000,
    battery_health_pct_x10: 941,
    charge_type: "Fast",
    conservation_mode: true,
    pkg_temp_mc: 82500,
    effective_pl1_uw: 15000000,
    thermald_clamp: true,
    fan1_rpm: 3400,
    fan2_rpm: 3300,
    platform_profile: "balanced",
    cpu_epp: "balance_performance",
    active_preset: "balanced",
    ppd_profile: "performance",
    ppd_drift: true,
    dgpu_status: "active",
    dgpu_power_control: "auto",
    dgpu_client_count: 2,
    dgpu_unreadable_pids: 42,
    audio_mode: "music",
    audio_available_modes: ["music", "dynamic", "evil"],
    audio_quad_amp_ready: true,
    audio_restart_free: true,
    audio_ready: true,
    ctl_writable: {
      conservation: true,
      camera: false,
      fn_lock: true,
      usb_charging: false,
      profile: true,
      epp: true,
      kbd: true,
      charge_type: false
    },
    ctl_values: {
      camera: false,
      fn_lock: true,
      usb_charging: true,
      kbd_level: 1,
      kbd_max: 2
    },
    summary: { ok: 12, warn: 2, fail: 1, needs_root: 3 },
    issues: rawIssues
  }))

  assert.ok(parsed)
  assert.equal(parsed.schemaVersion, 2)
  assert.equal(parsed.doctor.model.includes("<"), false)
  assert.equal(parsed.doctor.discharging, true)
  assert.equal(parsed.doctor.chargeType, "Fast")
  assert.equal(parsed.doctor.pkgTempMc, 82500)
  assert.equal(parsed.doctor.effectivePl1Uw, 15000000)
  assert.equal(parsed.doctor.thermaldClamp, true)
  assert.equal(parsed.doctor.ppdProfile, "performance")
  assert.equal(parsed.doctor.ppdDrift, true)
  assert.equal(parsed.doctor.findings.length, Model.MAX_FINDINGS)
  assert.equal(parsed.doctor.findings[0].id, "ISSUE_0")
  assert.equal(parsed.doctor.findings[0].title.includes("<"), false)
  assert.equal(parsed.ctl.writable.conservation_mode, true)
  assert.equal(parsed.ctl.writable.camera_power, false)
  assert.equal(parsed.ctl.writable.platform_profile, true)
  assert.equal(parsed.ctl.writable.cpu_epp, true)
  assert.equal(parsed.ctl.writable.kbd_backlight, true)
  assert.equal(parsed.ctl.writable.charge_type, false)
  assert.equal(parsed.ctl.anyWritable, true)
  assert.equal(parsed.ctl.fnLock, true)
  assert.equal(parsed.ctl.kbdBrightness, 1)
  assert.deepEqual(Array.from(parsed.audio.availableModes), ["music", "dynamic"])
  assert.equal(parsed.audio.noSuspendInstalled, true)
  assert.equal(parsed.gpu.totalClients, 2)
  assert.equal(parsed.gpu.unreadablePids, 42)
  assert.equal(Model.parseStatus(JSON.stringify({ schema_version: 1, summary: {} })), null)
  assert.equal(Model.parseStatus(JSON.stringify({ schema_version: 2 })), null)
})

test("parseControlError extracts structured v2 error JSON and rejects non-errors", () => {
  const Model = loadModel()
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

test("buildIpcStateJson emits bounded sanitized JSON snapshot", () => {
  const Model = loadModel()
  const snap = Model.previewSnapshot("dgpu-battery")
  const raw = Model.buildIpcStateJson(snap.doctor, snap.ctl, snap.audio, snap.gpu, false, false)
  const parsed = JSON.parse(raw)
  assert.equal(parsed.schema_version, 2)
  assert.equal(parsed.ok, true)
  assert.equal(parsed.legacy_fallback, false)
  assert.equal(parsed.thermald_clamp, true)
  assert.equal(parsed.ppd_drift, true)
  assert.equal(parsed.charge_type, "Fast")
  assert.equal(parsed.dgpu_client_count, 2)
})

test("BarWidget uses atomic status probe with exit-2 fallback and clean ShellIpc", () => {
  const barWidget = fs.readFileSync(path.join(repoRoot, "BarWidget.qml"), "utf8")
  assert.match(barWidget, /\[root\.pranaBinary,\s*"status",\s*"--json"\]/)
  assert.match(barWidget, /exitCode === 2/)
  assert.match(barWidget, /root\.refreshLegacy\(\)/)
  assert.match(barWidget, /Model\.parseControlError\(/)
  assert.match(barWidget, /ShellIpc\s*\{[\s\S]*?target:\s*"markgroves\.prana"/)
  const ipcBlock = barWidget.match(/ShellIpc\s*\{([\s\S]*?)\n  \}/)
  assert.ok(ipcBlock)
  assert.equal(/\bproperty\b/.test(ipcBlock[1]), false, "ShellIpc must not declare custom properties")
})

test("thermal row stays visible when only effective PL1 telemetry is available", () => {
  const Model = loadModel()
  const parsed = Model.parseStatus(JSON.stringify({
    schema_version: 2,
    ok: true,
    model: "LENOVO 83DN",
    pkg_temp_mc: null,
    effective_pl1_uw: 45000000,
    thermald_clamp: false,
    ctl_writable: {},
    ctl_values: {},
    summary: { ok: 1, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(parsed)
  assert.equal(parsed.doctor.pkgTempMc, null)
  assert.equal(parsed.doctor.effectivePl1Uw, 45000000)
  assert.equal(parsed.doctor.thermaldClamp, false)

  const barWidget = fs.readFileSync(path.join(repoRoot, "BarWidget.qml"), "utf8")
  assert.match(barWidget, /function hasThermalsTelemetry\(\)[\s\S]*?doctorData\.effectivePl1Uw > 0/)
  assert.equal((barWidget.match(/visible:\s*root\.hasThermalsTelemetry\(\)/g) || []).length, 2)
})

test("parseStatus excludes charge_type from anyWritable and BarWidget guards empty overflowCount", () => {
  const Model = loadModel()
  const parsed = Model.parseStatus(JSON.stringify({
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
      charge_type: true
    },
    ctl_values: {},
    summary: { ok: 1, warn: 0, fail: 0, needs_root: 0 },
    issues: []
  }))
  assert.ok(parsed)
  assert.equal(parsed.ctl.writable.charge_type, true)
  assert.equal(parsed.ctl.anyWritable, false)

  const barWidget = fs.readFileSync(path.join(repoRoot, "BarWidget.qml"), "utf8")
  assert.match(barWidget, /existingClients\.length > 0\s*\?\s*Math\.max\(0,\s*parsed\.gpu\.totalClients - existingClients\.length\)\s*:\s*0/)
  assert.match(barWidget, /if \(controlErrorMessage !== ""\)/)
})
