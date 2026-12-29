import SwiftUI
import UIKit

/// Buttons of the Siri Remote (and of TV remotes that control the Apple TV).
enum RemoteKey { case up, down, left, right, select, play, back, pageUp, pageDown }

struct RemoteEvent {
    let key: RemoteKey
    /// The center button kept down for half a second (sent once, instead of the press).
    var hold = false
    /// 0 for the press itself, then 1, 2, 3… while an arrow is kept down.
    var count = 0
    var swipe = false
}

/// Everything in Nightdial for Apple TV is driven by this one view: it holds the system's focus and turns the remote's
/// buttons and swipes into events, so the guide, the player and the menus behave exactly like the Fire TV app.
final class RemoteInputView: UIView {
    /// Returns false when the app has no use for the button; Back then goes to the system (the Home Screen).
    var onEvent: ((RemoteEvent) -> Bool)?
    /// While watching, brushing the touch surface must not change channels: one long swipe counts as one press.
    var deliberateSwipes: () -> Bool = { false }

    private var repeating: RemoteKey?
    private var repeatTask: Task<Void, Never>?
    private var holdTask: Task<Void, Never>?
    private var selectDown = false
    private var passedOn = Set<UIPress>()
    private var lastPress = Date.distantPast
    // swipes
    private var axisX: Bool?
    private var travelled: CGFloat = 0
    private var lastPoint = CGPoint.zero
    private var swipeSpent = false
    private var glideTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        pan.cancelsTouchesInView = false
        addGestureRecognizer(pan)
        isAccessibilityElement = true
        accessibilityIdentifier = "remote"
        accessibilityLabel = "Nightdial"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var canBecomeFocused: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsFocusUpdate() }
    }

    /// Arrows and swipes belong to the app: focus never wanders off by itself.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        if context.previouslyFocusedView === self, !context.focusHeading.isEmpty { return false }
        return super.shouldUpdateFocus(in: context)
    }

    @discardableResult
    private func send(_ key: RemoteKey, hold: Bool = false, count: Int = 0, swipe: Bool = false) -> Bool {
        onEvent?(RemoteEvent(key: key, hold: hold, count: count, swipe: swipe)) ?? false
    }

    // MARK: Buttons

    private static func arrow(_ t: UIPress.PressType) -> RemoteKey? {
        switch t {
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        case .pageUp: return .pageUp
        case .pageDown: return .pageDown
        default: return nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        lastPress = Date()
        glideTask?.cancel()
        var rest = Set<UIPress>()
        for p in presses {
            if let key = Self.arrow(p.type) {
                startRepeating(key)
            } else if p.type == .select {
                selectDown = true
                holdTask?.cancel()
                holdTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 550_000_000)
                    guard !Task.isCancelled, let self, self.selectDown else { return }
                    self.selectDown = false
                    self.send(.select, hold: true)
                }
            } else if p.type == .menu {
                if !send(.back) { rest.insert(p) }
            } else if p.type == .playPause {
                send(.play)
            } else {
                rest.insert(p)
            }
        }
        if !rest.isEmpty {
            passedOn.formUnion(rest)
            super.pressesBegan(rest, with: event)
        }
    }

    private func released(_ presses: Set<UIPress>, cancelled: Bool) -> Set<UIPress> {
        lastPress = Date()
        for p in presses {
            if let key = Self.arrow(p.type), key == repeating { stopRepeating() }
            if p.type == .select {
                holdTask?.cancel()
                if selectDown {
                    selectDown = false
                    if !cancelled { send(.select) }
                }
            }
        }
        let rest = presses.intersection(passedOn)
        passedOn.subtract(rest)
        return rest
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let rest = released(presses, cancelled: false)
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let rest = released(presses, cancelled: true)
        if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
    }

    /// Keeping an arrow down repeats it, faster after a second.
    private func startRepeating(_ key: RemoteKey) {
        stopRepeating()
        repeating = key
        send(key)
        repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 420_000_000)
            var n = 1
            while !Task.isCancelled, let self, self.repeating == key {
                self.send(key, count: n)
                n += 1
                try? await Task.sleep(nanoseconds: n > 10 ? 70_000_000 : 120_000_000)
            }
        }
    }

    private func stopRepeating() {
        repeating = nil
        repeatTask?.cancel()
        repeatTask = nil
    }

    // MARK: Swipes

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        glideTask?.cancel()
        super.touchesBegan(touches, with: event)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let slow = deliberateSwipes()
        switch g.state {
        case .began:
            glideTask?.cancel()
            axisX = nil
            travelled = 0
            swipeSpent = false
            lastPoint = .zero
        case .changed:
            let t = g.translation(in: self)
            let dx = t.x - lastPoint.x, dy = t.y - lastPoint.y
            lastPoint = t
            // a click moves the finger a little: that isn't a swipe
            guard Date().timeIntervalSince(lastPress) > 0.3, repeating == nil, !selectDown else { travelled = 0; return }
            if axisX == nil, max(abs(t.x), abs(t.y)) > 70 { axisX = abs(t.x) > abs(t.y) }
            guard let horizontal = axisX, !swipeSpent else { return }
            travelled += horizontal ? dx : dy
            let step: CGFloat = slow ? (horizontal ? 640 : 460) : (horizontal ? 300 : 185)
            while abs(travelled) >= step {
                let forward = travelled > 0
                send(horizontal ? (forward ? .right : .left) : (forward ? .down : .up), swipe: true)
                travelled -= forward ? step : -step
                if slow { swipeSpent = true; break }
            }
        case .ended:
            guard !slow, let horizontal = axisX, Date().timeIntervalSince(lastPress) > 0.3 else { return }
            let v = horizontal ? g.velocity(in: self).x : g.velocity(in: self).y
            glide(horizontal ? (v > 0 ? .right : .left) : (v > 0 ? .down : .up), speed: abs(v))
        default:
            break
        }
    }

    /// A quick flick keeps going for a few more steps and slows down, so long lists don't take forever.
    private func glide(_ key: RemoteKey, speed: CGFloat) {
        let steps = min(14, Int((speed - 2600) / 650))
        guard steps > 0 else { return }
        glideTask = Task { @MainActor [weak self] in
            for k in 0..<steps {
                let wait = 0.035 + 0.12 * pow(Double(k) / Double(steps), 2)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                self.send(key, count: k + 1, swipe: true)
            }
        }
    }
}

struct RemoteInput: UIViewRepresentable {
    let tv: TVModel

    func makeUIView(context: Context) -> RemoteInputView {
        let v = RemoteInputView(frame: .zero)
        v.onEvent = { [weak tv] e in tv?.handle(e) ?? false }
        v.deliberateSwipes = { [weak tv] in tv?.isJustWatching ?? false }
        return v
    }

    func updateUIView(_ view: RemoteInputView, context: Context) {}
}

/// Typing on Apple TV: opens the system's full-screen keyboard (with dictation, and typing or pasting from an iPhone).
@MainActor
final class TextEntry: NSObject, UITextFieldDelegate {
    static let shared = TextEntry()
    private var field: UITextField?
    private var done: ((String) -> Void)?

    func ask(_ title: String, value: String, secure: Bool = false, keyboard: UIKeyboardType = .default,
             content: UITextContentType? = nil, done: @escaping (String) -> Void) {
        close()
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first else { return }
        let f = UITextField(frame: CGRect(x: 0, y: 0, width: 4, height: 4))
        f.alpha = 0.02
        f.text = value
        f.placeholder = title
        f.isSecureTextEntry = secure
        f.keyboardType = keyboard
        f.textContentType = content
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.returnKeyType = .done
        f.keyboardAppearance = .dark
        f.accessibilityIdentifier = "entry"
        f.delegate = self
        window.addSubview(f)
        field = f
        self.done = done
        f.becomeFirstResponder()
    }

    private func close() {
        field?.delegate = nil
        field?.removeFromSuperview()
        field = nil
        done = nil
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField, reason: UITextField.DidEndEditingReason) {
        let text = textField.text ?? "", finish = done
        close()
        if reason != .cancelled { finish?(text) }     // Back leaves the keyboard without changing anything
    }
}
