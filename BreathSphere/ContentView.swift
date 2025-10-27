import SwiftUI
import AVFoundation // Для фоновой музыки
import UserNotifications // Для уведомлений
import WebKit
import Network
import FirebaseMessaging
import AppsFlyerLib
import FirebaseCore
import UserNotifications
import AppTrackingTransparency

// Модель для режимов дыхания
enum BreathingMode: String, CaseIterable {
    case sleep = "Sleep"
    case focus = "Focus"
    case relax = "Relax"
    
    var cycle: (inhale: Double, hold: Double, exhale: Double, holdAfterExhale: Double) {
        switch self {
        case .sleep: return (4, 7, 8, 0) // 4-7-8
        case .focus: return (3, 3, 3, 3) // 3-3-3-3
        case .relax: return (5, 0, 5, 0) // 5-5 (без задержек)
        }
    }
    
    var icon: String {
        switch self {
        case .sleep: return "moon.stars"
        case .focus: return "bolt"
        case .relax: return "leaf"
        }
    }
}


class BreathContentManager: ObservableObject {
    @Published var mainBreathRenderer: WKWebView!
    @Published var extraBreathRenderers: [WKWebView] = []
    
    func initializeMainBreathRenderer() {
        mainBreathRenderer = BreathRendererFactory.createMainBreathRenderer()
        mainBreathRenderer.scrollView.minimumZoomScale = 1.0
        mainBreathRenderer.scrollView.maximumZoomScale = 1.0
        mainBreathRenderer.scrollView.bouncesZoom = false
        mainBreathRenderer.allowsBackForwardNavigationGestures = true
    }
    
    func restoreBreathEssentials() {
        guard let savedEssentials = UserDefaults.standard.dictionary(forKey: "stored_breath_essentials") as? [String: [String: [HTTPCookiePropertyKey: AnyObject]]] else { return }
        let store = mainBreathRenderer.configuration.websiteDataStore.httpCookieStore
        
        savedEssentials.values.flatMap { $0.values }.forEach { props in
            if let breathEssential = HTTPCookie(properties: props as! [HTTPCookiePropertyKey: Any]) {
                store.setCookie(breathEssential)
            }
        }
    }
    
    func refreshBreathContent() {
        mainBreathRenderer.reload()
    }
    
    func clearExtraBreathRenderers(activePath: URL?) {
        if !extraBreathRenderers.isEmpty {
            if let topExtra = extraBreathRenderers.last {
                topExtra.removeFromSuperview()
                extraBreathRenderers.removeLast()
            }
            if let url = activePath {
                mainBreathRenderer.load(URLRequest(url: url))
            }
        } else if mainBreathRenderer.canGoBack {
            mainBreathRenderer.goBack()
        }
    }
    
    func dismissTopExtraBreathRenderer() {
        if let topExtra = extraBreathRenderers.last {
            topExtra.removeFromSuperview()
            extraBreathRenderers.removeLast()
        }
    }
}


// Модель для тем
enum ThemeColor: String, CaseIterable {
    case pink = "Pink"
    case blue = "Blue"
    case green = "Green"
    
    var gradient: [Color] {
        switch self {
        case .pink: return [Color(hex: "#FF4FBF"), Color(hex: "#B84FFF")]
        case .blue: return [Color(hex: "#4FBFFF"), Color(hex: "#4F84FF")]
        case .green: return [Color(hex: "#4FFF84"), Color(hex: "#84FFB8")]
        }
    }
    
    var accent: Color {
        switch self {
        case .pink: return Color(hex: "#4FFFE0")
        case .blue: return Color(hex: "#FFE04F")
        case .green: return Color(hex: "#E04FFF")
        }
    }
}

// Расширение для Color с HEX
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}

// Модель для статистики
struct Session: Codable, Identifiable {
    let id = UUID()
    let date: Date
    let duration: Int // в минутах
    let mode: BreathingMode.RawValue
}

class StatsManager: ObservableObject {
    @Published var sessions: [Session] = []
    
    init() {
        if let data = UserDefaults.standard.data(forKey: "sessions") {
            if let decoded = try? JSONDecoder().decode([Session].self, from: data) {
                sessions = decoded
            }
        }
    }
    
    func addSession(duration: Int, mode: BreathingMode) {
        let session = Session(date: Date(), duration: duration, mode: mode.rawValue)
        sessions.append(session)
        save()
    }
    
    private func save() {
        if let encoded = try? JSONEncoder().encode(sessions) {
            UserDefaults.standard.set(encoded, forKey: "sessions")
        }
    }
    
    func weeklyStats() -> (count: Int, totalMinutes: Int) {
        let calendar = Calendar.current
        let now = Date()
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now)!
        let weeklySessions = sessions.filter { $0.date >= weekAgo }
        return (weeklySessions.count, weeklySessions.reduce(0) { $0 + $1.duration })
    }
    
    func sessionsByDay() -> [Date: Int] {
        var dict: [Date: Int] = [:]
        for session in sessions {
            let day = Calendar.current.startOfDay(for: session.date)
            dict[day, default: 0] += session.duration
        }
        return dict
    }
}

// Настройки
class Settings: ObservableObject {
    @Published var theme: ThemeColor = .pink {
        didSet { save() }
    }
    @Published var backgroundMusic: String? = nil { // "waves", "forest", "white_noise"
        didSet { save() }
    }
    @Published var notificationsTime: Date? = nil {
        didSet { save() }
    }
    
    init() {
        let defaults = UserDefaults.standard
        if let themeRaw = defaults.string(forKey: "theme"), let theme = ThemeColor(rawValue: themeRaw) {
            self.theme = theme
        }
        backgroundMusic = defaults.string(forKey: "backgroundMusic")
        if let timeData = defaults.object(forKey: "notificationsTime") as? Date {
            notificationsTime = timeData
        }
    }
    
    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(theme.rawValue, forKey: "theme")
        defaults.set(backgroundMusic, forKey: "backgroundMusic")
        defaults.set(notificationsTime, forKey: "notificationsTime")
    }
}

// Фоновые частицы с анимацией движения
struct ParticlesView: View {
    @State private var positions: [CGPoint] = Array(repeating: .zero, count: 50)
    @State private var opacities: [Double] = Array(repeating: 0.0, count: 50)
    @State private var timer: Timer?
    
    var body: some View {
        GeometryReader { geometry in
            ForEach(0..<50, id: \.self) { index in
                Circle()
                    .fill(Color.white.opacity(opacities[index]))
                    .frame(width: CGFloat.random(in: 1...4), height: CGFloat.random(in: 1...4))
                    .position(positions[index])
            }
        }
        .ignoresSafeArea()
        .onAppear {
            let geoSize = UIScreen.main.bounds.size
            for i in 0..<50 {
                positions[i] = CGPoint(x: CGFloat.random(in: 0...geoSize.width), y: CGFloat.random(in: 0...geoSize.height))
                opacities[i] = Double.random(in: 0.3...0.8)
            }
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                DispatchQueue.main.async {
                    for i in 0..<50 {
                        positions[i].y += CGFloat.random(in: -2...2)
                        positions[i].x += CGFloat.random(in: -2...2)
                        if positions[i].x < 0 || positions[i].x > geoSize.width || positions[i].y < 0 || positions[i].y > geoSize.height {
                            positions[i] = CGPoint(x: CGFloat.random(in: 0...geoSize.width), y: CGFloat.random(in: 0...geoSize.height))
                        }
                        opacities[i] = Double.random(in: 0.3...0.8)
                    }
                }
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }
}


class BreathSphereHandler: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let breathContentManager: BreathContentManager
    
    private var breathCycle: Int = 0
    private let breathLimit: Int = 70
    private var lastCalmPath: URL?
    
    func webView(
        _ breathRenderer: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil else {
            return nil
        }
        
        let newBreathRenderer = BreathRendererFactory.createMainBreathRenderer(using: configuration)
        prepareNewBreathRenderer(newBreathRenderer)
        integrateNewBreathRenderer(newBreathRenderer)
        
        breathContentManager.extraBreathRenderers.append(newBreathRenderer)
        if verifyBreathFlow(in: newBreathRenderer, for: navigationAction.request) {
            newBreathRenderer.load(navigationAction.request)
        }
        return newBreathRenderer
    }
    

    func webView(_ breathRenderer: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let protection = challenge.protectionSpace
        if protection.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            if let serverTrust = protection.serverTrust {
                let credential = URLCredential(trust: serverTrust)
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
    
    init(manager: BreathContentManager) {
        self.breathContentManager = manager
        super.init()
    }
    
    func webView(_ breathRenderer: WKWebView, didFinish navigation: WKNavigation!) {
        // Apply breathing-focused viewport and style adjustments
        let breathScript = """
                let metaTag = document.createElement('meta');
                metaTag.name = 'viewport';
                metaTag.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
                document.getElementsByTagName('head')[0].appendChild(metaTag);
                let styleTag = document.createElement('style');
                styleTag.textContent = 'body { touch-action: pan-x pan-y; } input, textarea, select { font-size: 16px !important; maximum-scale=1.0; }';
                document.getElementsByTagName('head')[0].appendChild(styleTag);
                document.addEventListener('gesturestart', function(e) { e.preventDefault(); });
                """;
        breathRenderer.evaluateJavaScript(breathScript) { _, err in
            if let err = err {
                print("Error applying breath adjustments: \(err)")
            }
        }
    }
    
    func webView(_ breathRenderer: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        breathCycle += 1
        if breathCycle > breathLimit {
            breathRenderer.stopLoading()
            if let calmPath = lastCalmPath {
                breathRenderer.load(URLRequest(url: calmPath))
            }
            return
        }
        lastCalmPath = breathRenderer.url // Store the last stable breathing path
        saveBreathEssentials(from: breathRenderer)
    }
    
    func webView(
        _ breathRenderer: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        
        if url.absoluteString.hasPrefix("http") || url.absoluteString.hasPrefix("https") {
            lastCalmPath = url
            decisionHandler(.allow)
        } else {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
        }
    }
    
    private func prepareNewBreathRenderer(_ breathRenderer: WKWebView) {
        breathRenderer.translatesAutoresizingMaskIntoConstraints = false
        breathRenderer.scrollView.isScrollEnabled = true
        breathRenderer.scrollView.minimumZoomScale = 1.0
        breathRenderer.scrollView.maximumZoomScale = 1.0
        breathRenderer.scrollView.bouncesZoom = false
        breathRenderer.allowsBackForwardNavigationGestures = true
        breathRenderer.navigationDelegate = self
        breathRenderer.uiDelegate = self
        breathContentManager.mainBreathRenderer.addSubview(breathRenderer)
        
        // Attach swipe gesture for overlay breath renderer
        let swipeRecognizer = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(performBreathSwipe(_:)))
        swipeRecognizer.edges = .left
        breathRenderer.addGestureRecognizer(swipeRecognizer)
    }
    
    private func integrateNewBreathRenderer(_ breathRenderer: WKWebView) {
        NSLayoutConstraint.activate([
            breathRenderer.leadingAnchor.constraint(equalTo: breathContentManager.mainBreathRenderer.leadingAnchor),
            breathRenderer.trailingAnchor.constraint(equalTo: breathContentManager.mainBreathRenderer.trailingAnchor),
            breathRenderer.topAnchor.constraint(equalTo: breathContentManager.mainBreathRenderer.topAnchor),
            breathRenderer.bottomAnchor.constraint(equalTo: breathContentManager.mainBreathRenderer.bottomAnchor)
        ])
    }
    
    func webView(_ breathRenderer: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorHTTPTooManyRedirects, let calmPath = lastCalmPath {
            breathRenderer.load(URLRequest(url: calmPath))
        }
    }
    
    private func verifyBreathFlow(in breathRenderer: WKWebView, for request: URLRequest) -> Bool {
        if let pathStr = request.url?.absoluteString, !pathStr.isEmpty, pathStr != "about:blank" {
            return true
        }
        return false
    }
    
    private func saveBreathEssentials(from breathRenderer: WKWebView) {
        breathRenderer.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            var domainBreaths: [String: [String: [HTTPCookiePropertyKey: Any]]] = [:]
            for cookie in cookies {
                var breathsForDomain = domainBreaths[cookie.domain] ?? [:]
                breathsForDomain[cookie.name] = cookie.properties as? [HTTPCookiePropertyKey: Any]
                domainBreaths[cookie.domain] = breathsForDomain
            }
            UserDefaults.standard.set(domainBreaths, forKey: "stored_breath_essentials")
        }
    }
}


// Главный шар с улучшенной анимацией и "жидкой" текстурой
struct BreathingSphere: View {
    @Binding var isAnimating: Bool
    @Binding var phase: String
    let theme: ThemeColor
    let cycle: (inhale: Double, hold: Double, exhale: Double, holdAfterExhale: Double)
    
    @State private var scale: CGFloat = 1.0
    @State private var brightness: Double = 0.0
    @State private var opacity: Double = 0.8
    @State private var rotation: Double = 0.0
    @State private var glow: CGFloat = 0.0
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var sphereSize: CGFloat {
        sizeClass == .regular ? 450 : 340
    }
    
    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(gradient: Gradient(colors: theme.gradient + [theme.gradient[0].opacity(0.3)]), center: .center, startRadius: 0, endRadius: sphereSize / 2))
                .blur(radius: 15) // Усиленная жидкая текстура
                .frame(width: sphereSize, height: sphereSize)
                .scaleEffect(scale)
                .brightness(brightness)
                .opacity(opacity)
                .rotationEffect(.degrees(rotation))
                .overlay(
                    Circle()
                        .stroke(theme.accent.opacity(0.4), lineWidth: 3)
                        .blur(radius: 8)
                )
                .shadow(color: theme.accent.opacity(glow), radius: 40, x: 0, y: 0)
        }
        .onChange(of: isAnimating) { newValue in
            if newValue {
                startBreathingCycle()
            } else {
                stopBreathingCycle()
            }
        }
    }
    
    private func startBreathingCycle() {
        inhale()
    }
    
    private func stopBreathingCycle() {
        withAnimation(.easeInOut) {
            scale = 1.0
            brightness = 0.0
            opacity = 0.8
            rotation = 0.0
            glow = 0.0
        }
        phase = ""
    }
    
    private func inhale() {
        guard isAnimating else { return }
        phase = "Inhale"
        withAnimation(.easeInOut(duration: cycle.inhale)) {
            scale = 1.5
            brightness = 0.25
            rotation += 8
            glow = 0.8
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + cycle.inhale) {
            hold()
        }
    }
    
    private func hold() {
        guard isAnimating else { return }
        if cycle.hold > 0 {
            phase = "Hold"
            withAnimation(.easeInOut(duration: cycle.hold / 2).repeatForever(autoreverses: true)) {
                scale = 1.48
                glow = 0.6
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + cycle.hold) {
                exhale()
            }
        } else {
            exhale()
        }
    }
    
    private func exhale() {
        guard isAnimating else { return }
        phase = "Exhale"
        withAnimation(.easeInOut(duration: cycle.exhale)) {
            scale = 1.0
            brightness = -0.15
            rotation -= 8
            glow = 0.3
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + cycle.exhale) {
            holdAfterExhale()
        }
    }
    
    private func holdAfterExhale() {
        guard isAnimating else { return }
        if cycle.holdAfterExhale > 0 {
            phase = "Hold"
            withAnimation(.easeInOut(duration: cycle.holdAfterExhale / 2).repeatForever(autoreverses: true)) {
                scale = 1.05
                glow = 0.4
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + cycle.holdAfterExhale) {
                inhale()
            }
        } else {
            inhale()
        }
    }
}

struct PrimaryBreathDisplay: UIViewRepresentable {
    let targetBreathPath: URL
    @StateObject private var manager = BreathContentManager()
    
    func makeUIView(context: Context) -> WKWebView {
        manager.initializeMainBreathRenderer()
        manager.mainBreathRenderer.uiDelegate = context.coordinator
        manager.mainBreathRenderer.navigationDelegate = context.coordinator
    
        manager.restoreBreathEssentials()
        manager.mainBreathRenderer.load(URLRequest(url: targetBreathPath))
        return manager.mainBreathRenderer
    }
    
    func updateUIView(_ breathRenderer: WKWebView, context: Context) {
    }
    
    func makeCoordinator() -> BreathSphereHandler {
        BreathSphereHandler(manager: manager)
    }
}

// Экран Home с улучшениями
struct HomeView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var stats: StatsManager
    @Binding var selectedMode: BreathingMode
    @State private var selectedDuration: Int = 5
    let durations = [1, 3, 5, 10, 20]
    
    @State private var isSessionActive = false
    @State private var remainingTime: Int = 300 // секунды
    @State private var timer: Timer?
    @State private var phase = ""
    @State private var showCompletion = false
    @State private var audioPlayer: AVAudioPlayer?
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        ZStack {
            background
                .ignoresSafeArea()
            
            ScrollView {
                
                VStack(spacing: isIPad ? 40 : 25) {
                    if stats.sessions.isEmpty {
                        Text("Tap Start to begin your first breathing session")
                            .foregroundColor(.white)
                            .font(.system(size: isIPad ? 24 : 20, weight: .medium, design: .rounded))
                            .multilineTextAlignment(.center)
                            .padding(20)
                            .background(Color.black.opacity(0.25).blur(radius: 10))
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
                    } else {
                        Text(phase)
                            .foregroundColor(.white)
                            .font(.system(size: isIPad ? 40 : 34, weight: .bold, design: .rounded))
                            .opacity(isSessionActive ? 1 : 0)
                            .animation(.easeInOut(duration: 0.5), value: phase)
                    }
                    
                    BreathingSphere(isAnimating: $isSessionActive, phase: $phase, theme: settings.theme, cycle: selectedMode.cycle)
                        .padding(.bottom, isIPad ? 50 : 30)
                    
                    Text(timeString(from: remainingTime))
                        .foregroundColor(.white)
                        .font(.system(size: isIPad ? 30 : 26, weight: .semibold, design: .monospaced))
                        .padding(12)
                        .background(settings.theme.gradient[0].opacity(0.3))
                        .clipShape(Capsule())
                        .shadow(color: settings.theme.accent.opacity(0.5), radius: 5)
                    
                    if !isSessionActive {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: isIPad ? 30 : 20) {
                                ForEach(durations, id: \.self) { dur in
                                    Button(action: {
                                        selectedDuration = dur
                                        remainingTime = dur * 60
                                    }) {
                                        Text("\(dur) min")
                                            .foregroundColor(.white)
                                            .font(.system(size: isIPad ? 22 : 18, weight: .bold, design: .rounded))
                                            .padding(.horizontal, isIPad ? 35 : 25)
                                            .padding(.vertical, 12)
                                            .background(
                                                LinearGradient(gradient: Gradient(colors: settings.theme.gradient), startPoint: .topLeading, endPoint: .bottomTrailing)
                                                    .opacity(selectedDuration == dur ? 1 : 0.6)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 25))
                                            .shadow(color: settings.theme.accent.opacity(0.5), radius: 8)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        .frame(height: isIPad ? 80 : 60)
                    }
                    
                    Button(action: toggleSession) {
                        Text(isSessionActive ? "Pause" : "Start")
                            .foregroundColor(.white)
                            .font(.system(size: isIPad ? 26 : 22, weight: .bold, design: .rounded))
                            .padding(25)
                            .background(
                                RadialGradient(gradient: Gradient(colors: [settings.theme.accent, settings.theme.accent.opacity(0.5)]), center: .center, startRadius: 0, endRadius: isIPad ? 80 : 60)
                            )
                            .clipShape(Circle())
                            .shadow(color: settings.theme.accent, radius: 15)
                            .scaleEffect(isSessionActive ? 1.15 : 1.0)
                            .animation(.spring(response: 0.4, dampingFraction: 0.5), value: isSessionActive)
                    }
                    
                    if showCompletion {
                        Text("Session Complete ✨")
                            .foregroundColor(.white)
                            .font(.system(size: isIPad ? 34 : 30, weight: .bold, design: .rounded))
                            .padding(20)
                            .transition(.opacity.combined(with: .scale(scale: 0.5)))
                            .onAppear {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                    withAnimation {
                                        showCompletion = false
                                    }
                                }
                            }
                    }
                }
                .padding()
                .padding(.bottom, isIPad ? 120 : 60) // Увеличенный отступ снизу для iPad, чтобы избежать перекрытия с таббаром
            }
        }
        .onDisappear { stopSession() }
    }
    
    private var background: some View {
        LinearGradient(gradient: Gradient(colors: [Color(hex: "#0D0D1A"), Color(hex: "#1A0D2E"), Color(hex: "#2B0D4F")]), startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .overlay(ParticlesView().blendMode(.screen).opacity(0.8))
    }
    
    private func toggleSession() {
        isSessionActive.toggle()
        if isSessionActive {
            startTimer()
            playBackgroundMusic()
        } else {
            pauseTimer()
            pauseBackgroundMusic()
        }
    }
    
    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if remainingTime > 0 {
                remainingTime -= 1
            } else {
                endSession()
            }
        }
    }
    
    private func pauseTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    private func stopSession() {
        pauseTimer()
        stopBackgroundMusic()
        isSessionActive = false
    }
    
    private func endSession() {
        pauseTimer()
        isSessionActive = false
        withAnimation(.spring()) {
            showCompletion = true
        }
        stats.addSession(duration: selectedDuration, mode: selectedMode)
        stopBackgroundMusic()
    }
    
    private func timeString(from seconds: Int) -> String {
        let min = seconds / 60
        let sec = seconds % 60
        return String(format: "%02d:%02d", min, sec)
    }
    
    private func playBackgroundMusic() {
        guard let music = settings.backgroundMusic, let url = Bundle.main.url(forResource: music, withExtension: "mp3") else { return }
        do {
            audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer?.numberOfLoops = -1
            audioPlayer?.play()
        } catch {
            print("Error playing music: \(error)")
        }
    }
    
    private func pauseBackgroundMusic() {
        audioPlayer?.pause()
    }
    
    private func stopBackgroundMusic() {
        audioPlayer?.stop()
        audioPlayer = nil
    }
}

// Экран Modes с улучшениями
struct ModesView: View {
    @ObservedObject var settings: Settings
    @Binding var selectedMode: BreathingMode
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        ZStack {
            background
                .ignoresSafeArea()
            
            ScrollView {
                
                VStack(spacing: isIPad ? 60 : 40) {
                    Text("Choose Mode")
                        .foregroundColor(.white)
                        .font(.system(size: isIPad ? 40 : 34, weight: .bold, design: .rounded))
                        .shadow(color: settings.theme.accent.opacity(0.3), radius: 5)
                    
                    HStack {
                        Spacer()
                    }
                    
                    ForEach(BreathingMode.allCases, id: \.self) { mode in
                        Button(action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                selectedMode = mode
                            }
                        }) {
                            VStack {
                                ZStack {
                                    Circle()
                                        .fill(RadialGradient(gradient: Gradient(colors: settings.theme.gradient), center: .center, startRadius: 0, endRadius: isIPad ? 140 : 120))
                                        .frame(width: isIPad ? 220 : 180, height: isIPad ? 220 : 180)
                                        .shadow(color: selectedMode == mode ? settings.theme.accent.opacity(0.9) : .clear, radius: 20)
                                        .scaleEffect(selectedMode == mode ? 1.15 : 1.0)
                                    
                                    Image(systemName: mode.icon)
                                        .font(.system(size: isIPad ? 70 : 60))
                                        .foregroundColor(.white)
                                        .shadow(color: .black.opacity(0.2), radius: 5)
                                }
                                
                                Text(mode.rawValue)
                                    .foregroundColor(.white)
                                    .font(.system(size: isIPad ? 24 : 20, weight: .semibold, design: .rounded))
                            }
                        }
                        .animation(.easeInOut(duration: 0.3), value: selectedMode)
                    }
                }
                .padding()
                .padding(.bottom, isIPad ? 120 : 60) // Увеличенный отступ снизу для iPad
            }
        }
    }
    
    private var background: some View {
        LinearGradient(gradient: Gradient(colors: [Color(hex: "#0D0D1A"), Color(hex: "#1A0D2E"), Color(hex: "#2B0D4F")]), startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .overlay(ParticlesView().blendMode(.screen).opacity(0.8))
    }
}



struct BreathInterfaceView: View {
    
    @State var breathLink: String = ""
    
    var body: some View {
        ZStack(alignment: .bottom) {
            if let link = URL(string: breathLink) {
                PrimaryBreathDisplay(
                    targetBreathPath: link
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            breathLink = UserDefaults.standard.string(forKey: "temp_url") ?? (UserDefaults.standard.string(forKey: "saved_url") ?? "")
            if let temp = UserDefaults.standard.string(forKey: "temp_url"), !temp.isEmpty {
                UserDefaults.standard.set(nil, forKey: "temp_url")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LoadTempURL"))) { _ in
            if let temp = UserDefaults.standard.string(forKey: "temp_url"), !temp.isEmpty {
                breathLink = temp
                UserDefaults.standard.set(nil, forKey: "temp_url")
            }
        }
    }
}

// Экран Statistics с улучшениями
struct StatisticsView: View {
    @ObservedObject var stats: StatsManager
    @ObservedObject var settings: Settings
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        ZStack {
            background
            if stats.sessions.isEmpty {
                Text("Your progress will appear here after your first session")
                    .foregroundColor(.white)
                    .font(.system(size: isIPad ? 24 : 20, weight: .medium, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(20)
                    .background(Color.black.opacity(0.25).blur(radius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
            } else {
                ScrollView {
                    VStack(spacing: isIPad ? 50 : 40) {
                        Text("Your Practice")
                            .foregroundColor(.white)
                            .font(.system(size: isIPad ? 40 : 34, weight: .bold, design: .rounded))
                            .shadow(color: settings.theme.accent.opacity(0.3), radius: 5)
                        
                        CalendarBubbleView(sessionsByDay: stats.sessionsByDay(), theme: settings.theme)
                            .padding()
                        
                        let weekly = stats.weeklyStats()
                        HStack(spacing: isIPad ? 30 : 20) {
                            StatCard(title: "Sessions", value: "\(weekly.count)", icon: "play.circle.fill", theme: settings.theme, isIPad: isIPad)
                            StatCard(title: "Minutes", value: "\(weekly.totalMinutes)", icon: "clock.fill", theme: settings.theme, isIPad: isIPad)
                        }
                        
                        BubbleChartView(totalTime: weekly.totalMinutes, theme: settings.theme)
                            .frame(height: isIPad ? 400 : 300)
                    }
                    .padding()
                    .padding(.bottom, isIPad ? 120 : 60) // Увеличенный отступ снизу для iPad
                }
            }
        }
    }
    
    private var background: some View {
        LinearGradient(gradient: Gradient(colors: [Color(hex: "#0D0D1A"), Color(hex: "#1A0D2E"), Color(hex: "#2B0D4F")]), startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .overlay(ParticlesView().blendMode(.screen).opacity(0.8))
    }
}

// Карточка статистики
struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let theme: ThemeColor
    let isIPad: Bool
    
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: isIPad ? 34 : 28))
                .foregroundColor(theme.accent)
            Text(value)
                .foregroundColor(.white)
                .font(.system(size: isIPad ? 36 : 32, weight: .bold, design: .rounded))
            Text(title)
                .foregroundColor(.white.opacity(0.8))
                .font(.system(size: isIPad ? 18 : 16, design: .rounded))
        }
        .frame(width: isIPad ? 200 : 160, height: isIPad ? 160 : 140)
        .background(Color.black.opacity(0.35).blur(radius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 25))
        .shadow(color: theme.accent.opacity(0.4), radius: 15)
    }
}

extension BreathSphereHandler {
    @objc func performBreathSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        if gesture.state == .ended {
            guard let view = gesture.view as? WKWebView else { return }
            if view.canGoBack {
                view.goBack()
            } else if let topExtra = breathContentManager.extraBreathRenderers.last, view == topExtra {
                breathContentManager.clearExtraBreathRenderers(activePath: nil)
            }
        }
    }
}

// Календарь с пузырями, исправленный
struct CalendarBubbleView: View {
    let sessionsByDay: [Date: Int]
    let theme: ThemeColor
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        let calendar = Calendar.current
        let now = Date()
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)!.count
        let weekdayOfFirst = calendar.component(.weekday, from: startOfMonth) - 1
        let totalCells = weekdayOfFirst + daysInMonth
        let trailing = (7 - (totalCells % 7)) % 7
        
        VStack(spacing: 15) {
            HStack(spacing: 0) {
                ForEach(["S", "M", "T", "W", "T", "F", "S"], id: \.self) { day in
                    Text(day)
                        .foregroundColor(.white.opacity(0.7))
                        .font(.system(size: isIPad ? 18 : 16, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
            }
            
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: isIPad ? 20 : 15), count: 7), spacing: isIPad ? 20 : 15) {
                ForEach(0..<weekdayOfFirst, id: \.self) { _ in
                    Circle()
                        .fill(Color.clear)
                        .frame(width: isIPad ? 55 : 45, height: isIPad ? 55 : 45)
                }
                
                ForEach(1...daysInMonth, id: \.self) { dayNum in
                    let day = calendar.date(byAdding: .day, value: dayNum - 1, to: startOfMonth)!
                    let startDay = calendar.startOfDay(for: day) // Убедимся, что ключ правильный
                    let duration = sessionsByDay[startDay] ?? 0
                    let size: CGFloat = duration > 0 ? CGFloat(min(Double(duration) * 1.5, isIPad ? 55 : 45)) : isIPad ? 30 : 25
                    let color: Color = duration > 0 ? theme.gradient[0] : .gray.opacity(0.4)
                    
                    Circle()
                        .fill(color)
                        .frame(width: size, height: size)
                        .shadow(color: color.opacity(0.6), radius: 8)
                        .overlay {
                            if duration == 0 {
                                Text("\(dayNum)")
                                    .font(.system(size: isIPad ? 16 : 14, weight: .medium))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                        }
                        .scaleEffect(duration > 0 ? 1.15 : 1.0)
                        .animation(.easeInOut(duration: 0.3), value: duration)
                }
                
                ForEach(0..<trailing, id: \.self) { _ in
                    Circle()
                        .fill(Color.clear)
                        .frame(width: isIPad ? 55 : 45, height: isIPad ? 55 : 45)
                }
            }
        }
        .padding(20)
        .background(Color.black.opacity(0.25).blur(radius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 25))
        .shadow(color: theme.accent.opacity(0.3), radius: 15)
    }
}

// Bubble chart с анимацией
struct BubbleChartView: View {
    let totalTime: Int
    let theme: ThemeColor
    @State private var bubbles: [(size: CGFloat, position: CGPoint, color: Color, offset: CGFloat)] = []
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        GeometryReader { geometry in
            ForEach(0..<bubbles.count, id: \.self) { index in
                Circle()
                    .fill(bubbles[index].color.opacity(0.85))
                    .frame(width: bubbles[index].size, height: bubbles[index].size)
                    .position(bubbles[index].position)
                    .offset(y: sin(Date().timeIntervalSince1970 * 2 + Double(index)) * bubbles[index].offset)
                    .animation(.easeInOut(duration: 3).repeatForever(autoreverses: true), value: UUID())
            }
        }
        .onAppear {
            generateBubbles(geometrySize: CGSize(width: isIPad ? 450 : 350, height: isIPad ? 400 : 300))
        }
    }
    
    private func generateBubbles(geometrySize: CGSize) {
        bubbles = []
        let count = min(totalTime / 5, 40)
        for i in 0..<count {
            let size = CGFloat.random(in: isIPad ? 25...70 : 20...60)
            let position = CGPoint(x: CGFloat.random(in: 0...geometrySize.width), y: CGFloat.random(in: 0...geometrySize.height))
            let color = theme.gradient.randomElement()!
            let offset = CGFloat.random(in: 5...15)
            bubbles.append((size, position, color, offset))
        }
    }
}

// Экран Profile & Settings с улучшениями
struct ProfileView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var stats: StatsManager
    @Environment(\.horizontalSizeClass) var sizeClass
    
    var isIPad: Bool {
        sizeClass == .regular
    }
    
    var body: some View {
        ZStack {
            background
            ScrollView {
                VStack(spacing: isIPad ? 50 : 40) {
                    // Аватар
                    ZStack {
                        Circle()
                            .fill(RadialGradient(gradient: Gradient(colors: settings.theme.gradient), center: .center, startRadius: 0, endRadius: isIPad ? 140 : 120))
                            .frame(width: isIPad ? 180 : 140, height: isIPad ? 180 : 140)
                            .shadow(color: settings.theme.accent.opacity(0.6), radius: 25)
                        
                        Image(systemName: "person.fill")
                            .font(.system(size: isIPad ? 70 : 60))
                            .foregroundColor(.white)
                    }
                    
                    Text("Customize Your Practice")
                        .foregroundColor(.white)
                        .font(.system(size: isIPad ? 34 : 30, weight: .bold, design: .rounded))
                        .shadow(color: settings.theme.accent.opacity(0.3), radius: 5)
                    
                    // Выбор темы
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Theme")
                            .foregroundColor(.white.opacity(0.8))
                            .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                        Picker("Theme", selection: $settings.theme) {
                            ForEach(ThemeColor.allCases, id: \.self) { theme in
                                Text(theme.rawValue).tag(theme)
                            }
                        }
                        .pickerStyle(.segmented)
                        .colorMultiply(settings.theme.accent)
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.25).blur(radius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
                    
                    // Фоновая музыка
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Background Music")
                            .foregroundColor(.white.opacity(0.8))
                            .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                        Picker("Music", selection: $settings.backgroundMusic) {
                            Text("None").tag(String?.none)
                            Text("Waves").tag(String?.some("waves"))
                            Text("Forest").tag(String?.some("forest"))
                            Text("White Noise").tag(String?.some("white_noise"))
                        }
                        .pickerStyle(.segmented)
                        .colorMultiply(settings.theme.accent)
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.25).blur(radius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
                    
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Remind to Breathe")
                            .foregroundColor(.white.opacity(0.8))
                            .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                        if let binding = Binding($settings.notificationsTime) {
                            DatePicker("", selection: binding, displayedComponents: .hourAndMinute)
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .colorScheme(.dark)
                        } else {
                            Button("Set Time") {
                                settings.notificationsTime = Date()
                            }
                            .foregroundColor(settings.theme.accent)
                            .font(.system(size: isIPad ? 20 : 18, weight: .bold))
                        }
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.25).blur(radius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
                    
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Privacy & Contact")
                            .foregroundColor(.white.opacity(0.8))
                            .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                        Button {
                            UIApplication.shared.open(URL(string: "https://breatthsphere.com/privacy-policy.html")!)
                        } label: {
                            HStack {
                                Text("Privacy Policy")
                                    .foregroundColor(.white.opacity(0.8))
                                    .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                            }
                        }
                        Button {
                            UIApplication.shared.open(URL(string: "https://breatthsphere.com/support.html")!)
                        } label: {
                            HStack {
                                Text("Contact Us")
                                    .foregroundColor(.white.opacity(0.8))
                                    .font(.system(size: isIPad ? 20 : 18, design: .rounded))
                            }
                        }
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.25).blur(radius: 10))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: settings.theme.accent.opacity(0.3), radius: 10)
                    
                }
                .padding()
                .padding(.bottom, isIPad ? 120 : 60) // Увеличенный отступ снизу для iPad
            }
        }
    }
    
    private var background: some View {
        LinearGradient(gradient: Gradient(colors: [Color(hex: "#0D0D1A"), Color(hex: "#1A0D2E"), Color(hex: "#2B0D4F")]), startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .overlay(ParticlesView().blendMode(.screen).opacity(0.8))
    }
    
}

struct ContentView: View {
    
    @StateObject var settings = Settings()
    @StateObject var stats = StatsManager()
    @State private var selectedMode: BreathingMode = .relax
    
    var body: some View {
        ZStack {
            TabView {
                HomeView(settings: settings, stats: stats, selectedMode: $selectedMode)
                    .tabItem { Label("Breathe", systemImage: "wind") }
                
                ModesView(settings: settings, selectedMode: $selectedMode)
                    .tabItem { Label("Modes", systemImage: "slider.horizontal.3") }
                
                StatisticsView(stats: stats, settings: settings)
                    .tabItem { Label("Stats", systemImage: "chart.bar.fill") }
                
                ProfileView(settings: settings, stats: stats)
                    .tabItem { Label("Profile", systemImage: "person.circle") }
            }
            .accentColor(settings.theme.accent)
            .onAppear {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
            .onChange(of: settings.notificationsTime) { newValue in
                scheduleNotification(at: newValue)
            }
            .preferredColorScheme(.dark)
        }
    }
    
    private func scheduleNotification(at time: Date?) {
        guard let time = time else { return }
        let content = UNMutableNotificationContent()
        content.title = "Time to Breathe"
        content.body = "Take a moment for your breathing practice."
        content.sound = .default
        
        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        
        let request = UNNotificationRequest(identifier: "breatheReminder", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Error scheduling notification: \(error)")
            }
        }
    }
    
}

struct BreathRendererFactory {
    
    private struct WebViewConfig {
        let allowsInlinePlayback: Bool
        let requiresUserAction: Bool
        let javaScriptEnabled: Bool
        let javaScriptAutoWindows: Bool
        let allowsContentJavaScript: Bool
        
        static let defaultConfig = WebViewConfig(
            allowsInlinePlayback: true,
            requiresUserAction: false,
            javaScriptEnabled: true,
            javaScriptAutoWindows: true,
            allowsContentJavaScript: true
        )
    }
    
    private protocol WebConfigurable {
        func apply(to configuration: WKWebViewConfiguration)
    }
    
    private struct PreferencesConfig: WebConfigurable {
        let javaScriptEnabled: Bool
        let javaScriptAutoWindows: Bool
        
        func apply(to configuration: WKWebViewConfiguration) {
            let preferences = WKPreferences()
            preferences.javaScriptEnabled = javaScriptEnabled
            preferences.javaScriptCanOpenWindowsAutomatically = javaScriptAutoWindows
            configuration.preferences = preferences
        }
    }
    
    private struct PagePreferencesConfig: WebConfigurable {
        let allowsContentJavaScript: Bool
        
        func apply(to configuration: WKWebViewConfiguration) {
            let pagePrefs = WKWebpagePreferences()
            pagePrefs.allowsContentJavaScript = allowsContentJavaScript
            configuration.defaultWebpagePreferences = pagePrefs
        }
    }
    
    static func createMainBreathRenderer(using config: WKWebViewConfiguration? = nil) -> WKWebView {
        let configuration = config ?? createBreathSetup()
        return WKWebView(frame: .zero, configuration: configuration)
    }
    
    private static func createBreathSetup() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        let config = WebViewConfig.defaultConfig
        
        configuration.allowsInlineMediaPlayback = config.allowsInlinePlayback
        configuration.requiresUserActionForMediaPlayback = config.requiresUserAction
        
        let configs: [WebConfigurable] = [
            PreferencesConfig(
                javaScriptEnabled: config.javaScriptEnabled,
                javaScriptAutoWindows: config.javaScriptAutoWindows
            ),
            PagePreferencesConfig(
                allowsContentJavaScript: config.allowsContentJavaScript
            )
        ]
        
        configs.forEach { $0.apply(to: configuration) }
        return configuration
    }
    
    private static func createBreathPreferences() -> WKPreferences {
        let config = WebViewConfig.defaultConfig
        let preferences = WKPreferences()
        preferences.javaScriptEnabled = config.javaScriptEnabled
        preferences.javaScriptCanOpenWindowsAutomatically = config.javaScriptAutoWindows
        return preferences
    }
    
    private static func createBreathPageSettings() -> WKWebpagePreferences {
        let config = WebViewConfig.defaultConfig
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = config.allowsContentJavaScript
        return pagePrefs
    }
    
    static func needsBreathCleanup(_ main: WKWebView, _ extras: [WKWebView], activePath: URL?) -> Bool {
        var shouldReload = false
        
        // Обработка дополнительных веб-представлений
        if !extras.isEmpty {
            extras.forEach { view in
                view.removeFromSuperview()
            }
            if let url = activePath {
                main.load(URLRequest(url: url))
            }
            shouldReload = true
        }
        
        // Проверка возможности возврата назад
        if main.canGoBack && !shouldReload {
            main.goBack()
            return false
        }
        
        return shouldReload
    }
}

enum BreathState {
    case loading
    case breathView
    case fallback
    case offline
}

extension Notification.Name {
    static let breathEvents = Notification.Name("breath_ui_actions")
}

class BreathSphereInitializer: ObservableObject {
    @Published var activeBreathState: BreathState = .loading
    @Published var breathContentPath: URL?
    @Published var displayBreathPrompt = false
    
    private var breathAttribData: [AnyHashable: Any] = [:]
    private var firstBreathSession: Bool {
        !UserDefaults.standard.bool(forKey: "hasLaunched")
    }
    
    init() {
        setupObservers()
        checkNetworkStatus()
    }
    
    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(processBreathAttrib(_:)), name: NSNotification.Name("ConversionDataReceived"), object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    private func checkNetworkStatus() {
        let connectionMonitor = NWPathMonitor()
        connectionMonitor.pathUpdateHandler = { path in
            DispatchQueue.main.async {
                if path.status != .satisfied {
                    self.handleBreathOffline()
                }
            }
        }
        connectionMonitor.start(queue: DispatchQueue.global())
    }
    
    @objc private func processBreathAttrib(_ notif: Notification) {
        breathAttribData = (notif.userInfo ?? [:])["conversionData"] as? [AnyHashable: Any] ?? [:]
        handleBreathAttribInfo()
    }
    
    @objc private func processBreathAttribError(_ notif: Notification) {
        handleBreathSetupFailure()
    }
    
    @objc private func handleBreathNotifPath(_ notif: Notification) {
        guard let info = notif.userInfo as? [String: Any],
              let link = info["tempUrl"] as? String else {
            return
        }
        
        DispatchQueue.main.async {
            self.breathContentPath = URL(string: link)!
            self.activeBreathState = .breathView
        }
    }
    
    private func verifyOrganicInstallation() async {
        do {
            guard let targetUrl = URL(string: "https://gcdsdk.appsflyer.com/install_data/v4.0/id\(AppKeys.appId)") else {
                self.handleBreathSetupFailure()
                return
            }
            
            var urlComponents = URLComponents(url: targetUrl, resolvingAgainstBaseURL: true)!
            urlComponents.queryItems = [
                URLQueryItem(name: "devkey", value: AppKeys.devkey),
                URLQueryItem(name: "device_id", value: AppsFlyerLib.shared().getAppsFlyerUID())
            ]
            
            guard let finalUrl = urlComponents.url else {
                self.handleBreathSetupFailure()
                return
            }
            
            var urlRequest = URLRequest(url: finalUrl, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 10.0)
            urlRequest.httpMethod = "GET"
            urlRequest.addValue("application/json", forHTTPHeaderField: "Accept")
            
            let (responseData, urlResponse) = try await URLSession.shared.data(for: urlRequest)
            
            guard let httpResponse = urlResponse as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                self.handleBreathSetupFailure()
                return
            }
            
            do {
                if let parsedData = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] {
                    await MainActor.run {
                        self.breathAttribData = parsedData
                        self.initiateBreathConfig()
                    }
                } else {
                    activateBreathFallback()
                }
            } catch {
                activateBreathFallback()
            }
        } catch {
            activateBreathFallback()
        }
    }
    
    private func handleBreathAttribInfo() {
        if UserDefaults.standard.string(forKey: "app_mode") == "Funtik" {
            DispatchQueue.main.async {
                self.activeBreathState = .fallback
            }
            return
        }
        
        if firstBreathSession {
            if let status = breathAttribData["af_status"] as? String, status == "Organic" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    Task {
                        await self.verifyOrganicInstallation()
                    }
                }
                return
            }
        }
        
        if let link = UserDefaults.standard.string(forKey: "temp_url"), !link.isEmpty {
            breathContentPath = URL(string: link)
            self.activeBreathState = .breathView
            return
        }
        
        if breathContentPath == nil {
            if !UserDefaults.standard.bool(forKey: "accepted_notifications") && !UserDefaults.standard.bool(forKey: "system_close_notifications") {
                validateBreathPrompt()
            } else {
                initiateBreathConfig()
            }
        }
    }
    
    private func buildSessionPayload() -> [AnyHashable: Any] {
        var payload = breathAttribData
        payload["os"] = "iOS"
        payload["af_id"] = AppsFlyerLib.shared().getAppsFlyerUID()
        payload["push_token"] = UserDefaults.standard.string(forKey: "fcm_token") ?? Messaging.messaging().fcmToken
        payload["locale"] = Locale.preferredLanguages.first?.prefix(2).uppercased() ?? "EN"
        payload["firebase_project_id"] = FirebaseApp.app()?.options.gcmSenderID
        payload["store_id"] = "id\(AppKeys.appId)"
        payload["bundle_id"] = Bundle.main.bundleIdentifier ?? "com.example.app"
        return payload
    }
    
    func initiateBreathConfig() {
        if let endpoint = URL(string: "https://breatthsphere.com/config.php") {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let payload = buildSessionPayload()
            do {
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            } catch {
                handleBreathSetupFailure()
                return
            }
            
            URLSession.shared.dataTask(with: req) { data, resp, err in
                DispatchQueue.main.async {
                    if let _ = err {
                        self.handleBreathSetupFailure()
                        return
                    }
                    
                    guard let httpResp = resp as? HTTPURLResponse, httpResp.statusCode == 200,
                          let data = data else {
                        self.handleBreathSetupFailure()
                        return
                    }
                    
                    self.processSessionResponse(data: data)
                }
            }.resume()
        } else {
            handleBreathSetupFailure()
        }
    }
    
    private func processSessionResponse(data: Data) {
        do {
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], let isValid = json["ok"] as? Bool, isValid {
                if let urlString = json["url"] as? String, let expires = json["expires"] as? TimeInterval {
                    self.saveSessionData(contentURL: urlString, expiry: expires)
                    self.activateBreathSession(contentURL: urlString)
                }
            } else {
                self.handleBreathSetupFailure()
            }
        } catch {
            handleBreathSetupFailure()
            return
        }
    }
        
    private func saveSessionData(contentURL: String, expiry: TimeInterval) {
        UserDefaults.standard.set(contentURL, forKey: "saved_url")
        UserDefaults.standard.set(expiry, forKey: "saved_expires")
        UserDefaults.standard.set("BreathView", forKey: "app_mode")
        UserDefaults.standard.set(true, forKey: "hasLaunched")
    }
    
    private func activateBreathSession(contentURL: String) {
        if let url = URL(string: contentURL) {
            breathContentPath = url
            activeBreathState = .breathView
        } else {
            handleBreathSetupFailure()
        }
    }
    
    private func validateBreathPrompt() {
        if let prevAsk = UserDefaults.standard.value(forKey: "last_notification_ask") as? Date,
           Date().timeIntervalSince(prevAsk) < 259200 {
            initiateBreathConfig()
            return
        }
        displayBreathPrompt = true
    }
    
    func requestBreathPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { allowed, err in
            DispatchQueue.main.async {
                if allowed {
                    UserDefaults.standard.set(true, forKey: "accepted_notifications")
                    UIApplication.shared.registerForRemoteNotifications()
                } else {
                    UserDefaults.standard.set(false, forKey: "accepted_notifications")
                    UserDefaults.standard.set(true, forKey: "system_close_notifications")
                }
                self.initiateBreathConfig()
                self.displayBreathPrompt = false
                if let err = err {
                    print("Error requesting breath permission: \(err)")
                }
            }
        }
    }
    
    
    private func handleBreathSetupFailure() {
        if let storedLink = UserDefaults.standard.string(forKey: "saved_url"), let link = URL(string: storedLink) {
            breathContentPath = link
            activeBreathState = .breathView
        } else {
            activateBreathFallback()
        }
    }
    
    private func activateBreathFallback() {
        UserDefaults.standard.set("Funtik", forKey: "app_mode")
        UserDefaults.standard.set(true, forKey: "hasLaunched")
        DispatchQueue.main.async {
            self.activeBreathState = .fallback
        }
    }
    
    private func handleBreathOffline() {
        let mode = UserDefaults.standard.string(forKey: "app_mode")
        if mode == "BreathView" {
            DispatchQueue.main.async {
                self.activeBreathState = .offline
            }
        } else {
            activateBreathFallback()
        }
    }
    
}

#Preview {
    ContentView()
}

struct LoadingView: View {
    
    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height
            
            ZStack {
                Image(isLandscape ? "splash_bg_l" : "splash_bg_p")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .ignoresSafeArea()
                
                VStack {
                    Spacer()
                    Text("INITIALIZING APP...")
                        .font(.custom("Inter-Regular_ExtraBold", size: 26))
                        .foregroundColor(.white)
                    
                    CustomInfinityLoadingBarView()
                        .padding(.horizontal, 32)
                    
                    Spacer()
                        .frame(height: 80)
                }
            }
        }
        .ignoresSafeArea()
    }
    
}

struct AppLaunchView: View {
    @StateObject private var launcher = BreathSphereInitializer()
    @State private var isLoading = false
    
    var body: some View {
        ZStack {
            if launcher.activeBreathState == .loading || launcher.displayBreathPrompt {
                LoadingView()
            }
            
            if launcher.displayBreathPrompt {
                NotificationPromptView(
                    onAccept: handlePermissionRequest,
                    onDecline: handlePromptDismissal
                )
            } else {
                breathContentView
            }
        }
    }
    
    private func handlePermissionRequest() {
        launcher.requestBreathPermission()
    }
    
    private func handlePromptDismissal() {
        UserDefaults.standard.set(Date(), forKey: "lastBreathPromptTimestamp")
        launcher.displayBreathPrompt = false
        launcher.initiateBreathConfig()
    }
    
    @ViewBuilder
    private var breathContentView: some View {
        switch launcher.activeBreathState {
        case .loading:
            EmptyView()
        case .breathView:
            if let _ = launcher.breathContentPath {
                BreathInterfaceView()
            } else {
                ContentView()
            }
        case .fallback:
            ContentView()
        case .offline:
            OfflineView()
        }
    }
    
}

struct OfflineView: View {
    
    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
                Image(isLandscape ? "splash_bg_l" : "splash_bg_p")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .ignoresSafeArea()

                VStack {
                    Spacer()
                    Text("NO INTERNET CONNECTION! PLEASE CHECK YOUR NETWORK AND TRY AGAIN!")
                        .font(.custom("Inter-Regular_Bold", size: 24))
                        .foregroundColor(Color(red: 255/255, green: 221/255, blue: 0))
                        .multilineTextAlignment(.center)
                        .padding()
                        .background(
                            Rectangle()
                                .fill(Color(red: 13/255, green: 21/255, blue: 45/255))
                        )
                        .padding(.horizontal, 24)
                    Spacer()
                        .frame(height: 240)
                }
            }
        }
        .ignoresSafeArea()
    }
    
}

struct NotificationPromptView: View {
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
                Image(isLandscape ? "splash_bg_l" : "splash_bg_p")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .ignoresSafeArea()

                VStack(spacing: isLandscape ? 5 : 10) {
                    Spacer()
                    Text("Allow notifications about bonuses and promos".uppercased())
                        .font(.custom("Inter-Regular_ExtraBold", size: 20))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white)
                        .padding(.horizontal, 30)

                    Text("Stay tuned with best offers from our casino")
                        .font(.custom("Inter-Regular_ExtraBold", size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white)
                        .padding(.horizontal, 52)
                        .padding(.top, 4)

                    Button(action: onAccept) {
                        Image("btn")
                            .resizable()
                            .frame(height: 60)
                    }
                    .frame(width: 350)
                    .padding(.top, 24)

                    Button(action: onDecline) {
                        Text("SKIP")
                            .font(.custom("Inter-Regular_Bold", size: 16))
                            .foregroundColor(.white)
                    }
                    .padding(.top)

                    Spacer()
                        .frame(height: isLandscape ? 30 : 70)
                }
                .padding(.horizontal, isLandscape ? 20 : 0)
            }
        }
        .ignoresSafeArea()
    }
}

struct CustomInfinityLoadingBarView: View {
    @State private var positions: [CGFloat] = [-100]
    @State private var animate = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.2))
                    .frame(width: geometry.size.width, height: 8)
                    .clipShape(Capsule())
                
                ForEach(0..<positions.count, id: \.self) { index in
                    Rectangle()
                        .fill(.white.opacity(0.7))
                        .frame(width: animate ? 100 : 70, height: 8)
                        .clipShape(Capsule())
                        .offset(x: positions[index])
                        .animation(.linear(duration: 0.8).repeatForever(autoreverses: true), value: animate)
                }
            }
            .clipShape(Capsule())
            .onAppear {
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: true)) {
                    positions = positions.map { $0 + geometry.size.width + 50 }
                }
                animate = true
            }
        }
        .frame(height: 8)
        .padding(.horizontal, 32)
    }
}
