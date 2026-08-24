import Cocoa
import Darwin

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
        if let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return s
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
    func fetch(completion: @escaping (Result<String, Error>) -> Void) {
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
            process.arguments = []
            var env = ProcessInfo.processInfo.environment
            env["TERM"] = "xterm-256color"
            process.environment = env
            process.standardInput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
            process.standardOutput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
            process.standardError = FileHandle(fileDescriptor: slave, closeOnDealloc: false)

            var collected = Data()
            let lock = NSLock()
            masterHandle.readabilityHandler = { handle in
                let data = handle.availableData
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
                return String(data: collected, encoding: .utf8) ?? ""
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
            let timeout: TimeInterval = 20

            while Date().timeIntervalSince(start) < timeout {
                Thread.sleep(forTimeInterval: 0.25)
                let raw0 = bufferString()
                let previewGrid = TerminalGrid(width: 110, height: 60)
                previewGrid.feed(raw0)
                let text = previewGrid.renderPlainText(trimTrailingBlankLines: false)

                if !trustSent && text.contains("trust this folder") {
                    masterHandle.write("\r".data(using: .utf8)!)
                    trustSent = true
                    continue
                }
                if !usageSent && (text.contains("auto mode on") || text.contains("Try \"create") || text.contains("/effort")) {
                    Thread.sleep(forTimeInterval: 0.3)
                    masterHandle.write("/usage\r".data(using: .utf8)!)
                    usageSent = true
                    continue
                }
                if usageSent {
                    let size = bufferSize()
                    if size != lastSize {
                        lastSize = size
                        lastChange = Date()
                    } else if Date().timeIntervalSince(lastChange) > 1.4 {
                        break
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
                if !usageSent || rendered.isEmpty {
                    completion(.failure(NSError(domain: "CCUsageBar", code: 2, userInfo: [NSLocalizedDescriptionKey: "No se pudo leer /usage a tiempo."])))
                } else {
                    completion(.success(rendered))
                }
            }
        }
    }
}

// MARK: - Presentación bonita del /usage (parseo + tarjetas con barra de progreso)

struct UsageSection {
    let title: String
    let percent: Int
    let resetText: String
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

        sections.append(UsageSection(title: title, percent: percent, resetText: resetText))
    }
    return sections
}

func parseFooterLines(_ text: String) -> [String] {
    text.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.lowercased().contains("promo") }
}

func tintColor(for percent: Int) -> NSColor {
    switch percent {
    case ..<60: return .systemGreen
    case 60..<85: return .systemOrange
    default: return .systemRed
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class PercentBarView: NSView {
    var percent: CGFloat = 0 { didSet { needsDisplay = true } }
    var tint: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        track.fill()

        let clamped = max(0, min(100, percent))
        let fillWidth = bounds.width * (clamped / 100.0)
        if fillWidth > 0.5 {
            let fillRect = NSRect(x: 0, y: 0, width: fillWidth, height: bounds.height)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            tint.setFill()
            fillPath.fill()
        }
    }
}

func makeLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, align: NSTextAlignment = .left) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = NSFont.systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.alignment = align
    return l
}

let usagePopoverWidth: CGFloat = 240
let usagePopoverPadding: CGFloat = 16

func buildHeader(into container: NSView, updated: String) -> CGFloat {
    let innerWidth = usagePopoverWidth - usagePopoverPadding * 2
    var y: CGFloat = 16

    let title = makeLabel("Uso de Claude Code", size: 13, weight: .semibold)
    title.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 18)
    container.addSubview(title)
    y += 18

    if !updated.isEmpty {
        let updatedLabel = makeLabel(updated, size: 10, color: .secondaryLabelColor)
        updatedLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 14)
        container.addSubview(updatedLabel)
        y += 16
    }
    y += 8

    let divider = NSBox(frame: NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 1))
    divider.boxType = .separator
    container.addSubview(divider)
    y += 14

    return y
}

func buildMessageView(_ text: String) -> NSView {
    let innerWidth = usagePopoverWidth - usagePopoverPadding * 2
    let container = FlippedView(frame: NSRect(x: 0, y: 0, width: usagePopoverWidth, height: 0))
    var y = buildHeader(into: container, updated: "")

    let msg = NSTextField(wrappingLabelWithString: text)
    msg.font = .systemFont(ofSize: 12)
    msg.textColor = .secondaryLabelColor
    msg.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 0)
    msg.sizeToFit()
    msg.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: msg.frame.height)
    container.addSubview(msg)
    y += msg.frame.height + 16

    container.frame.size.height = y
    return container
}

func buildUsageView(sections: [UsageSection], footerLines: [String], updated: String) -> NSView {
    let innerWidth = usagePopoverWidth - usagePopoverPadding * 2
    let container = FlippedView(frame: NSRect(x: 0, y: 0, width: usagePopoverWidth, height: 0))
    var y = buildHeader(into: container, updated: updated)

    for section in sections {
        let titleLabel = makeLabel(section.title, size: 12, weight: .medium)
        titleLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 16)
        container.addSubview(titleLabel)
        y += 20

        let bar = PercentBarView(frame: NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 8))
        bar.percent = CGFloat(section.percent)
        bar.tint = tintColor(for: section.percent)
        container.addSubview(bar)
        y += 14

        let percentLabel = makeLabel("\(section.percent)% usado", size: 11, weight: .semibold)
        percentLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 14)
        container.addSubview(percentLabel)
        y += 18

        let resetLabel = NSTextField(wrappingLabelWithString: section.resetText)
        resetLabel.font = .systemFont(ofSize: 10)
        resetLabel.textColor = .secondaryLabelColor
        resetLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 0)
        resetLabel.sizeToFit()
        resetLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: resetLabel.frame.height)
        container.addSubview(resetLabel)
        y += resetLabel.frame.height + 12
    }

    if !footerLines.isEmpty {
        let footerDivider = NSBox(frame: NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 1))
        footerDivider.boxType = .separator
        container.addSubview(footerDivider)
        y += 10

        for line in footerLines {
            let footerLabel = NSTextField(wrappingLabelWithString: line)
            footerLabel.font = .systemFont(ofSize: 10)
            footerLabel.textColor = .tertiaryLabelColor
            footerLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: 0)
            footerLabel.sizeToFit()
            footerLabel.frame = NSRect(x: usagePopoverPadding, y: y, width: innerWidth, height: footerLabel.frame.height)
            container.addSubview(footerLabel)
            y += footerLabel.frame.height + 6
        }
    }

    y += 12
    container.frame.size.height = y
    return container
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var claudePath: String = ""
    var isFetching = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        claudePath = resolveClaudePath()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: "CC Usage")
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        setPopoverContent(buildMessageView("Clic para ver tu uso."))
    }

    func setPopoverContent(_ view: NSView) {
        let vc = NSViewController()
        vc.view = view
        popover.contentViewController = vc
        popover.contentSize = view.frame.size
    }

    @objc func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        setPopoverContent(buildMessageView("Cargando uso…"))
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        guard !isFetching else { return }
        isFetching = true
        UsageFetcher(claudePath: claudePath).fetch { [weak self] result in
            guard let self = self else { return }
            self.isFetching = false
            switch result {
            case .success(let text):
                let sections = parseUsageSections(text)
                let footer = parseFooterLines(text)
                let df = DateFormatter()
                df.timeStyle = .short
                df.dateStyle = .none
                let updated = "Actualizado \(df.string(from: Date()))"
                if sections.isEmpty {
                    self.setPopoverContent(buildMessageView(text))
                } else {
                    self.setPopoverContent(buildUsageView(sections: sections, footerLines: footer, updated: updated))
                }
            case .failure(let error):
                self.setPopoverContent(buildMessageView("No se pudo obtener el uso.\n\n\(error.localizedDescription)"))
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
