// Pulsar — a tiny voice-following teleprompter for macOS.
// Paste a script, press start, talk. Words dim as you say them and the
// text scrolls up on its own. Speech is recognized on-device; no sound.

import Cocoa
import Speech
import AVFoundation

let sampleScript = """
This is Pulsar.
Press edit, paste in what you want to say,
then press done.

Press start, or the space bar,
and just talk.
The words dim as you say them
and the text moves up on its own.

Say it your own way.
Extra words and small changes are fine,
it will catch up when you get back to the script.

Click any word to jump there.
The arrow keys move one word at a time.
"""

let maxTabs = 5

// MARK: - Text view that leaves room to scroll the last line up

final class PadTextView: NSTextView {
    var bottomPad: CGFloat = 0
    override func setFrameSize(_ newSize: NSSize) {
        var s = newSize
        if let lm = layoutManager, let tc = textContainer {
            let used = lm.usedRect(for: tc).height + textContainerInset.height * 2
            s.height = max(enclosingScrollView?.contentSize.height ?? 0, used + bottomPad)
        }
        super.setFrameSize(s)
    }
}

// MARK: - Pulsar window

final class Pulsar: NSObject, NSWindowDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var scrollView: NSScrollView!
    var textView: PadTextView!
    var editButton: NSButton!
    var listenButton: NSButton!
    var statusLabel: NSTextField!
    var tabColumn: NSStackView!
    var clickRecognizer: NSClickGestureRecognizer!

    // Tabs
    var scripts: [String] = []
    var positions: [Int] = []
    var current = 0

    // Tracking
    var tokens: [Token] = []
    var pos = 0          // word shown as "next" on screen
    var targetPos = 0    // word the speech has reached; pos glides toward it
    var stepTimer: Timer?
    var lastLineY: CGFloat = -1
    var editing = false
    /// Line mode: ↑/↓ step through the script a line at a time and the mic
    /// stays off. Voice mode: Pulsar follows your speech word by word.
    var lineMode = UserDefaults.standard.bool(forKey: "lineMode")
    var lines: [ClosedRange<Int>] = []   // token indexes of each non-empty line
    var settingsButton: NSButton!
    var backButton: NSButton!
    var fontSize: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "fontSize")
        return v > 0 ? CGFloat(v) : 26
    }()

    let upcoming = NSColor(white: 0.96, alpha: 1)
    let spoken = NSColor(white: 0.34, alpha: 1)
    let currentBG = NSColor(white: 0.24, alpha: 1)

    // Speech
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    var audioEngine = AVAudioEngine()
    var task: SFSpeechRecognitionTask?
    var listening = false
    var generation = 0
    var carry: [String] = []      // words heard before the recognizer restarted
    var lastHeard: [String] = []
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return _request }
        set { lock.lock(); _request = newValue; lock.unlock() }
    }

    func build() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 220),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Pulsar"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.minSize = NSSize(width: 280, height: 90)
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("PulsarWindow")

        let content = window.contentView!
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor

        // Top bar: what's happening on the left, the two things you press on the right.
        listenButton = makeButton("start", #selector(toggleListen)); pill(listenButton)
        editButton = makeButton("edit", #selector(toggleEdit)); pill(editButton)
        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = NSColor(white: 0.5, alpha: 1)
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)
        // Settings sits with the other buttons on the right.
        settingsButton = makeButton("⚙", #selector(showSettings))
        setTitle(settingsButton, "⚙", color: NSColor(white: 0.75, alpha: 1), size: 21)
        settingsButton.toolTip = "Settings"
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        settingsButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let actions = NSStackView(views: [listenButton, editButton, settingsButton])
        actions.orientation = .horizontal
        actions.spacing = 8
        actions.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(actions)

        tabColumn = NSStackView()
        tabColumn.orientation = .horizontal   // tabs live in the top bar, after the window buttons
        tabColumn.alignment = .centerY
        tabColumn.spacing = 4
        tabColumn.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tabColumn)

        scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scrollView)

        textView = PadTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
        textView.isRichText = false
        textView.drawsBackground = false
        textView.insertionPointColor = .white
        textView.textContainerInset = NSSize(width: 12, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        scrollView.documentView = textView

        clickRecognizer = NSClickGestureRecognizer(target: self, action: #selector(clicked(_:)))
        textView.addGestureRecognizer(clickRecognizer)

        // Shown only when you've scrolled away from where you are.
        backButton = makeButton("◎ back to current line", #selector(recenter)); pill(backButton)
        backButton.isHidden = true
        backButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(backButton)
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView, queue: .main) { [weak self] _ in
            self?.updateBackButton()
        }

        NSLayoutConstraint.activate([
            actions.topAnchor.constraint(equalTo: content.topAnchor, constant: 5),
            actions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            tabColumn.centerYAnchor.constraint(equalTo: actions.centerYAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: actions.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 82),
            tabColumn.leadingAnchor.constraint(equalTo: statusLabel.trailingAnchor, constant: 40),
            tabColumn.trailingAnchor.constraint(lessThanOrEqualTo: actions.leadingAnchor, constant: -12),
            backButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            backButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            scrollView.topAnchor.constraint(equalTo: content.topAnchor, constant: 30),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        loadScripts()
        rebuildTabs()
        textView.string = scripts[current]
        setEditing(scripts[current].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window == self.window else { return e }
            // ⌘1…⌘5 switch tabs, even while editing.
            if e.modifierFlags.contains(.command), let c = e.charactersIgnoringModifiers,
               let n = Int(c), n >= 1, n <= self.scripts.count {
                self.selectTab(n - 1); return nil
            }
            guard !self.editing else { return e }
            if self.lineMode {
                switch e.keyCode {
                case 125: self.stepLine(+1); return nil              // ↓
                case 126: self.stepLine(-1); return nil              // ↑
                case 49, 123, 124: return nil                        // space ← → do nothing here
                default: return e
                }
            }
            switch e.keyCode {
            case 49: self.toggleListen(); return nil                 // space
            case 124, 125: self.jump(to: self.pos + 1); return nil   // → ↓
            case 123, 126: self.jump(to: self.pos - 1); return nil   // ← ↑
            default: return e
            }
        }

        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { self.updatePad(); self.scrollToCurrent(animated: false, force: true) }
    }

    func makeButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        setTitle(b, title)
        return b
    }

    func setTitle(_ b: NSButton, _ title: String, color: NSColor = NSColor(white: 0.62, alpha: 1), size: CGFloat = 11) {
        b.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: color,
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium),
        ])
    }

    /// A clearly pressable button: light text on a soft rounded background.
    func pill(_ b: NSButton) {
        b.wantsLayer = true
        b.layer?.cornerRadius = 5
        b.layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        b.translatesAutoresizingMaskIntoConstraints = false
        b.heightAnchor.constraint(equalToConstant: 20).isActive = true
    }

    /// Pill titles: brighter text, centered, with equal room on both sides.
    /// The width comes from the text itself so the padding is always even.
    func setPillTitle(_ b: NSButton, _ title: String) {
        let para = NSMutableParagraphStyle(); para.alignment = .center
        let t = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor(white: 0.9, alpha: 1),
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .paragraphStyle: para,
        ])
        b.attributedTitle = t
        b.imagePosition = .noImage
        b.constraints.filter { $0.identifier == "pillWidth" }.forEach { $0.isActive = false }
        let w = b.widthAnchor.constraint(equalToConstant: ceil(t.size().width) + 20)
        w.identifier = "pillWidth"; w.isActive = true
    }

    func setStatus(_ s: String) { statusLabel.stringValue = s }

    func updateButtons() {
        setPillTitle(editButton, editing ? "done" : "edit")
        setPillTitle(listenButton, listening ? "■ stop" : "▶ start")
        listenButton.isHidden = lineMode || editing
        editButton.toolTip = editing ? "Save the text (⌘E)" : "Change the text (⌘E)"
        listenButton.toolTip = "Follow your voice (space)"
    }

    /// What the status line says when nothing else is going on.
    var hint: String {
        if editing { return "editing · paste or type your notes" }
        return lineMode ? "lines · ↑ ↓ to move" : "voice · space to start"
    }

    func updateBackButton() {
        guard backButton != nil else { return }
        guard !editing, !tokens.isEmpty, let lm = textView.layoutManager, let tc = textView.textContainer else {
            backButton.isHidden = true; return
        }
        let idx = min(pos, tokens.count - 1)
        var rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: tokens[idx].range,
                                                               actualCharacterRange: nil), in: tc)
        rect = rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        backButton.isHidden = scrollView.documentVisibleRect.insetBy(dx: 0, dy: 4).intersects(rect)
    }

    // MARK: Settings

    func settingsItems() -> [NSMenuItem] {
        func item(_ t: String, _ a: Selector, _ k: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = self; return i
        }
        let mode = NSMenuItem(title: "Mode", action: nil, keyEquivalent: ""); mode.isEnabled = false
        return [mode,
                item("Follow my voice", #selector(useVoiceMode)),
                item("Step through lines (↑ ↓)", #selector(useLineMode)),
                .separator(),
                item("Larger text", #selector(biggerText), "="),
                item("Smaller text", #selector(smallerText), "-"),
                .separator(),
                item("Edit text", #selector(toggleEdit), "e"),
                item("Back to current line", #selector(recenter), "l")]
    }

    @objc func showSettings() {
        let menu = NSMenu()
        settingsItems().forEach(menu.addItem)
        let y = settingsButton.isFlipped ? settingsButton.bounds.maxY + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: settingsButton)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(useVoiceMode): item.state = lineMode ? .off : .on
        case #selector(useLineMode): item.state = lineMode ? .on : .off
        case #selector(toggleEdit): item.title = editing ? "Done editing" : "Edit text"
        case #selector(recenter): return !editing
        default: break
        }
        return true
    }

    // MARK: Tabs

    func loadScripts() {
        let d = UserDefaults.standard
        if let saved = d.stringArray(forKey: "scripts"), !saved.isEmpty {
            scripts = Array(saved.prefix(maxTabs))
        } else {
            scripts = [d.string(forKey: "script") ?? sampleScript]   // carries over the single-script version
        }
        positions = Array(repeating: 0, count: scripts.count)
        current = min(max(d.integer(forKey: "currentTab"), 0), scripts.count - 1)
    }

    func saveScripts() {
        UserDefaults.standard.set(scripts, forKey: "scripts")
        UserDefaults.standard.set(current, forKey: "currentTab")
    }

    func rebuildTabs() {
        tabColumn.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for i in scripts.indices {
            let b = NSButton(title: "\(i + 1)", target: self, action: #selector(tabClicked(_:)))
            b.tag = i
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 5
            let selected = i == current
            b.layer?.backgroundColor = selected ? NSColor(white: 0.2, alpha: 1).cgColor : NSColor.clear.cgColor
            setTitle(b, "\(i + 1)", color: selected ? .white : NSColor(white: 0.45, alpha: 1))
            b.toolTip = "⌘\(i + 1) · right-click to delete"
            if scripts.count > 1 {
                let menu = NSMenu()
                let item = NSMenuItem(title: "Delete tab \(i + 1)", action: #selector(deleteTab(_:)), keyEquivalent: "")
                item.target = self
                item.tag = i
                menu.addItem(item)
                b.menu = menu
            }
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 22).isActive = true
            b.heightAnchor.constraint(equalToConstant: 22).isActive = true
            tabColumn.addArrangedSubview(b)
        }
        if scripts.count < maxTabs {
            let plus = makeButton("+", #selector(addTab))
            setTitle(plus, "+", color: NSColor(white: 0.62, alpha: 1), size: 18)
            plus.toolTip = "New tab"
            plus.translatesAutoresizingMaskIntoConstraints = false
            plus.widthAnchor.constraint(equalToConstant: 22).isActive = true
            plus.heightAnchor.constraint(equalToConstant: 22).isActive = true
            if let last = tabColumn.arrangedSubviews.last { tabColumn.setCustomSpacing(8, after: last) }
            tabColumn.addArrangedSubview(plus)
        }
    }

    /// Store the visible text and position back into the current tab.
    func stashCurrent() {
        scripts[current] = textView.string
        positions[current] = targetPos
    }

    @objc func tabClicked(_ b: NSButton) { selectTab(b.tag) }

    func selectTab(_ i: Int) {
        guard i != current, scripts.indices.contains(i) else { return }
        let wasEditing = editing
        stashCurrent()
        current = i
        saveScripts()
        textView.string = scripts[i]
        rebuildTabs()
        if wasEditing || scripts[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            setEditing(true)
        } else {
            showScript(at: positions[i])
            if listening { carry = []; startTask() }   // forget words heard for the other tab
        }
    }

    @objc func addTab() {
        guard scripts.count < maxTabs else { return }
        stashCurrent()
        scripts.append("")
        positions.append(0)
        current = scripts.count - 1
        saveScripts()
        textView.string = ""
        rebuildTabs()
        setEditing(true)
    }

    @objc func deleteTab(_ item: NSMenuItem) {
        let i = item.tag
        guard scripts.count > 1, scripts.indices.contains(i) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete tab \(i + 1)?"
        alert.informativeText = "Its text will be gone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stashCurrent()
        scripts.remove(at: i)
        positions.remove(at: i)
        if current >= i && current > 0 { current -= 1 }
        saveScripts()
        textView.string = scripts[current]
        rebuildTabs()
        if editing { applyBase() } else { showScript(at: positions[current]) }
    }

    // MARK: Text + styling

    func retokenize() {
        let s = textView.string as NSString
        let regex = try! NSRegularExpression(pattern: "\\S+")
        tokens = regex.matches(in: textView.string, range: NSRange(location: 0, length: s.length)).compactMap { m in
            let n = normalize(s.substring(with: m.range))
            return n.isEmpty ? nil : Token(range: m.range, norm: n)
        }
        // Group words into the lines they sit on (a line break between two
        // words starts a new line; blank lines are skipped).
        lines = []
        var start = 0
        for i in tokens.indices.dropFirst() {
            let gap = NSRange(location: NSMaxRange(tokens[i - 1].range),
                              length: tokens[i].range.location - NSMaxRange(tokens[i - 1].range))
            if s.substring(with: gap).contains("\n") { lines.append(start...(i - 1)); start = i }
        }
        if !tokens.isEmpty { lines.append(start...(tokens.count - 1)) }
    }

    /// The line holding word `i`; `lines.count` once you're past the end.
    func lineIndex(of i: Int) -> Int {
        lines.firstIndex { $0.contains(i) } ?? lines.count
    }

    var contextWords: [String] {
        var seen = Set<String>(), out: [String] = []
        let s = textView.string as NSString
        for t in tokens where t.norm.count >= 4 {
            let w = s.substring(with: t.range).trimmingCharacters(in: .punctuationCharacters)
            if seen.insert(w.lowercased()).inserted { out.append(w) }
            if out.count >= 100 { break }
        }
        return out
    }

    func baseAttributes() -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = fontSize * 0.35
        return [.font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: upcoming, .paragraphStyle: p]
    }

    func applyBase() {
        guard let storage = textView.textStorage else { return }
        let attrs = baseAttributes()
        storage.beginEditing()
        storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
        storage.endEditing()
        textView.typingAttributes = attrs
    }

    func showScript(at position: Int) {
        retokenize()
        pos = min(position, tokens.count)
        targetPos = pos
        applyBase()
        render()
        updatePad()
        scrollToCurrent(animated: false, force: true)
    }

    func render() {
        guard !editing, let storage = textView.textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: upcoming, range: full)
        storage.removeAttribute(.backgroundColor, range: full)
        if pos > 0, pos - 1 < tokens.count {
            storage.addAttribute(.foregroundColor, value: spoken,
                                 range: NSRange(location: 0, length: NSMaxRange(tokens[pos - 1].range)))
        }
        if pos < tokens.count {
            var current = tokens[pos].range
            if lineMode, case let li = lineIndex(of: pos), li < lines.count {
                let first = tokens[lines[li].lowerBound].range, last = tokens[lines[li].upperBound].range
                current = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
            }
            storage.addAttribute(.backgroundColor, value: currentBG, range: current)
        }
        storage.endEditing()
        updateBackButton()
    }

    func updatePad() {
        textView.bottomPad = scrollView.contentSize.height
        textView.setFrameSize(textView.frame.size)
    }

    /// Scrolls so the current line sits about a third of the way down.
    /// Only moves when the line changes (or when forced), so the text
    /// steps up a line at a time instead of twitching on every word.
    func scrollToCurrent(animated: Bool, force: Bool = false) {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return }
        let clip = scrollView.contentView
        var y: CGFloat = 0
        var lineY: CGFloat = 0
        if !tokens.isEmpty {
            let idx = min(pos, tokens.count - 1)
            lm.ensureLayout(for: tc)
            let glyphs = lm.glyphRange(forCharacterRange: tokens[idx].range, actualCharacterRange: nil)
            let rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
            lineY = rect.minY
            y = max(0, rect.minY + textView.textContainerOrigin.y - clip.bounds.height * 0.3 + rect.height * 0.5)
            y = min(y, max(0, textView.frame.height - clip.bounds.height))
        }
        if !force && abs(lineY - lastLineY) < 1 { return }
        lastLineY = lineY
        let target = NSPoint(x: 0, y: y)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.45
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                clip.animator().setBoundsOrigin(target)
            }
        } else {
            clip.setBoundsOrigin(target)
        }
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Moving through the script

    /// Glide the highlight toward where the speech is, a word at a time,
    /// so it sweeps across the line rather than jumping.
    func moveToward(_ target: Int) {
        targetPos = min(max(target, 0), tokens.count)
        guard stepTimer == nil else { return }
        stepTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.pos == self.targetPos {
                t.invalidate(); self.stepTimer = nil
                if self.pos >= self.tokens.count && self.listening { self.stopListening(status: "done ✓") }
                return
            }
            let gap = self.targetPos - self.pos
            self.pos += gap > 0 ? max(1, gap / 3) : -1
            self.render()
            self.scrollToCurrent(animated: true)
        }
    }

    /// Line mode: move the highlight to the next or previous line.
    func stepLine(_ d: Int) {
        guard !lines.isEmpty else { return }
        let next = min(max(lineIndex(of: pos) + d, 0), lines.count)
        jump(to: next < lines.count ? lines[next].lowerBound : tokens.count)
    }

    func jump(to i: Int) {
        guard !editing else { return }
        stepTimer?.invalidate(); stepTimer = nil
        pos = min(max(i, 0), tokens.count)
        targetPos = pos
        render()
        scrollToCurrent(animated: true)
        updateBackButton()
    }

    // MARK: Actions

    func setEditing(_ on: Bool) {
        if on {
            stopListening()
            stepTimer?.invalidate(); stepTimer = nil
            editing = true
            textView.isEditable = true
            textView.isSelectable = true
            clickRecognizer.isEnabled = false
            applyBase()
            window.makeFirstResponder(textView)
            backButton.isHidden = true
            updateButtons()
            setStatus(hint)
        } else {
            editing = false
            stashCurrent()
            saveScripts()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.isEditable = false
            textView.isSelectable = false
            clickRecognizer.isEnabled = true
            showScript(at: 0)
            updateButtons()
            setStatus(hint)
        }
        updateButtons()
    }

    @objc func toggleEdit() { setEditing(!editing) }

    @objc func useVoiceMode() { setMode(line: false) }
    @objc func useLineMode() { setMode(line: true) }

    func setMode(line: Bool) {
        guard line != lineMode else { return }
        stopListening()
        stepTimer?.invalidate(); stepTimer = nil
        lineMode = line
        UserDefaults.standard.set(lineMode, forKey: "lineMode")
        // Line mode starts at the beginning of the line you were on.
        if lineMode, !editing, case let li = lineIndex(of: pos), li < lines.count { pos = lines[li].lowerBound }
        targetPos = pos
        render()
        scrollToCurrent(animated: true, force: true)
        updateButtons()
        if !editing { setStatus(hint) }
    }
    @objc func toggleListen() { listening ? stopListening(status: "voice · paused · space to resume") : startListening() }
    @objc func recenter() { if !editing { scrollToCurrent(animated: true, force: true) } }
    @objc func smallerText() { changeFont(-2) }
    @objc func biggerText() { changeFont(2) }

    func changeFont(_ d: CGFloat) {
        fontSize = min(max(fontSize + d, 12), 72)
        UserDefaults.standard.set(Double(fontSize), forKey: "fontSize")
        applyBase()
        render()
        updatePad()
        scrollToCurrent(animated: false, force: true)
    }

    @objc func clicked(_ g: NSClickGestureRecognizer) {
        guard !editing else { return }
        let idx = textView.characterIndexForInsertion(at: g.location(in: textView))
        guard let t = tokens.firstIndex(where: { NSMaxRange($0.range) > idx }) else { return }
        jump(to: lineMode ? lines[lineIndex(of: t)].lowerBound : t)
    }

    func windowDidResize(_ notification: Notification) {
        guard textView != nil else { return }
        updatePad()
        if !editing { scrollToCurrent(animated: false, force: true) }
    }

    func windowWillClose(_ notification: Notification) {
        if editing { stashCurrent() }
        saveScripts()
    }

    // MARK: Speech

    /// Asks for access only the first time; after that macOS remembers.
    func ensureAccess(_ done: @escaping (String?) -> Void) {
        func mic() {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: done(nil)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async { done(ok ? nil : "allow Microphone in System Settings › Privacy") }
                }
            default: done("allow Microphone in System Settings › Privacy")
            }
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: mic()
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { s in
                DispatchQueue.main.async { s == .authorized ? mic() : done("allow Speech Recognition in System Settings › Privacy") }
            }
        default: done("allow Speech Recognition in System Settings › Privacy")
        }
    }

    func startListening() {
        guard !listening, !editing, !lineMode else { return }
        if targetPos >= tokens.count { jump(to: 0) }
        ensureAccess { problem in
            if let problem { self.setStatus(problem); return }
            self.beginAudio()
        }
    }

    /// Starts the mic with Apple's voice processing turned on. That is the
    /// echo cancellation video-call apps use: it subtracts whatever your Mac
    /// is playing (the other person's voice) from the mic, so the prompter
    /// follows you and not them. Falls back to the plain mic if unavailable.
    func beginAudio() {
        guard let recognizer, recognizer.isAvailable else { setStatus("speech recognizer unavailable"); return }
        var echoCancel = true
        if !startEngine(voiceProcessing: true) {
            echoCancel = false
            audioEngine = AVAudioEngine()
            guard startEngine(voiceProcessing: false) else { setStatus("couldn't start the microphone"); return }
        }
        listening = true
        carry = []
        startTask()
        setStatus("● listening" + (echoCancel ? " · ignoring call audio" : ""))
        updateButtons()
    }

    func startEngine(voiceProcessing: Bool) -> Bool {
        let input = audioEngine.inputNode
        if voiceProcessing {
            do {
                try input.setVoiceProcessingEnabled(true)
                input.voiceProcessingOtherAudioDuckingConfiguration =
                    .init(enableAdvancedDucking: false, duckingLevel: .min)   // don't turn the call down
            } catch { return false }
        }
        _ = audioEngine.mainMixerNode   // voice processing needs the output side wired up
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buf, _ in
            self?.request?.append(buf)
        }
        audioEngine.prepare()
        do { try audioEngine.start(); return true } catch {
            input.removeTap(onBus: 0)
            return false
        }
    }

    func startTask() {
        guard listening, let recognizer else { return }
        task?.cancel()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.taskHint = .dictation
        req.contextualStrings = contextWords
        request = req
        lastHeard = []
        generation += 1
        let gen = generation
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, gen == self.generation, self.listening else { return }
                if let result {
                    self.handle(result.bestTranscription.formattedString)
                    if result.isFinal { self.restartTask(); return }
                }
                if error != nil {
                    // Recognition sessions end on long pauses or time limits; start a fresh one.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if gen == self.generation { self.restartTask() }
                    }
                }
            }
        }
    }

    /// Keep the last few words as context so tracking resumes smoothly after a pause.
    func restartTask() {
        carry = Array((carry + lastHeard).suffix(6))
        startTask()
    }

    func stopListening(status: String = "") {
        guard listening else { return }
        listening = false
        generation += 1
        task?.cancel()
        task = nil
        request = nil
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        try? audioEngine.inputNode.setVoiceProcessingEnabled(false)
        audioEngine = AVAudioEngine()
        updateButtons()
        setStatus(status.isEmpty ? hint : status)
    }

    func handle(_ transcript: String) {
        lastHeard = transcript.split(whereSeparator: { $0.isWhitespace })
            .map { normalizeHeard(String($0)) }.filter { !$0.isEmpty }
        if let g = alignSpeech(heard: carry + lastHeard, script: tokens, from: targetPos) {
            moveToward(g + 1)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let prompter = Pulsar()
    var quitSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ n: Notification) {
        // install.sh quits a running Pulsar before replacing it; treat that
        // like ⌘Q so text being edited is saved.
        signal(SIGTERM, SIG_IGN)
        quitSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quitSignal?.setEventHandler { NSApp.terminate(nil) }
        quitSignal?.resume()

        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Pulsar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let view = NSMenu(title: "View")
        prompter.settingsItems().forEach(view.addItem)
        viewItem.submenu = view
        NSApp.mainMenu = main

        prompter.build()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ n: Notification) {
        if prompter.editing { prompter.stashCurrent() }
        prompter.saveScripts()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
