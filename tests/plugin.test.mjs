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
