import Cocoa
import Darwin
import QuartzCore

// CCUsageBar (versión propia) — icono en la barra de menú que corre /usage
// de Claude Code en una pseudo-terminal oculta y muestra el resultado real.
// Sin binarios de terceros: se compila localmente con swiftc.

struct TermCell {
    var char: Character = " "
    var fg: (UInt8, UInt8, UInt8)? = nil
    var bold: Bool = false
    var dim: Bool = false
}

final class TerminalGrid {
    let width: Int
    let height: Int
    var cells: [[TermCell]]
    var cursorRow = 0
    var cursorCol = 0
    var curFg: (UInt8, UInt8, UInt8)? = nil
    var curBold = false
    var curDim = false

    init(width: Int = 80, height: Int = 44) {
        self.width = width
        self.height = height
        cells = Array(repeating: Array(repeating: TermCell(), count: width), count: height)
    }

    func reset() {
        cells = Array(repeating: Array(repeating: TermCell(), count: width), count: height)
        cursorRow = 0
        cursorCol = 0
    }

    private func put(_ c: Unicode.Scalar) {
        if cursorCol >= width {
            cursorCol = 0
            cursorRow += 1
        }
        guard cursorRow >= 0, cursorRow < height, cursorCol >= 0, cursorCol < width else {
            cursorCol += 1
            return
        }
        cells[cursorRow][cursorCol] = TermCell(char: Character(c), fg: curFg, bold: curBold, dim: curDim)
        cursorCol += 1
    }

    private func eraseLine(_ mode: Int) {
        guard cursorRow >= 0, cursorRow < height else { return }
        switch mode {
        case 1:
            let upper = min(cursorCol, width - 1)
            if upper >= 0 {
                for c in 0...upper { cells[cursorRow][c] = TermCell() }
            }
        case 2:
            cells[cursorRow] = Array(repeating: TermCell(), count: width)
        default:
            if cursorCol < width {
                for c in cursorCol..<width { cells[cursorRow][c] = TermCell() }
            }
        }
    }

    func feed(_ text: String) {
        // OJO: iterar por Character fusiona "\r\n" en un solo grapheme cluster
        // en Swift, lo que rompe la detección de salto de línea. Por eso se
        // itera a nivel de Unicode.Scalar, donde CR y LF siempre son distintos.
        let chars = Array(text.unicodeScalars)
        func isDigit(_ s: Unicode.Scalar) -> Bool { s.value >= 48 && s.value <= 57 }

        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\u{1B}" {
                if i + 1 < chars.count && chars[i + 1] == "[" {
                    var j = i + 2
                    var isPrivate = false
                    // El byte de marcador privado (uno de ?<=>) siempre va primero
                    // si está presente (ECMA-48). Antes solo se reconocía "?", así
                    // que respuestas como "\x1b[>0q" dejaban "0q" como texto suelto.
                    if j < chars.count, chars[j] == "?" || chars[j] == "<" || chars[j] == "=" || chars[j] == ">" {
                        isPrivate = true
                        j += 1
                    }
                    var paramStr = ""
                    while j < chars.count, isDigit(chars[j]) || chars[j] == ";" {
                        paramStr.unicodeScalars.append(chars[j])
                        j += 1
                    }
                    if j < chars.count {
                        let final = Character(chars[j])
                        let params = paramStr.split(separator: ";").map { Int($0) ?? 0 }
                        applyCSI(final: final, params: params, isPrivate: isPrivate)
                        i = j + 1
                        continue
                    } else {
                        i = j
                        continue
                    }
                } else if i + 1 < chars.count && chars[i + 1] == "]" {
                    var j = i + 2
                    while j < chars.count && chars[j] != "\u{07}" {
                        if chars[j] == "\u{1B}" && j + 1 < chars.count && chars[j + 1] == "\\" {
                            j += 1
                            break
                        }
                        j += 1
                    }
                    i = j + 1
                    continue
                } else if i + 1 < chars.count {
                    i += 2
                    continue
                } else {
                    i += 1
                    continue
                }
            } else if c == "\r" {
                cursorCol = 0
                i += 1
            } else if c == "\n" {
                cursorRow += 1
                i += 1
            } else if c == "\u{08}" {
                cursorCol = max(0, cursorCol - 1)
                i += 1
            } else if c == "\u{07}" {
                i += 1
            } else {
                put(c)
                i += 1
            }
        }
    }

    private func applyCSI(final: Character, params: [Int], isPrivate: Bool) {
        let p1 = params.first ?? 0
        switch final {
        case "G":
            cursorCol = max(0, (p1 == 0 ? 1 : p1) - 1)
        case "H", "f":
            let row = params.count > 0 ? params[0] : 1
            let col = params.count > 1 ? params[1] : 1
            cursorRow = max(0, (row == 0 ? 1 : row) - 1)
            cursorCol = max(0, (col == 0 ? 1 : col) - 1)
        case "A":
            cursorRow = max(0, cursorRow - (p1 == 0 ? 1 : p1))
        case "B":
            cursorRow = min(height - 1, cursorRow + (p1 == 0 ? 1 : p1))
        case "C":
            cursorCol = min(width - 1, cursorCol + (p1 == 0 ? 1 : p1))
        case "D":
            cursorCol = max(0, cursorCol - (p1 == 0 ? 1 : p1))
        case "K":
            eraseLine(p1)
        case "J":
            if p1 == 2 || p1 == 3 { reset() }
        case "h":
            if isPrivate && params.first == 1049 { reset() }
        case "l":
            break
        case "m":
            applySGR(params)
        default:
            break
        }
    }

    private func applySGR(_ params: [Int]) {
        if params.isEmpty { curFg = nil; curBold = false; curDim = false; return }
        var i = 0
        while i < params.count {
            let code = params[i]
            switch code {
            case 0: curFg = nil; curBold = false; curDim = false
            case 1: curBold = true
            case 2: curDim = true
            case 22: curBold = false; curDim = false
            case 39: curFg = nil
            case 38:
                if i + 4 < params.count, params[i + 1] == 2 {
                    curFg = (UInt8(clamping: params[i + 2]), UInt8(clamping: params[i + 3]), UInt8(clamping: params[i + 4]))
                    i += 4
                }
            case 48:
                if i + 4 < params.count, params[i + 1] == 2 {
                    i += 4
                }
            default:
                break
            }
            i += 1
        }
    }

    func renderPlainText(trimTrailingBlankLines: Bool = true) -> String {
        var lines: [String] = []
        for row in cells {
            var s = ""
            for cell in row { s.append(cell.char) }
            while s.hasSuffix(" ") { s.removeLast() }
            lines.append(s)
        }
        if trimTrailingBlankLines {
            while let last = lines.last, last.isEmpty { lines.removeLast() }
        }
        return lines.joined(separator: "\n")
    }
}

func resolveClaudePath() -> String {
    let candidates = [
        "\(NSHomeDirectory())/.local/bin/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
    ]
    for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
        return path
    }
    // Fallback: preguntarle al shell de login del usuario (respeta PATH de .zshrc)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-lic", "command -v claude"]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        // El .zshrc puede imprimir cosas: sirve solo una línea que sea un ejecutable.
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        if let found = lines.reversed().first(where: { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
    } catch {}
    return candidates[0]
}

final class UsageFetcher {
    let claudePath: String
    init(claudePath: String) { self.claudePath = claudePath }

    // Corre `claude`, acepta el diálogo de "trust folder" si aparece,
    // manda /usage, espera a que la pantalla se estabilice y devuelve
    // el texto reconstruido de la pantalla final.
    // Si falla, reintenta una vez; si el claude instalado no conoce
    // --safe-mode (versión vieja), el reintento va sin esa opción.
    func fetch(safeMode: Bool = true, retries: Int = 1, completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var master: Int32 = 0
            var slave: Int32 = 0
            var winSize = winsize(ws_row: 60, ws_col: 110, ws_xpixel: 0, ws_ypixel: 0)
            guard openpty(&master, &slave, nil, nil, &winSize) == 0 else {
                DispatchQueue.main.async { completion(.failure(NSError(domain: "CCUsageBar", code: 1, userInfo: [NSLocalizedDescriptionKey: "openpty falló"]))) }
                return
            }
            let masterHandle = FileHandle(fileDescriptor: master, closeOnDealloc: false)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: self.claudePath)
            process.arguments = (safeMode ? ["--safe-mode"] : []) + ["--strict-mcp-config", "--permission-mode", "default"]  // sin mods/plugins/conectores: un panel puede tapar el prompt
            // Carpeta propia y vacía: el "trust this folder" solo se acepta aquí.
            let workspace = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/CCUsageBar/workspace")
            try? FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            process.currentDirectoryURL = workspace
            var env = ProcessInfo.processInfo.environment
            env["TERM"] = "xterm-256color"
            env["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"  // no llenar el historial cada 5 min
            // Lanzada al iniciar sesión, el PATH es mínimo (claude por npm necesita node).
            let claudeDir = (self.claudePath as NSString).deletingLastPathComponent
            env["PATH"] = [claudeDir, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
            process.environment = env
            process.standardInput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
            process.standardOutput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
            process.standardError = FileHandle(fileDescriptor: slave, closeOnDealloc: false)

            var collected = Data()
            let lock = NSLock()
            masterHandle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }  // EOF: evita bucle de lecturas vacías
                lock.lock(); collected.append(data); lock.unlock()
            }

            do {
                try process.run()
            } catch {
                close(slave)
                close(master)
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            close(slave)

            func bufferString() -> String {
                lock.lock(); defer { lock.unlock() }
                return String(decoding: collected, as: UTF8.self)
            }
            func bufferSize() -> Int {
                lock.lock(); defer { lock.unlock() }
                return collected.count
            }

            var trustSent = false
            var usageSent = false
            var lastSize = -1
            var lastChange = Date()
            let start = Date()
            let timeout: TimeInterval = 30

            while Date().timeIntervalSince(start) < timeout {
                Thread.sleep(forTimeInterval: 0.25)
                let raw0 = bufferString()
                let previewGrid = TerminalGrid(width: 110, height: 60)
                previewGrid.feed(raw0)
                let text = previewGrid.renderPlainText(trimTrailingBlankLines: false)

                if !trustSent && text.contains("trust this folder") {
                    _ = Darwin.write(master, "\r", 1)
                    trustSent = true
                    continue
                }
                // El cuadro de entrada: una línea "───" y debajo "❯" (no un menú numerado).
                let promptBox = text.range(of: "─{10,}\\n❯(?!\\s*\\d)", options: .regularExpression) != nil
                if !usageSent && (promptBox || text.contains("? for shortcuts") || text.contains("mode on") || text.contains("Try \"") || text.contains("auto mode on") || text.contains("Try \"create") || text.contains("/effort")) {
                    Thread.sleep(forTimeInterval: 0.3)
                    _ = Darwin.write(master, "/usage\r", 7)
                    usageSent = true
                    continue
                }
                if !process.isRunning { break }
                if usageSent {
                    let size = bufferSize()
                    if size != lastSize {
                        lastSize = size
                        lastChange = Date()
                    } else if Date().timeIntervalSince(lastChange) > 1.4 {
                        // /usage ahora carga en dos fases ("Refreshing…" y luego
                        // "Scanning local sessions…"). Solo se da por terminado
                        // cuando ya hay porcentajes y ninguna fase sigue cargando.
                        let g = TerminalGrid(width: 110, height: 60)
                        g.feed(bufferString())
                        let t = g.renderPlainText()
                        if t.contains("% used") && !t.contains("Refreshing") && !t.contains("Scanning") { break }
                    }
                }
            }

            masterHandle.readabilityHandler = nil
            process.terminate()
            Thread.sleep(forTimeInterval: 0.2)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            close(master)

            let raw = bufferString()
            let grid = TerminalGrid(width: 110, height: 60)
            grid.feed(raw)
            let rendered = grid.renderPlainText()

            DispatchQueue.main.async {
                let ok = usageSent && rendered.contains("% used")
                if !ok && retries > 0 {
                    self.fetch(safeMode: safeMode && !rendered.contains("unknown option"), retries: retries - 1, completion: completion)
                } else if !usageSent || rendered.isEmpty {
                    completion(.failure(NSError(domain: "CCUsageBar", code: 2, userInfo: [NSLocalizedDescriptionKey: "No se pudo leer /usage a tiempo. Abre claude en la Terminal y comprueba que hayas iniciado sesión."])))
                } else {
                    completion(.success(rendered))
                }
            }
        }
    }
}

// MARK: - Datos y traducción

struct UsageSection {
    let title: String
    let percent: Int
    let resetDate: Date?
    let resetText: String
}

struct UsageData {
    let sections: [UsageSection]
    let footer: [String]
    let contributors: [(percent: Int, tip: String)]
    let credits: String?
    let fetchedAt: Date
}

func regexGroups(_ pattern: String, _ text: String) -> [String]? {
    guard let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
    return (0..<m.numberOfRanges).map { i in
        Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
    }
}

// "Resets 11pm (America/Tegucigalpa) · …"  o  "Resets Dec 21 at 2:59am (…)"
func parseResetDate(_ text: String, now: Date = Date()) -> Date? {
    let pattern = "Resets (?:([A-Z][a-z]{2}) (\\d{1,2})(?:, \\d{4})?(?: at|,)? )?(\\d{1,2})(?::(\\d{2}))?(am|pm)(?: \\(([^)]+)\\))?"
    guard let g = regexGroups(pattern, text), var hour = Int(g[3]) else { return nil }
    hour %= 12
    if g[5] == "pm" { hour += 12 }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: g[6]) ?? .current
    var comps = cal.dateComponents([.year, .month, .day], from: now)
    comps.hour = hour
    comps.minute = Int(g[4]) ?? 0
    let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    if let m = months.firstIndex(of: g[1]), let day = Int(g[2]) {
        comps.month = m + 1
        comps.day = day
        guard let date = cal.date(from: comps) else { return nil }
        return date < now.addingTimeInterval(-86400) ? cal.date(byAdding: .year, value: 1, to: date) : date
    }
    guard let date = cal.date(from: comps) else { return nil }
    return date < now ? cal.date(byAdding: .day, value: 1, to: date) : date
}

func countdownText(to date: Date) -> String {
    let minutes = Int((date.timeIntervalSinceNow / 60).rounded(.up))
    if minutes <= 0 { return "Reiniciando…" }
    if minutes < 60 { return "Se reinicia en \(minutes) min" }
    if minutes < 1440 { return "Se reinicia en \(minutes / 60) h \(minutes % 60) min" }
    return "Se reinicia en \(minutes / 1440) d \((minutes % 1440) / 60) h"
}

func spanishTitle(_ raw: String) -> String {
    let title = raw.components(separatedBy: " · ")[0]  // quita promos tipo "· 2x"
    if title == "Current session" { return "Sesión actual" }
    if title == "Current week (all models)" { return "Semana (todos)" }
    if let g = regexGroups("^Current week \\((.+?)(?: only)?\\)$", title) { return "Semana (\(g[1]))" }
    return title
}

func spanishTip(_ tip: String) -> String {
    let rules: [(String, String)] = [
        ("^Start fresh when you switch tasks.*", "Empieza de cero al cambiar de tarea · /clear"),
        ("^Turn off MCP servers you don't use · (\\S+) tokens per request", "Apaga conectores que no uses · $1 tokens por petición"),
        ("^Run (\\S+) on a cheaper model", "Usa $1 con un modelo más barato"),
        ("^Ask (\\S+) for less · up to (\\S+) tokens, (\\d+) times?", "Pide menos a $1 · hasta $2 tokens, $3 veces"),
        ("^Compact before you step away.*", "Compacta antes de ausentarte · /compact"),
    ]
    for (pattern, template) in rules {
        if tip.range(of: pattern, options: .regularExpression) != nil {
            return tip.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
    }
    return tip
}

func spanishCredits(_ line: String) -> String {
    if line.hasPrefix("Usage credits are off") { return "Créditos de uso: desactivados" }
    if line.hasPrefix("Usage credits are on") { return "Créditos de uso: activados" }
    return line
}

func extractPercent(_ line: String) -> Int? {
    guard let range = line.range(of: "% used") else { return nil }
    let before = line[..<range.lowerBound]
    let digits = before.reversed().prefix(while: { $0.isNumber })
    guard !digits.isEmpty else { return nil }
    return Int(String(digits.reversed()))
}

func parseUsageSections(_ text: String) -> [UsageSection] {
    let lines = text.components(separatedBy: "\n")
    var sections: [UsageSection] = []
    for i in 0..<lines.count {
        guard let percent = extractPercent(lines[i]) else { continue }

        var title = ""
        var t = i - 1
        while t >= 0 {
            let candidate = lines[t].trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty { title = candidate; break }
            t -= 1
        }

        var resetText = ""
        var r = i + 1
        while r < lines.count {
            let candidate = lines[r].trimmingCharacters(in: .whitespaces)
            if candidate.isEmpty { r += 1; continue }
            if candidate.hasPrefix("Resets") { resetText = candidate }
            break
        }

        sections.append(UsageSection(title: spanishTitle(title), percent: percent,
                                     resetDate: parseResetDate(resetText), resetText: resetText))
    }
    return sections
}

func parseFooterLines(_ text: String) -> [String] {
    text.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.lowercased().contains("promo") }
}

// Tips de "What's contributing to your usage?" (líneas "77%  Start fresh…").
func parseContributors(_ text: String) -> [(percent: Int, tip: String)] {
    var out: [(Int, String)] = []
    for raw in text.components(separatedBy: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard let pct = line.firstIndex(of: "%"),
              let n = Int(line[..<pct]), !line.contains("used") else { continue }
        let tip = line[line.index(after: pct)...].trimmingCharacters(in: .whitespaces)
        if !tip.isEmpty { out.append((n, spanishTip(tip))) }
    }
    return out
}

// Estado de "Usage credits" (apagado/encendido) — la línea siguiente al título.
func parseCreditsLine(_ text: String) -> String? {
    let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let i = lines.lastIndex(of: "Usage credits"), i + 1 < lines.count, !lines[i + 1].isEmpty else { return nil }
    return spanishCredits(lines[i + 1])
}

// MARK: - Avisos

let prefs = UserDefaults(suiteName: "ccusagebar.prefs") ?? .standard

func notify(_ title: String, _ body: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    // El texto va como argumento, nunca dentro del script.
    p.arguments = ["-e", "on run argv", "-e", "display notification (item 2 of argv) with title (item 1 of argv)", "-e", "end run", title, body]
    try? p.run()
}

// Un aviso por evento: cruzar 80% o 95%, y el reinicio del límite.
func checkAlerts(_ sections: [UsageSection], send: (String, String) -> Void = notify) {
    for s in sections {
        let lastKey = "last.\(s.title)", levelKey = "level.\(s.title)"
        let last = prefs.object(forKey: lastKey) as? Int
        var alerted = prefs.integer(forKey: levelKey)
        let level = s.percent >= 95 ? 95 : (s.percent >= 80 ? 80 : 0)
        if let last = last, s.percent < last, s.percent < 5 || last - s.percent >= 10 {
            send("Claude: límite reiniciado", "\(s.title): ahora en \(s.percent)%")
            alerted = 0
        }
        if level > alerted {
            send("Claude: \(s.percent)% usado", "\(s.title) pasó el \(level)%")
        }
        prefs.set(level, forKey: levelKey)
        prefs.set(s.percent, forKey: lastKey)
    }
}

// MARK: - Vistas

func tintColor(for percent: Int) -> NSColor {
    switch percent {
    case ..<60: return .systemGreen
    case 60..<85: return .systemOrange
    default: return .systemRed
    }
}

// Mini barra de color para la barra de menú.
func statusImage(percent: Int) -> NSImage {
    let image = NSImage(size: NSSize(width: 26, height: 10), flipped: false) { rect in
        let box = rect.insetBy(dx: 0, dy: 1)
        NSColor.systemGray.withAlphaComponent(0.4).setFill()
        NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3).fill()
        let w = box.width * CGFloat(max(0, min(100, percent))) / 100
        if w > 0 {
            tintColor(for: percent).setFill()
            NSBezierPath(roundedRect: NSRect(x: box.minX, y: box.minY, width: max(w, 3), height: box.height), xRadius: 3, yRadius: 3).fill()
        }
        return true
    }
    image.isTemplate = false
    return image
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class CardView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

final class PercentBarView: NSView {
    var percent: CGFloat = 0 { didSet { needsDisplay = true } }
    var tint: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()

        let fillWidth = bounds.width * (max(0, min(100, percent)) / 100.0)
        if fillWidth > 0.5 {
            tint.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: fillWidth, height: bounds.height),
                         xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
    }
}

final class ClosureButton: NSButton {
    var onTap: (() -> Void)?
    // Se difiere: cambiar la vista dentro de la acción del propio botón
    // confunde a AppKit y cierra el popover.
    @objc func fire() { let tap = onTap; DispatchQueue.main.async { tap?() } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

func makeLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, align: NSTextAlignment = .left) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = NSFont.systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.alignment = align
    l.lineBreakMode = .byTruncatingTail
    return l
}

@discardableResult
func addWrapping(_ text: String, to container: NSView, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat, color: NSColor) -> CGFloat {
    let l = NSTextField(wrappingLabelWithString: text)
    l.isSelectable = false
    l.font = .systemFont(ofSize: size)
    l.textColor = color
    let height = l.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude)).height
    l.frame = NSRect(x: x, y: y, width: width, height: height)
    container.addSubview(l)
    return height
}

struct PanelState {
    var data: UsageData?
    var error: String?
    var fetching: Bool
    var compact: Bool
    var floating: Bool
}

struct PanelActions {
    var refresh: () -> Void = {}
    var toggleSize: () -> Void = {}
    var toggleFloating: () -> Void = {}
}

func buildPanel(_ state: PanelState, actions: PanelActions) -> NSView {
    let width: CGFloat = state.compact ? 220 : 300
    let pad: CGFloat = 14
    let inner = width - pad * 2
    let container = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: 0))
    var y: CGFloat = state.floating ? 26 : 12   // espacio para el botón de cerrar

    let title = makeLabel(state.compact ? "Claude" : "Uso de Claude", size: 13, weight: .semibold)
    title.frame = NSRect(x: pad, y: y, width: inner - 70, height: 18)
    container.addSubview(title)

    func button(_ symbol: String, _ help: String, slot: Int, _ tap: @escaping () -> Void) {
        let b = ClosureButton(frame: NSRect(x: width - pad - 18 - CGFloat(slot) * 24, y: y, width: 18, height: 18))
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        b.toolTip = help
        b.isBordered = false
        b.imageScaling = .scaleProportionallyDown
        b.onTap = tap
        b.target = b
        b.action = #selector(ClosureButton.fire)
        container.addSubview(b)
    }
    button(state.floating ? "pin.slash" : "pin", state.floating ? "Volver a la barra" : "Panel flotante", slot: 0, actions.toggleFloating)
    button(state.compact ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
           state.compact ? "Modo grande" : "Modo pequeño", slot: 1, actions.toggleSize)
    if state.fetching {
        let spinner = NSProgressIndicator(frame: NSRect(x: width - pad - 66, y: y + 1, width: 16, height: 16))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        container.addSubview(spinner)
    } else {
        button("arrow.clockwise", "Actualizar", slot: 2, actions.refresh)
    }
    y += 20

    var subtitle = state.fetching ? "Actualizando…" : ""
    if let data = state.data, !state.fetching {
        let df = DateFormatter()
        df.locale = Locale(identifier: "es_HN")
        df.timeStyle = .short
        subtitle = "Actualizado \(df.string(from: data.fetchedAt))"
        if state.error != nil { subtitle = "Sin actualizar desde \(df.string(from: data.fetchedAt))" }
    }
    let sub = makeLabel(subtitle, size: 10, color: .secondaryLabelColor)
    sub.frame = NSRect(x: pad, y: y, width: inner, height: 14)
    container.addSubview(sub)
    y += 20

    guard let data = state.data, !data.sections.isEmpty else {
        let message = state.error ?? (state.fetching ? "Cargando uso…" : "Sin datos todavía.")
        y += addWrapping(message, to: container, x: pad, y: y, width: inner, size: 12, color: .secondaryLabelColor)
        container.frame.size.height = y + 16
        return container
    }

    for s in data.sections {
        if state.compact {
            let name = makeLabel(s.title, size: 11, color: .secondaryLabelColor)
            name.frame = NSRect(x: pad, y: y, width: inner - 40, height: 14)
            container.addSubview(name)
            let pct = makeLabel("\(s.percent)%", size: 11, weight: .bold, align: .right)
            pct.frame = NSRect(x: width - pad - 40, y: y, width: 40, height: 14)
            container.addSubview(pct)
            y += 17
            let bar = PercentBarView(frame: NSRect(x: pad, y: y, width: inner, height: 5))
            bar.percent = CGFloat(s.percent)
            bar.tint = tintColor(for: s.percent)
            container.addSubview(bar)
            y += 13
        } else {
            let hasReset = !s.resetText.isEmpty
            let card = CardView(frame: NSRect(x: pad - 4, y: y, width: inner + 8, height: hasReset ? 76 : 58))
            let cw = card.frame.width - 24
            let name = makeLabel(s.title, size: 12, weight: .medium)
            name.frame = NSRect(x: 12, y: 14, width: cw - 80, height: 16)
            card.addSubview(name)
            let pct = makeLabel("\(s.percent)%", size: 22, weight: .bold, align: .right)
            pct.frame = NSRect(x: 12 + cw - 80, y: 7, width: 80, height: 28)
            card.addSubview(pct)
            let bar = PercentBarView(frame: NSRect(x: 12, y: 40, width: cw, height: 8))
            bar.percent = CGFloat(s.percent)
            bar.tint = tintColor(for: s.percent)
            card.addSubview(bar)
            if hasReset {
                let reset = makeLabel(s.resetDate.map(countdownText(to:)) ?? s.resetText, size: 10, color: .secondaryLabelColor)
                reset.frame = NSRect(x: 12, y: 54, width: cw, height: 14)
                card.addSubview(reset)
            }
            container.addSubview(card)
            y += card.frame.height + 8
        }
    }

    if !state.compact {
        if !data.contributors.isEmpty {
            y += 4
            let t = makeLabel("Qué consume tu uso (últimas 24 h)", size: 11, weight: .medium)
            t.frame = NSRect(x: pad, y: y, width: inner, height: 14)
            container.addSubview(t)
            y += 18
            for c in data.contributors {
                y += addWrapping("\(c.percent)%  \(c.tip)", to: container, x: pad, y: y, width: inner, size: 10, color: .secondaryLabelColor) + 4
            }
        }
        for line in [data.credits].compactMap({ $0 }) + data.footer {
            y += 4
            y += addWrapping(line, to: container, x: pad, y: y, width: inner, size: 10, color: .tertiaryLabelColor)
        }
    }

    container.frame.size.height = y + 10
    return container
}

// MARK: - AppDelegate

let refreshInterval: TimeInterval = 300

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var panel: NSPanel!
    var claudePath = ""
    var data: UsageData?
    var lastError: String?
    var isFetching = false
    var timers: [Timer] = []

    var compact: Bool {
        get { prefs.bool(forKey: "compact") }
        set { prefs.set(newValue, forKey: "compact") }
    }
    var floating: Bool {
        get { prefs.bool(forKey: "floating") }
        set { prefs.set(newValue, forKey: "floating") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        claudePath = resolveClaudePath()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "CCUsageBar"   // recuerda dónde lo movió el usuario
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: "Uso de Claude")
            button.imagePosition = .imageLeft
            if button.image == nil { button.title = "Claude" }
            button.action = #selector(statusClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self

        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                        styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
                        backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self

        if floating { showPanel() }
        refresh()

        let auto = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in self?.refresh() }
        auto.tolerance = 30
        // Solo redibuja la cuenta regresiva si hay algo a la vista.
        let tick = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.render() }
        timers = [auto, tick]
        timers.forEach { RunLoop.main.add($0, forMode: .common) }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self?.refresh() }
        }
    }

    func refresh() {
        guard !isFetching else { return }
        isFetching = true
        render()
        UsageFetcher(claudePath: claudePath).fetch { [weak self] result in
            self?.handle(result)
        }
    }

    func handle(_ result: Result<String, Error>) {
        isFetching = false
        switch result {
        case .success(let text):
            let sections = parseUsageSections(text)
            if sections.isEmpty {
                lastError = "No se reconoció la respuesta de /usage."
            } else {
                lastError = nil
                data = UsageData(sections: sections, footer: parseFooterLines(text),
                                 contributors: parseContributors(text), credits: parseCreditsLine(text), fetchedAt: Date())
                statusItem.button?.image = statusImage(percent: sections[0].percent)
                statusItem.button?.title = " \(sections[0].percent)%"
                checkAlerts(sections)
            }
        case .failure(let error):
            lastError = "No se pudo obtener el uso.\n\n\(error.localizedDescription)"
        }
        render()
    }

    func makeView() -> NSView {
        let state = PanelState(data: data, error: lastError, fetching: isFetching, compact: compact, floating: floating)
        return buildPanel(state, actions: PanelActions(
            refresh: { [weak self] in self?.refresh() },
            toggleSize: { [weak self] in self?.toggleSize() },
            toggleFloating: { [weak self] in self?.toggleFloating() }))
    }

    func render() {
        if floating && panel.isVisible {
            // Se conserva la esquina superior izquierda al cambiar de tamaño.
            place(makeView(), left: panel.frame.minX, top: panel.frame.maxY)
        } else if popover.isShown {
            setPopoverContent(makeView())
        }
    }

    func setPopoverContent(_ view: NSView) {
        let size = view.frame.size
        let vc = NSViewController()
        vc.view = view
        popover.contentViewController = vc
        popover.contentSize = size
    }

    func place(_ view: NSView, left: CGFloat, top: CGFloat) {
        // El tamaño se toma antes: al asignar contentView, la ventana lo pisa.
        let size = view.frame.size
        panel.contentView = view
        panel.setFrame(NSRect(x: left, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    func showPanel() {
        let view = makeView()
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var left = screen.maxX - view.frame.width - 20, top = screen.maxY - 20
        if prefs.object(forKey: "panelLeft") != nil {
            left = CGFloat(prefs.double(forKey: "panelLeft"))
            top = CGFloat(prefs.double(forKey: "panelTop"))
        }
        // Si la posición guardada quedó fuera (monitor desconectado), volver a la vista.
        if !NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: left + 40, y: top - 40)) }) {
            left = screen.maxX - view.frame.width - 20
            top = screen.maxY - 20
        }
        place(view, left: left, top: top)
        panel.orderFrontRegardless()
    }

    func toggleSize() {
        compact.toggle()
        render()
    }

    func toggleFloating() {
        if floating {
            floating = false
            panel.orderOut(nil)
        } else {
            floating = true
            popover.performClose(nil)
            showPanel()
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard floating else { return }
        prefs.set(Double(panel.frame.minX), forKey: "panelLeft")
        prefs.set(Double(panel.frame.maxY), forKey: "panelTop")
    }

    func windowWillClose(_ notification: Notification) { floating = false }

    // Arrastrar el popover fuera de la barra lo convierte en panel flotante.
    func popoverShouldDetach(_ popover: NSPopover) -> Bool { true }

    func detachableWindow(for popover: NSPopover) -> NSWindow? {
        floating = true
        place(makeView(), left: panel.frame.minX, top: panel.frame.maxY)
        return panel
    }

    // Clic derecho (o ctrl+clic) → menú; clic normal → panel.
    @objc func statusClicked(_ sender: Any?) {
        if let e = NSApp.currentEvent, e.type == .rightMouseUp || e.modifierFlags.contains(.control) {
            let menu = NSMenu()
            func item(_ title: String, _ action: Selector) {
                let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
                i.target = self
                menu.addItem(i)
            }
            item("Actualizar ahora", #selector(menuRefresh))
            item(compact ? "Modo grande" : "Modo pequeño", #selector(menuSize))
            item(floating ? "Volver a la barra" : "Panel flotante", #selector(menuFloating))
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Salir de CCUsageBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        guard let button = statusItem.button else { return }
        if floating {
            showPanel()
        } else if popover.isShown {
            popover.performClose(sender)
            return
        } else {
            setPopoverContent(makeView())
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        // Se muestra lo último al instante y se actualiza si ya está viejo.
        if data.map({ Date().timeIntervalSince($0.fetchedAt) > 60 }) ?? true { refresh() }
    }

    @objc func menuRefresh() { refresh() }
    @objc func menuSize() { toggleSize() }
    @objc func menuFloating() { toggleFloating() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
