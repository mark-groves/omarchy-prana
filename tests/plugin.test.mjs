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

const VALID_SCHEMA_TYPES = new Set([
  "boolean",
  "integer",
  "enum",
  "string",
  "path"
])

const KIND_TO_ENTRY_POINT = {
  "bar": "bar",
  "bar-widget": "barWidget",
  "menu": "menu",
  "overlay": "overlay",
  "panel": "panel",
  "service": "service"
}

const KNOWN_I18N_NAMESPACES = [
  "subtitle",
  "tooltip",
  "action",
  "section",
  "label",
  "badge",
  "chart",
  "ttl",
  "control",
  "knob",
  "preset",
  "audio",
  "confirm",
  "display",
  "diag",
  "footer",
  "osd",
  "metric",
  "error"
]

const KNOWN_LEASE_KNOBS = [
  "preset",
  "conservation_mode",
  "camera_power",
  "fn_lock",
  "usb_charging",
  "platform_profile",
  "cpu_epp",
  "kbd_backlight",
  "backlight_brightness",
  "charge_type",
  "charge_control_start_threshold",
  "charge_control_end_threshold"
]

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

function getAllQmlFiles() {
  return walkFiles(repoRoot)
    .filter(({ entry }) => entry.isFile() && entry.name.endsWith(".qml"))
    .map(({ full }) => ({
      rel: path.relative(repoRoot, full),
      full,
      content: fs.readFileSync(full, "utf8")
    }))
    .sort((a, b) => a.rel.localeCompare(b.rel))
}

function stripComments(source) {
  return source.replace(
    /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\/\/[^\n]*|\/\*[\s\S]*?\*\//g,
    (match) => (match.startsWith("//") || match.startsWith("/*") ? " " : match)
  )
}

function stripCommentsAndStrings(source) {
  return source.replace(
    /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\/\/[^\n]*|\/\*[\s\S]*?\*\//g,
    (match) => (match.startsWith('"') || match.startsWith("'") ? '""' : " ")
  )
}

// Extracts balanced `{ ... }` blocks for QML object instantiations such as
// `PanelToolTip { ... }`, `ShellIpc { ... }`, or `Process { ... }`.
function extractBlocks(source, typeName) {
  const clean = stripComments(source)
  const blocks = []
  const re = new RegExp(`(?<![A-Za-z0-9_.])${typeName}\\s*\\{`, "g")
  let match
  while ((match = re.exec(clean)) !== null) {
    const braceStart = clean.indexOf("{", match.index)
    let depth = 0
    let inString = null
    let escaped = false
    let end = -1
    for (let i = braceStart; i < clean.length; i++) {
      const ch = clean[i]
      if (inString) {
        if (escaped) {
          escaped = false
        } else if (ch === "\\") {
          escaped = true
        } else if (ch === inString) {
          inString = null
        }
        continue
      }
      if (ch === '"' || ch === "'") {
        inString = ch
      } else if (ch === "{") {
        depth += 1
      } else if (ch === "}") {
        depth -= 1
        if (depth === 0) {
          end = i
          break
        }
      }
    }
    if (end !== -1) {
      blocks.push(clean.slice(braceStart + 1, end))
    }
  }
  return blocks
}

// Extracts balanced `(...)` argument lists along with their match index for calls
// such as `IpcRegistry.call(...)`.
function extractCalls(source, callRegex) {
  const clean = stripComments(source)
  const calls = []
  let match
  while ((match = callRegex.exec(clean)) !== null) {
    const openParen = clean.indexOf("(", match.index)
    if (openParen === -1) continue
    let depth = 0
    let inString = null
    let escaped = false
    let end = -1
    for (let i = openParen; i < clean.length; i++) {
      const ch = clean[i]
      if (inString) {
        if (escaped) {
          escaped = false
        } else if (ch === "\\") {
          escaped = true
        } else if (ch === inString) {
          inString = null
        }
        continue
      }
      if (ch === '"' || ch === "'") {
        inString = ch
      } else if (ch === "(") {
        depth += 1
      } else if (ch === ")") {
        depth -= 1
        if (depth === 0) {
          end = i
          break
        }
      }
    }
    if (end !== -1) {
      calls.push({
        index: match.index,
        args: clean.slice(openParen + 1, end),
        preceding: clean.slice(Math.max(0, match.index - 600), match.index)
      })
    }
  }
  return calls
}

// Splits a balanced argument string on top-level commas (respecting strings,
// parentheses, brackets, and braces).
function splitTopLevelArgs(argString) {
  const args = []
  let start = 0
  let paren = 0
  let bracket = 0
  let brace = 0
  let inString = null
  let escaped = false
  for (let i = 0; i < argString.length; i++) {
    const ch = argString[i]
    if (inString) {
      if (escaped) escaped = false
      else if (ch === "\\") escaped = true
      else if (ch === inString) inString = null
      continue
    }
    if (ch === '"' || ch === "'") inString = ch
    else if (ch === "(") paren += 1
    else if (ch === ")") paren = Math.max(0, paren - 1)
    else if (ch === "[") bracket += 1
    else if (ch === "]") bracket = Math.max(0, bracket - 1)
    else if (ch === "{") brace += 1
    else if (ch === "}") brace = Math.max(0, brace - 1)
    else if (ch === "," && paren === 0 && bracket === 0 && brace === 0) {
      args.push(argString.slice(start, i).trim())
      start = i + 1
    }
  }
  const tail = argString.slice(start).trim()
  if (tail.length > 0) args.push(tail)
  return args
}

// Extracts non-declaration QML property bindings (single-line or multi-line).
function extractPropertyBindings(source, propName) {
  const clean = stripComments(source)
  const lines = clean.split("\n")
  const bindings = []
  const declRe = new RegExp(`^\\s*(?:readonly\\s+)?property\\s+[A-Za-z0-9_.<>]+\\s+${propName}\\s*:`)
  const bindRe = new RegExp(`(?<![A-Za-z0-9_.])${propName}\\s*:\\s*(.*)$`)

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]
    if (declRe.test(line)) continue
    const match = line.match(bindRe)
    if (!match) continue

    let expr = match[1].trim()
    let parenDepth = 0
    let bracketDepth = 0
    let braceDepth = 0

    const updateDepth = (text) => {
      let inStr = null
      let esc = false
      for (let c = 0; c < text.length; c++) {
        const ch = text[c]
        if (inStr) {
          if (esc) esc = false
          else if (ch === "\\") esc = true
          else if (ch === inStr) inStr = null
          continue
        }
        if (ch === '"' || ch === "'") inStr = ch
        else if (ch === "(") parenDepth += 1
        else if (ch === ")") parenDepth = Math.max(0, parenDepth - 1)
        else if (ch === "[") bracketDepth += 1
        else if (ch === "]") bracketDepth = Math.max(0, bracketDepth - 1)
        else if (ch === "{") braceDepth += 1
        else if (ch === "}") braceDepth = Math.max(0, braceDepth - 1)
      }
    }

    updateDepth(expr)
    while (i + 1 < lines.length) {
      const nextLine = lines[i + 1].trim()
      const unclosed = parenDepth > 0 || bracketDepth > 0 || braceDepth > 0
      const continuesPrev = /[?:+\-*/&|,(\[]$/.test(expr)
      const continuesNext = /^[?:+\-*/&|.]/.test(nextLine)
      if (!unclosed && !continuesPrev && !continuesNext) break
      i += 1
      expr = `${expr} ${nextLine}`
      updateDepth(nextLine)
    }

    bindings.push(expr.trim())
  }

  return bindings
}

test("manifest.json satisfies the Omarchy v0.3 multi-kind plugin contract", () => {
  const manifestPath = path.join(repoRoot, "manifest.json")
  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"))

  assert.equal(manifest.schemaVersion, 1)
  for (const field of ["id", "name", "version", "kinds", "entryPoints"]) {
    assert.ok(Object.hasOwn(manifest, field), `manifest missing required field '${field}'`)
  }

  assert.match(manifest.id, /^[A-Za-z0-9][A-Za-z0-9._-]*$/)
  assert.equal(manifest.id.includes(".."), false)
  assert.equal(manifest.id.startsWith("omarchy."), false)

  // Multi-kind v0.3 contract: service + bar-widget, never standalone panel.
  assert.equal(Array.isArray(manifest.kinds), true)
  assert.equal(manifest.kinds.includes("service"), true, "manifest.kinds must include 'service'")
  assert.equal(manifest.kinds.includes("bar-widget"), true, "manifest.kinds must include 'bar-widget'")
  assert.equal(manifest.kinds.includes("panel"), false, "manifest.kinds must NOT include 'panel'")

  // Never keepLoaded: true.
  assert.notEqual(manifest.keepLoaded, true, "manifest.keepLoaded must not be true")
  assert.notEqual(manifest.barWidget?.keepLoaded, true)
  assert.notEqual(manifest.service?.keepLoaded, true)

  assert.equal(typeof manifest.entryPoints, "object")
  assert.notEqual(manifest.entryPoints, null)
  assert.equal(manifest.entryPoints.service, "Service.qml")
  assert.equal(manifest.entryPoints.barWidget, "Panel.qml")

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

  assert.equal(typeof manifest.barWidget, "object")
  assert.notEqual(manifest.barWidget, null)

  if (Object.hasOwn(manifest.barWidget, "defaultSection")) {
    assert.equal(
      VALID_BAR_SECTIONS.has(manifest.barWidget.defaultSection),
      true,
      `invalid barWidget.defaultSection: ${manifest.barWidget.defaultSection}`
    )
  }

  // Validate all 5 settings in both barWidget.defaults and barWidget.schema.
  const requiredSettings = [
    "showBarMetric",
    "useDaemon",
    "refreshSeconds",
    "defaultLeaseMinutes",
    "binary"
  ]
  const defaults = manifest.barWidget.defaults
  const schema = manifest.barWidget.schema
  assert.equal(typeof defaults, "object", "barWidget.defaults must be an object")
  assert.notEqual(defaults, null)
  assert.equal(Array.isArray(schema), true, "barWidget.schema must be an array")

  const schemaByKey = new Map()
  for (const entry of schema) {
    assert.equal(typeof entry, "object")
    assert.notEqual(entry, null)
    assert.equal(typeof entry.key, "string")
    assert.ok(entry.key.length > 0)
    assert.equal(schemaByKey.has(entry.key), false, `duplicate barWidget.schema key '${entry.key}'`)
    assert.equal(VALID_SCHEMA_TYPES.has(entry.type), true, `invalid schema type '${entry.type}' for '${entry.key}'`)
    assert.equal(typeof entry.label, "string")
    assert.ok(entry.label.trim().length > 0, `schema entry '${entry.key}' must have a non-empty label`)
    assert.ok(Object.hasOwn(entry, "defaultValue"), `schema entry '${entry.key}' must specify defaultValue`)
    assert.ok(Object.hasOwn(defaults, entry.key), `barWidget.defaults missing key '${entry.key}'`)
    assert.deepEqual(
      defaults[entry.key],
      entry.defaultValue,
      `barWidget.defaults.${entry.key} must match schema defaultValue`
    )
    schemaByKey.set(entry.key, entry)
  }

  for (const key of requiredSettings) {
    assert.ok(Object.hasOwn(defaults, key), `barWidget.defaults missing required setting '${key}'`)
    assert.ok(schemaByKey.has(key), `barWidget.schema missing required setting '${key}'`)
  }

  const metricSchema = schemaByKey.get("showBarMetric")
  assert.equal(metricSchema.type, "enum")
  assert.equal(Array.isArray(metricSchema.options), true)
  for (const opt of ["off", "temp", "watts", "lease"]) {
    assert.equal(metricSchema.options.includes(opt), true, `showBarMetric options missing '${opt}'`)
  }
  assert.equal(metricSchema.options.includes(metricSchema.defaultValue), true)

  const daemonSchema = schemaByKey.get("useDaemon")
  assert.equal(daemonSchema.type, "boolean")
  assert.equal(typeof daemonSchema.defaultValue, "boolean")

  const refreshSchema = schemaByKey.get("refreshSeconds")
  assert.equal(refreshSchema.type, "integer")
  assert.equal(refreshSchema.min, 0)
  assert.equal(refreshSchema.max, 300)
  assert.equal(typeof refreshSchema.defaultValue, "number")
  assert.ok(refreshSchema.defaultValue >= 0 && refreshSchema.defaultValue <= 300)

  const leaseSchema = schemaByKey.get("defaultLeaseMinutes")
  assert.equal(leaseSchema.type, "integer")
  assert.equal(leaseSchema.min, 5)
  assert.equal(leaseSchema.max, 240)
  assert.equal(typeof leaseSchema.defaultValue, "number")
  assert.ok(leaseSchema.defaultValue >= 5 && leaseSchema.defaultValue <= 240)

  const binarySchema = schemaByKey.get("binary")
  assert.ok(
    binarySchema.type === "string" || binarySchema.type === "path",
    `binary schema type must be 'string' or 'path', got '${binarySchema.type}'`
  )
  assert.equal(typeof binarySchema.defaultValue, "string")

  // Obsolete v0.2 BarWidget.qml must be removed.
  assert.equal(
    fs.existsSync(path.join(repoRoot, "BarWidget.qml")),
    false,
    "obsolete BarWidget.qml must not exist"
  )
})

test("plugin folder contains no symlinks", () => {
  const symlinks = walkFiles(repoRoot)
    .filter(({ entry }) => entry.isSymbolicLink())
    .map(({ full }) => path.relative(repoRoot, full))
  assert.deepEqual(symlinks, [])
})

test("QML files enforce PlainText rendering, sanitized tooltips/OSD, and zero shell execution", () => {
  const qmlFiles = getAllQmlFiles()
  assert.ok(qmlFiles.length >= 3, "expected Service.qml, Panel.qml, PlainText.qml, and components/*.qml")

  const plainTextFile = qmlFiles.find((f) => f.rel === "PlainText.qml")
  assert.ok(plainTextFile, "PlainText.qml must exist")
  assert.match(stripComments(plainTextFile.content), /textFormat:\s*Text\.PlainText/)

  let panelToolTipCount = 0
  let panelTooltipTextCount = 0

  for (const file of qmlFiles) {
    const noComments = stripComments(file.content)
    const noCommentsOrStrings = stripCommentsAndStrings(file.content)

    // No QML file other than PlainText.qml may instantiate raw AutoText `Text { ... }`.
    if (file.rel !== "PlainText.qml") {
      assert.equal(
        /(?<![A-Za-z0-9_.])Text\s*\{/.test(noCommentsOrStrings),
        false,
        `use PlainText instead of raw Text in ${file.rel}`
      )
    }

    // Never execute shell strings via bar.run() or sh -c / bash -c.
    assert.equal(
      /\bbar\.run\s*\(/.test(noCommentsOrStrings),
      false,
      `do not shell-exec via bar.run() in ${file.rel}`
    )
    assert.equal(
      /["'](?:\/(?:usr\/)?bin\/)?(?:ba)?sh["']\s*,\s*["']-c["']/.test(noComments),
      false,
      `do not invoke shell -c in ${file.rel}`
    )
    assert.equal(
      /\b(?:ba)?sh\s+-c\b/.test(noComments),
      false,
      `do not construct shell -c command in ${file.rel}`
    )

    // Every PanelToolTip's text sink must route through Model.sanitizePlainText(.
    const toolTipBlocks = extractBlocks(file.content, "PanelToolTip")
    for (const block of toolTipBlocks) {
      panelToolTipCount += 1
      const textBindings = extractPropertyBindings(block, "text")
      assert.ok(textBindings.length > 0, `PanelToolTip missing text binding in ${file.rel}`)
      for (const expr of textBindings) {
        assert.match(
          expr,
          /\bModel\.sanitizePlainText\(/,
          `unsanitized PanelToolTip text sink in ${file.rel}: ${expr}`
        )
      }
    }

    // Check tooltipText bindings: Panel.qml and Omarchy button components must
    // route through buildTooltip() or Model.sanitizePlainText(.
    const tooltipBindings = extractPropertyBindings(file.content, "tooltipText")
    if (file.rel === "Panel.qml") {
      panelTooltipTextCount += tooltipBindings.length
      for (const expr of tooltipBindings) {
        if (expr === '""' || expr === "''") continue
        assert.match(
          expr,
          /\b(?:buildTooltip\(|Model\.sanitizePlainText\()/,
          `unsanitized tooltipText sink in Panel.qml: ${expr}`
        )
      }
    } else {
      for (const omarchyType of ["WidgetButton", "Button", "IconButton", "PanelActionButton"]) {
        for (const block of extractBlocks(file.content, omarchyType)) {
          for (const expr of extractPropertyBindings(block, "tooltipText")) {
            if (expr === '""' || expr === "''") continue
            assert.match(
              expr,
              /\b(?:buildTooltip\(|Model\.sanitizePlainText\()/,
              `unsanitized ${omarchyType}.tooltipText sink in ${file.rel}: ${expr}`
            )
          }
        }
      }
    }

    // Every IpcRegistry.call("osd", ...) must route text through Model.sanitizePlainText(,
    // either inline in the arguments or in the payload variable immediately preceding the call.
    const osdCalls = extractCalls(
      file.content,
      /\bIpcRegistry\.call\s*\(\s*["']osd["']\s*,/g
    )
    for (const call of osdCalls) {
      if (/\bModel\.sanitizePlainText\(/.test(call.args)) continue
      const varRef = call.args.match(/\[\s*([A-Za-z_]\w*)\s*\]/)
      let sanitizedInVar = false
      if (varRef) {
        const varDeclRe = new RegExp(`\\b(?:var|let|const)\\s+${varRef[1]}\\s*=([\\s\\S]*)$`)
        const declMatch = call.preceding.match(varDeclRe)
        if (declMatch && /\bModel\.sanitizePlainText\(/.test(declMatch[1])) {
          sanitizedInVar = true
        }
      }
      assert.equal(
        sanitizedInVar,
        true,
        `unsanitized IpcRegistry.call("osd", ...) in ${file.rel}: ${call.args}`
      )
    }
  }

  assert.ok(panelToolTipCount > 0, "expected at least one PanelToolTip across QML components")
  assert.ok(panelTooltipTextCount > 0, "expected at least one tooltipText binding in Panel.qml")
})

test("QML files satisfy Qt 6.12 Commons.Color qualification, Style.duration motion, and RTL alignment", () => {
  const qmlFiles = getAllQmlFiles()
  assert.ok(qmlFiles.length > 0)
  let animationDurationCount = 0

  for (const file of qmlFiles) {
    const noComments = stripComments(file.content)
    const noCommentsOrStrings = stripCommentsAndStrings(file.content)

    // Zero bare `Color.` references (Qt 6.12 requires `Commons.Color.`).
    assert.equal(
      /(?<![A-Za-z0-9_.])Color\./.test(noCommentsOrStrings),
      false,
      `bare Color. reference in ${file.rel}; qualify as Commons.Color.`
    )

    // Any file referencing `Commons.Color.` must import `qs.Commons as Commons`.
    if (/\bCommons\.Color\./.test(noCommentsOrStrings)) {
      assert.match(
        noComments,
        /^\s*import\s+qs\.Commons\s+as\s+Commons\b/m,
        `${file.rel} uses Commons.Color. without 'import qs.Commons as Commons'`
      )
    }

    // Zero bare numeric animation durations; every duration inside an Animation/Animator
    // block must use Style.duration(.
    const animBlocks = extractBlocks(file.content, "[A-Za-z0-9_]*Animat(?:ion|or)")
    for (const block of animBlocks) {
      const durationBindings = extractPropertyBindings(block, "duration")
      for (const expr of durationBindings) {
        animationDurationCount += 1
        assert.equal(
          /^\d+(?:\.\d+)?$/.test(expr),
          false,
          `bare numeric animation duration in ${file.rel}: duration: ${expr}; use Style.duration(...)`
        )
        assert.match(
          expr,
          /\bStyle\.duration\(/,
          `animation duration in ${file.rel} must use Style.duration(...): ${expr}`
        )
      }
    }

    // Zero physical left/right text alignments; must use logical Leading/Trailing for RTL.
    assert.equal(
      /\b(?:Text|Qt)\.Align(?:Left|Right)\b/.test(noCommentsOrStrings),
      false,
      `physical AlignLeft/AlignRight in ${file.rel}; use AlignLeading/AlignTrailing for RTL`
    )

    // Zero Text.AlignLeading / Text.AlignTrailing (Qt 6.12 requires Qt.AlignLeading / Qt.AlignTrailing).
    assert.equal(
      /\bText\.Align(?:Leading|Trailing)\b/.test(noCommentsOrStrings),
      false,
      `Text.AlignLeading/AlignTrailing in ${file.rel}; use Qt.AlignLeading/Qt.AlignTrailing for Qt 6.12`
    )
  }

  assert.ok(animationDurationCount > 0, "expected at least one Style.duration(...) animation binding")
})

test("Phase 3 QML components, ConfirmDialog gating, Util.notify sanitization, Tier-1 fix safety, and Service API", () => {
  const qmlFiles = getAllQmlFiles()
  const byRel = new Map(qmlFiles.map((f) => [f.rel, f]))

  // 1. Every Util.notify(...) call across all QML files must sanitize dynamic arguments
  //    through Model.sanitizePlainText(...).
  let notifyCallCount = 0
  for (const file of qmlFiles) {
    const notifyCalls = extractCalls(file.content, /\bUtil\.notify\s*\(/g)
    for (const call of notifyCalls) {
      notifyCallCount += 1
      const args = splitTopLevelArgs(call.args)
      assert.ok(args.length >= 2, `Util.notify() in ${file.rel} must pass title and body`)
      for (const arg of args) {
        const isPlainLiteral = /^(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')$/.test(arg)
        if (!isPlainLiteral) {
          assert.match(
            arg,
            /\bModel\.sanitizePlainText\(/,
            `unsanitized dynamic Util.notify() argument in ${file.rel}: ${arg}`
          )
        }
      }
      // Title & body (first two arguments) should explicitly sanitize any text passed in.
      assert.match(
        call.args,
        /\bModel\.sanitizePlainText\(/,
        `Util.notify() in ${file.rel} must route text through Model.sanitizePlainText(...)`
      )
    }
  }
  assert.ok(notifyCallCount > 0, "expected at least one Util.notify(...) call across QML files")

  // 2. All four Phase 3 components must exist and must NOT use bare Array.isArray(
  //    (Qt 6 QVariantList compatibility).
  const phase3Components = [
    "components/DiagnosticsSection.qml",
    "components/AudioSection.qml",
    "components/DisplaySection.qml",
    "components/ActionFooter.qml"
  ]
  for (const rel of phase3Components) {
    const comp = byRel.get(rel)
    assert.ok(comp, `missing Phase 3 component ${rel}`)
    const noCommentsOrStrings = stripCommentsAndStrings(comp.content)
    assert.equal(
      /\bArray\.isArray\s*\(/.test(noCommentsOrStrings),
      false,
      `${rel} must not use bare Array.isArray( (incompatible with Qt 6 QVariantList)`
    )
  }

  // 3. Panel.qml must include ConfirmDialog and block PanelKeyCatcher via `blocked:`
  //    when confirming PipeWire-restarting speaker switches.
  const panelFile = byRel.get("Panel.qml")
  assert.ok(panelFile, "Panel.qml must exist")
  const keyCatcherBlocks = extractBlocks(panelFile.content, "PanelKeyCatcher")
  assert.ok(keyCatcherBlocks.length > 0, "Panel.qml must declare PanelKeyCatcher")
  assert.match(
    keyCatcherBlocks[0],
    /\bblocked\s*:\s*panelRoot\.confirmAudioRestartOpen\b/,
    "PanelKeyCatcher must bind blocked: panelRoot.confirmAudioRestartOpen"
  )
  const confirmBlocks = extractBlocks(panelFile.content, "ConfirmDialog")
  assert.ok(confirmBlocks.length > 0, "Panel.qml must include ConfirmDialog for PipeWire restart confirmation")
  assert.match(
    confirmBlocks[0],
    /\bopened\s*:\s*panelRoot\.confirmAudioRestartOpen\b/,
    "ConfirmDialog must bind opened: panelRoot.confirmAudioRestartOpen"
  )
  assert.match(
    confirmBlocks[0],
    /\bapplyAudioMode\s*\(/,
    "ConfirmDialog must invoke applyAudioMode on confirmation"
  )

  // 4. DiagnosticsSection.qml must restrict safeFixRequested strictly to autonomous_safe
  //    (canApplySafe === true) and never execute human_gated items.
  const diagFile = byRel.get("components/DiagnosticsSection.qml")
  const diagCode = stripComments(diagFile.content)
  assert.match(
    diagCode,
    /\bisSafeFix\s*:\s*remTier\s*===\s*["']autonomous_safe["'][\s\S]*?canApplySafe\s*===\s*true/,
    "DiagnosticsSection.qml must require autonomous_safe && canApplySafe === true for isSafeFix"
  )
  const safeFixCalls = extractCalls(diagFile.content, /\bsafeFixRequested\s*\(/g)
    .filter((call) => !/\bsignal\s+$/.test(call.preceding))
  assert.equal(safeFixCalls.length, 1, "DiagnosticsSection.qml should emit safeFixRequested from exactly one guarded site")
  assert.match(
    safeFixCalls[0].preceding,
    /\bif\s*\(\s*remItem\.isSafeFix\b/,
    "safeFixRequested emission must be guarded by remItem.isSafeFix"
  )
  // Verify human_gated card is strictly non-clickable (no onClicked or safeFixRequested).
  const gatedIdx = diagCode.indexOf("id: gatedCard")
  assert.ok(gatedIdx !== -1, "DiagnosticsSection.qml must render a dedicated gatedCard for human_gated items")
  const observeIdx = diagCode.indexOf("id: observeCol", gatedIdx)
  assert.ok(observeIdx > gatedIdx)
  const gatedSlice = diagCode.slice(gatedIdx, observeIdx)
  assert.equal(/\bonClicked\s*:/.test(gatedSlice), false, "human_gated card must never attach onClicked")
  assert.equal(/\bsafeFixRequested\s*\(/.test(gatedSlice), false, "human_gated card must never emit safeFixRequested")
  assert.match(gatedSlice, /\bacceptedButtons\s*:\s*Qt\.NoButton\b/, "human_gated hover overlay must disable click buttons")
  // Verify stable expansion keys and keyboard Safe Fix helper in DiagnosticsSection.qml.
  assert.match(diagCode, /["']id:["']\s*\+\s*cid/, "DiagnosticsSection.qml must use stable id: keys for chains")
  assert.match(diagCode, /["']id:["']\s*\+\s*fid/, "DiagnosticsSection.qml must use stable id: keys for findings")
  assert.match(diagCode, /\bfunction\s+firstSafeFixIdAt\s*\(/, "DiagnosticsSection.qml must expose firstSafeFixIdAt")

  // Verify DisplaySection.qml does not show VRR pill on non-VRR monitors.
  const dispFile = byRel.get("components/DisplaySection.qml")
  const dispCode = stripComments(dispFile.content)
  assert.match(
    dispCode,
    /\bshowVrrPill\s*:\s*!!\(\s*primary\s*&&\s*\(\s*primary\.vrrSupported\s*===\s*true\s*\|\|\s*primary\.vrrActive\s*===\s*true\s*\)\s*\)/,
    "DisplaySection.qml must gate showVrrPill on vrrSupported || vrrActive"
  )

  // Verify ConfirmDialog blocks wheel scrolling in Panel.qml and Phase 3 components receive moveGate.
  const panelCode = stripComments(panelFile.content)
  assert.match(
    panelCode,
    /\benabled\s*:\s*!panelRoot\.confirmAudioRestartOpen\b/,
    "Panel.qml must disable WheelScroll while ConfirmDialog is open"
  )
  for (const rel of phase3Components) {
    const compCode = stripComments(byRel.get(rel).content)
    assert.match(compCode, /\bproperty\s+var\s+moveGate\s*:/, `${rel} must accept moveGate`)
  }

  // 5. Service.qml must expose all Phase 3 action methods, pipe wl-copy over stdin,
  //    track explainSupported/activeDisplayMode, and contain zero shell -c invocations.
  const serviceFile = byRel.get("Service.qml")
  assert.ok(serviceFile, "Service.qml must exist")
  const serviceCode = stripComments(serviceFile.content)
  const requiredPhase3Methods = [
    "applySafeFix",
    "setBluetoothCodec",
    "rescueStuckBluetooth",
    "switchDisplayMode",
    "captureBundle",
    "copyPassport",
    "launchLiveCockpit",
    "launchQuickTool"
  ]
  for (const methodName of requiredPhase3Methods) {
    assert.match(
      serviceCode,
      new RegExp(`\\bfunction\\s+${methodName}\\s*\\(`),
      `Service.qml missing Phase 3 method '${methodName}'`
    )
  }
  assert.match(serviceCode, /\bid\s*:\s*clipProc\b/, "Service.qml must pipe wl-copy via dedicated clipProc Process")
  assert.match(serviceCode, /\bstdinEnabled\b/, "Service.qml clipProc must write passport text over stdin")
  assert.equal(
    /wl-copy["']\s*,\s*["']--["']/.test(serviceCode),
    false,
    "Service.qml must not pass passport text as wl-copy argv (use stdin to avoid E2BIG and /proc/cmdline exposure)"
  )
  assert.match(serviceCode, /\bproperty\s+bool\s+explainSupported\s*:/, "Service.qml must track explainSupported")
  assert.match(serviceCode, /\bproperty\s+string\s+activeDisplayMode\s*:/, "Service.qml must track activeDisplayMode")
  assert.equal(
    /["'](?:\/(?:usr\/)?bin\/)?(?:ba)?sh["']\s*,\s*["']-c["']|\b(?:ba)?sh\s+-c\b/.test(serviceCode),
    false,
    "Service.qml must never invoke shell -c"
  )
})

test("Service.qml and Panel.qml uphold multi-kind IPC, process safety, and KeyboardPanel architecture", () => {
  const qmlFiles = getAllQmlFiles()
  const panelFile = qmlFiles.find((f) => f.rel === "Panel.qml")
  const serviceFile = qmlFiles.find((f) => f.rel === "Service.qml")

  assert.ok(panelFile, "Panel.qml must exist")
  assert.ok(serviceFile, "Service.qml must exist")

  const panelCode = stripComments(panelFile.content)
  const serviceCode = stripComments(serviceFile.content)

  // Panel.qml delegates IPC to Service.qml and uses native KeyboardPanel scrolling/input kit.
  assert.match(panelCode, /\bmanageIpc\s*:\s*false\b/, "Panel.qml must set manageIpc: false")
  assert.equal(
    extractBlocks(panelFile.content, "ShellIpc").length,
    0,
    "Panel.qml must not declare ShellIpc"
  )
  for (const requiredType of [
    "KeyboardPanel",
    "PanelKeyCatcher",
    "Flickable",
    "WheelScroll",
    "PointerMoveGate"
  ]) {
    assert.match(
      panelCode,
      new RegExp(`\\b${requiredType}\\b`),
      `Panel.qml must use ${requiredType}`
    )
  }
  assert.match(panelCode, /\bScrollBar\.vertical\b/, "Panel.qml must attach ScrollBar.vertical")

  // Only Service.qml may own ShellIpc, with target "markgroves.prana" and zero custom properties inside.
  for (const file of qmlFiles) {
    if (file.rel === "Service.qml") continue
    assert.equal(
      extractBlocks(file.content, "ShellIpc").length,
      0,
      `unexpected ShellIpc block in ${file.rel}; Service.qml must be the sole IPC owner`
    )
  }
  const ipcBlocks = extractBlocks(serviceFile.content, "ShellIpc")
  assert.equal(ipcBlocks.length, 1, "Service.qml must declare exactly one ShellIpc block")
  assert.match(ipcBlocks[0], /\btarget\s*:\s*["']markgroves\.prana["']/)
  assert.equal(
    /\bproperty\b/.test(stripCommentsAndStrings(ipcBlocks[0])),
    false,
    "ShellIpc must not declare custom properties"
  )

  // Service.qml captures stderr on processes, enforces watchdog timeouts + runId checks,
  // coalesces overlapping refreshes via refreshPending, and uses per-RPC Socket isolation.
  const procBlocks = extractBlocks(serviceFile.content, "Process")
  assert.ok(procBlocks.length >= 8, "Service.qml must define all Process runners")
  for (let i = 0; i < procBlocks.length; i++) {
    assert.match(
      procBlocks[i],
      /\bstderr\s*:/,
      `Service.qml Process block #${i + 1} must capture stderr`
    )
    assert.match(
      procBlocks[i],
      /\bactiveRunId\b/,
      `Service.qml Process block #${i + 1} must guard async callbacks with activeRunId`
    )
  }
  for (const wd of ["statusWatchdogTimer", "doctorWatchdogTimer", "ctlWatchdogTimer", "audioWatchdogTimer", "gpuWatchdogTimer", "profileListWatchdogTimer", "mutationWatchdogTimer", "readOnlyWatchdogTimer", "textCmdWatchdogTimer", "clipWatchdogTimer"]) {
    assert.match(serviceCode, new RegExp(`\\bid\\s*:\\s*${wd}\\b`), `Service.qml missing watchdog ${wd}`)
  }
  assert.match(serviceCode, /\bTimer\s*\{/, "Service.qml must include watchdog Timer(s)")
  assert.match(serviceCode, /error\.timeout/, "Service.qml must surface error.timeout on watchdog expiry")
  assert.match(serviceCode, /\b_?refreshPending\b/, "Service.qml must track refreshPending")
  assert.match(serviceCode, /\bSocket\s*\{/, "Service.qml must include a Quickshell Socket daemon client")
  assert.match(serviceCode, /\bid\s*:\s*rpcSocketComponent\b/, "Service.qml must instantiate fresh per-RPC Socket via rpcSocketComponent")
  assert.match(serviceCode, /Component\.onCompleted:\s*\{[\s\S]*?Qt\.callLater\(/, "Service.qml must defer initial probe via Qt.callLater")
  assert.equal(
    /parsed\.unreadablePids === 0 && root\.gpuData\.unreadablePids > 0/.test(serviceCode),
    false,
    "Service.qml must not latch stale non-zero unreadablePids when new count is 0"
  )
  assert.match(
    serviceCode,
    /\bModel\.resolveDaemonSocketPaths\s*\(/,
    "Service.qml must resolve daemon socket candidates via Model.resolveDaemonSocketPaths"
  )

  // Panel.qml closes animation churn while hidden, guards sliders from wheel mutation,
  // and formats client rows in a single pass.
  assert.match(panelCode, /\banimate\s*:\s*panelRoot\.opened\b/, "Panel.qml must bind animate: panelRoot.opened")
  assert.match(panelCode, /\b_dragArmed\b/, "Panel.qml must guard PanelSlider releases against wheel mutation")
  assert.match(panelCode, /\bModel\.formatTemplate\s*\(/, "Panel.qml must use single-pass Model.formatTemplate for untrusted client rows")
  assert.match(panelCode, /Qt\.AltModifier\s*\|\s*Qt\.ControlModifier\s*\|\s*Qt\.MetaModifier/, "Panel.qml onTextKey must ignore modifier chords")
})

test("i18n catalogs are valid and match every key referenced across all QML files", () => {
  const i18nDir = path.join(repoRoot, "i18n")
  const enCatalog = JSON.parse(fs.readFileSync(path.join(i18nDir, "en.json"), "utf8"))
  const qmlFiles = getAllQmlFiles()
  const Model = loadModel()

  const referencedKeys = new Set()
  const namespacePattern = new RegExp(
    `["']((?:${KNOWN_I18N_NAMESPACES.join("|")})\\.[A-Za-z0-9_.-]+)["']`,
    "g"
  )

  let combinedNoComments = ""
  for (const file of qmlFiles) {
    const clean = stripComments(file.content)
    combinedNoComments += `\n${clean}`

    // Direct strings.t("...") / strings.tn("...", ...) calls.
    for (const match of clean.matchAll(/\bstrings\.tn?\(\s*["']([^"']+)["']/g)) {
      referencedKeys.add(match[1])
    }

    // All namespaced i18n keys used in ternaries, maps, helper calls, or Service errorKey assignments.
    for (const match of clean.matchAll(namespacePattern)) {
      referencedKeys.add(match[1])
    }
  }

  // Dynamic prefix expansions when QML constructs keys from Model allowlists.
  if (/["']preset\.["']\s*\+|`preset\.\$\{/.test(combinedNoComments)) {
    for (const preset of Object.keys(Model.ALLOWED_PRESETS || {})) {
      referencedKeys.add(`preset.${preset}`)
    }
  }
  if (/["']audio\.["']\s*\+|`audio\.\$\{/.test(combinedNoComments)) {
    for (const mode of Object.keys(Model.ALLOWED_AUDIO_MODES || {})) {
      referencedKeys.add(`audio.${mode}`)
    }
  }
  if (/["']metric\.["']\s*\+|`metric\.\$\{/.test(combinedNoComments)) {
    const metrics = Model.ALLOWED_BAR_METRICS
      ? Object.keys(Model.ALLOWED_BAR_METRICS)
      : ["off", "temp", "watts", "lease"]
    for (const metric of metrics) {
      referencedKeys.add(`metric.${metric}`)
    }
  }
  if (/["']knob\.["']\s*\+|`knob\.\$\{/.test(combinedNoComments)) {
    const knobs = Model.ALLOWED_LEASE_KNOBS
      ? Object.keys(Model.ALLOWED_LEASE_KNOBS)
      : KNOWN_LEASE_KNOBS
    for (const knob of knobs) {
      referencedKeys.add(`knob.${knob}`)
    }
    referencedKeys.add("knob.preset")
  }
  if (/["']chart\.["']\s*\+|`chart\.\$\{/.test(combinedNoComments)) {
    for (const series of ["watts", "temp", "fans", "dgpu"]) {
      referencedKeys.add(`chart.${series}`)
    }
  }
  if (/["']ttl\.["']\s*\+|`ttl\.\$\{/.test(combinedNoComments)) {
    for (const bucket of ["permanent", "m15", "m30", "h1"]) {
      referencedKeys.add(`ttl.${bucket}`)
    }
  }

  const missingKeys = [...referencedKeys].filter((k) => !Object.hasOwn(enCatalog, k)).sort()
  const unusedKeys = Object.keys(enCatalog).filter((k) => !referencedKeys.has(k)).sort()

  assert.deepEqual(missingKeys, [], `missing i18n/en.json keys: ${missingKeys.join(", ")}`)
  assert.deepEqual(unusedKeys, [], `unused i18n/en.json keys: ${unusedKeys.join(", ")}`)

  // Validate every shipped locale file in i18n/.
  const localeFiles = fs.readdirSync(i18nDir).filter((f) => f.endsWith(".json"))
  assert.ok(localeFiles.includes("en.json"), "i18n/en.json must exist")

  for (const file of localeFiles) {
    const catalog = JSON.parse(fs.readFileSync(path.join(i18nDir, file), "utf8"))
    assert.equal(typeof catalog, "object")
    assert.equal(Array.isArray(catalog), false)
    for (const [key, val] of Object.entries(catalog)) {
      assert.ok(Object.hasOwn(enCatalog, key), `${file} has unknown key '${key}'`)
      const enIsPlural = typeof enCatalog[key] === "object"
      if (enIsPlural) {
        assert.equal(typeof val, "object", `${file}:${key} must be a plural object`)
        assert.notEqual(val, null, `${file}:${key} must not be null`)
        assert.equal(Array.isArray(val), false, `${file}:${key} must not be an array`)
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
