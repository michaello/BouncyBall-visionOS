import SwiftUI

private enum Ink {
    static let page = Color(red: 0.038, green: 0.063, blue: 0.100)
    static let panel = Color(red: 0.066, green: 0.102, blue: 0.152)
    static let edge = Color.white.opacity(0.10)
    static let secondary = Color(red: 0.66, green: 0.73, blue: 0.81)
    static let lime = Color(red: 0.77, green: 0.97, blue: 0.32)
    static let cyan = Color(red: 0.29, green: 0.84, blue: 0.99)
}

private extension View {
    func instrument() -> some View {
        background(Ink.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.edge) }
    }
}

private func reading(_ value: Double?, places: Int = 1) -> String {
    guard let value, value.isFinite else { return "–" }
    return String(format: "%.*f", places, value)
}

struct DashboardView: View {
    @Bindable var monitor: Monitor
    @State private var resultsSelected = false
    @FocusState private var typingCode: Bool

    private var sample: Telemetry? { monitor.latest }
    private var inRoom: Bool { sample?.mode.hasPrefix("Room") == true }
    private var running: Bool { sample?.test.isEmpty == false }
    private var stalled: Bool { monitor.status == "Stream stalled" }
    private var canConnect: Bool { monitor.code.count == 8 && !monitor.connecting }
    private var connectionTitle: String {
        if let frame = sample, monitor.status == "Live · " + frame.device { return "Live" }
        return monitor.status
    }

    var body: some View {
        GeometryReader { bounds in
            let width = bounds.size.width - 56
            let lower = min(296, max(218, bounds.size.height * 0.30))
            VStack(spacing: 16) {
                header.frame(height: 42)
                HStack(spacing: 16) {
                    VStack(spacing: 16) {
                        court
                        vectors.frame(height: lower)
                    }
                    .frame(width: width * 0.56)
                    VStack(spacing: 16) {
                        performance
                        feed.frame(height: lower)
                    }
                }
                if monitor.replaying { playback } else { remote }
            }
            .padding(20)
        }
        .frame(minWidth: 1080, minHeight: 720)
        .foregroundStyle(.white)
        .background(Ink.page)
        .preferredColorScheme(.dark)
        .tint(Ink.lime)
        .onChange(of: monitor.results.first) {
            if monitor.results.first != nil { resultsSelected = true }
        }
        .onChange(of: monitor.connected) {
            if monitor.connected { typingCode = false; resultsSelected = false }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(Ink.page)
                .frame(width: 40, height: 40)
                .background(Ink.lime, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text("Rally Monitor").font(.system(size: 23, weight: .bold, design: .rounded))
                .fixedSize()
            Divider().frame(height: 20)
            Text("BouncyBall").font(.title3.weight(.medium)).foregroundStyle(Ink.secondary)
            Spacer(minLength: 8)
            if let frame = sample {
                Label(frame.device, systemImage: "visionpro")
                    .lineLimit(1).foregroundStyle(Ink.secondary)
                Text(Duration.seconds(frame.time).formatted(.time(pattern: .hourMinuteSecond)))
                    .monospacedDigit()
                Divider().frame(height: 20)
            }
            Circle().fill(stalled ? Color.orange : monitor.connected ? Ink.lime : monitor.connecting ? Ink.cyan : Ink.secondary)
                .frame(width: 8, height: 8)
            Text(connectionTitle).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                .help(monitor.status)
            if monitor.replaying {
                Button("Exit replay") { monitor.disconnect() }.controlSize(.large)
            } else if !monitor.connected && !monitor.connecting && !monitor.sessions.isEmpty {
                Menu("Recordings") {
                    ForEach(monitor.sessions,id: \.self) { url in
                        Button(String(url.lastPathComponent.prefix(19)).replacingOccurrences(of:"T",with:"   ") + " UTC") {
                            monitor.replay(url)
                        }
                    }
                }
                .fixedSize()
                .controlSize(.large)
            } else if monitor.connected || monitor.connecting {
                Button(monitor.connected ? "Disconnect" : "Cancel") { monitor.disconnect() }
                    .controlSize(.large)
            }
        }
    }

    private var court: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label("Table view", systemImage: "rectangle.split.2x1")
                    .font(.headline).fixedSize()
                if let frame = sample {
                    Text(frame.mode).foregroundStyle(Ink.secondary).lineLimit(1)
                    if frame.paused { Label("Paused", systemImage: "pause.fill").foregroundStyle(.orange) }
                }
                Spacer(minLength: 8)
                if let frame = sample {
                    Text("\(frame.left)  :  \(frame.right)")
                        .font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                        .accessibilityLabel("Score \(frame.left) to \(frame.right)")
                }
            }
            .frame(height: 28)
            ZStack {
                CourtMap(sample: sample, history: monitor.history)
                    .opacity(sample == nil ? 0.23 : 1)
                if sample == nil {
                    if monitor.connected {
                        ProgressView("Waiting for telemetry").controlSize(.small)
                    } else {
                        pairing
                    }
                }
            }
            HStack(spacing: 16) {
                Label("Ball", systemImage: "circle.fill").foregroundStyle(Ink.lime)
                Label(sample?.paddleTracked == false ? "Paddle untracked" : "Paddle", systemImage: "capsule.fill")
                    .foregroundStyle(Ink.cyan)
                Spacer()
                Text("Top view · X / Z").foregroundStyle(Ink.secondary)
                if let frame = sample {
                    Divider().frame(height: 12)
                    Text("\(frame.contacts) contacts").monospacedDigit()
                }
            }
            .font(.callout.weight(.medium))
            .frame(height: 20)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .instrument()
    }

    private var pairing: some View {
        VStack(spacing: 12) {
            Image(systemName: "visionpro").font(.system(size: 31)).foregroundStyle(Ink.lime)
            Text("Connect your Vision Pro").font(.system(size: 20, weight: .semibold))
            Text("Use the same Wi-Fi network. In BouncyBall, select\nMac monitor and enter the code shown there.")
                .foregroundStyle(Ink.secondary).multilineTextAlignment(.center).lineSpacing(3)
            HStack(spacing: 10) {
                TextField("8-digit code", text: $monitor.code)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(width: 170, height: 38)
                    .background(Ink.page, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).stroke(typingCode ? Ink.cyan : Ink.edge) }
                    .focused($typingCode)
                    .onChange(of: monitor.code) {
                        let normalized = String(monitor.code.filter { $0.isASCII && $0.isNumber }.prefix(8))
                        if normalized != monitor.code { monitor.code = normalized }
                    }
                    .onSubmit {
                        if canConnect { monitor.connect() }
                    }
                Button {
                    typingCode = false
                    monitor.connect()
                } label: {
                    Text(monitor.connecting ? "Connecting…" : "Connect")
                        .fontWeight(.semibold).foregroundStyle(Ink.page)
                        .frame(width: 106, height: 38)
                        .background(Ink.lime, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!canConnect)
            }
            .disabled(monitor.connecting)
        }
        .padding(.horizontal, 24).padding(.vertical, 15)
        .background(Ink.panel.opacity(0.98), in: RoundedRectangle(cornerRadius: 16))
    }

    private var vectors: some View {
        Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 0) {
            GridRow {
                Text("Motion").font(.headline).gridColumnAlignment(.leading)
                Color.clear.frame(width: 46, height: 1)
                ForEach(["X", "Y", "Z"], id: \.self) { axis in
                    Text(axis).fontWeight(.medium).foregroundStyle(Ink.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(height: 28)
            Divider().gridCellUnsizedAxes(.horizontal)
            vector("Ball position", "m", sample?.ball, Ink.lime)
            vector("Velocity", "m/s", sample?.velocity, Ink.lime)
            vector("Spin", "rad/s", sample?.spin, Ink.lime)
            Divider().gridCellUnsizedAxes(.horizontal)
            vector("Paddle position", "m", sample?.paddleTracked == true ? sample?.paddle : nil, Ink.cyan)
            vector("Velocity", "m/s", sample?.paddleTracked == true ? sample?.paddleVelocity : nil, Ink.cyan)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .instrument()
    }

    private func vector(_ label: String, _ unit: String, _ values: SIMD3<Float>?, _ color: Color) -> some View {
        GridRow {
            HStack(spacing: 8) {
                Capsule().fill(color).frame(width: 3, height: 13)
                Text(label).fixedSize()
            }
            Text(unit).foregroundStyle(Ink.secondary)
            ForEach(0..<3, id: \.self) { axis in
                Text(reading(values.map { Double($0[axis]) }, places: 2))
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var performance: some View {
        VStack(spacing: 12) {
            HStack {
                Text("RealityKit updates").font(.headline)
                Spacer()
                Text("Last 30 s").foregroundStyle(Ink.secondary)
            }
            plot("Update rate", unit: "fps", key: \.fps, color: Ink.lime)
            Divider()
            plot("Frame time", unit: "ms", key: \.frameMS, color: Ink.cyan)
            Divider()
            HStack(spacing: 8) {
                Label("Memory", systemImage: "memorychip").foregroundStyle(Ink.secondary)
                Text(reading(sample?.memoryMB, places: 0) + " MB").fontWeight(.medium).monospacedDigit()
                Spacer()
                Label("Thermal", systemImage: "thermometer.medium").foregroundStyle(Ink.secondary)
                Text(sample?.thermal.capitalized ?? "–").fontWeight(.medium)
                    .foregroundStyle(thermalColor)
            }
            .lineLimit(1)
        }
        .padding(18)
        .instrument()
    }

    private var thermalColor: Color {
        switch sample?.thermal.lowercased() {
        case "critical": .red
        case "serious", "fair": .orange
        default: .white
        }
    }

    private func plot(_ label: String, unit: String, key: KeyPath<Telemetry, Double>, color: Color) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 7) {
                Text(label).foregroundStyle(Ink.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(reading(sample?[keyPath: key]))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(color).monospacedDigit().minimumScaleFactor(0.6)
                    Text(unit).fontWeight(.medium)
                }
                .lineLimit(1)
            }
            .frame(width: 123, alignment: .leading)
            UpdatePlot(history: monitor.history, key: key, color: color)
                .opacity(sample == nil ? 0.35 : 1)
        }
        .accessibilityElement(children: .combine)
    }

    private var feed: some View {
        let rows = resultsSelected ? monitor.results : monitor.events
        return VStack(spacing: 9) {
            HStack {
                Picker("Activity", selection: $resultsSelected) {
                    Text("Events").tag(false)
                    Text("Test results").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 214)
                Spacer()
                Text("\(rows.count) shown").font(.callout).foregroundStyle(Ink.secondary)
            }
            Divider()
            if rows.isEmpty {
                Label(resultsSelected ? "Completed tests appear here." : "Waiting for contact events.",
                      systemImage: resultsSelected ? "checklist" : "waveform")
                    .foregroundStyle(Ink.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(rows.indices, id: \.self) { idx in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Circle().fill(resultsSelected ? Ink.lime : Ink.cyan)
                                    .frame(width: 6, height: 6)
                                Text(rows[idx]).font(.system(size: 12, design: .monospaced))
                                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .instrument()
    }

    private var playback: some View {
        HStack(spacing:16) {
            Button(action:monitor.togglePlayback) {
                Label(monitor.playing ? "Pause" : "Play",systemImage:monitor.playing ? "pause.fill" : "play.fill")
            }.controlSize(.large)
            Slider(value:Binding(get:{ sample?.time ?? 0 },set:{ monitor.seek($0) }),in:0...max(0.1,monitor.duration))
                .accessibilityLabel("Replay time")
            Text(Duration.seconds(monitor.duration).formatted(.time(pattern:.hourMinuteSecond))).monospacedDigit()
        }
        .padding(13)
        .instrument()
    }

    private var remote: some View {
        HStack(spacing: 9) {
            action("serve", inRoom ? "Start / restart" : "Serve", "play.fill")
            action("pause", sample?.paused == true ? "Resume" : "Pause", sample?.paused == true ? "play.fill" : "pause.fill")
            action("swing", inRoom ? "Return" : "Swing", "figure.table.tennis")
            action("rally", "Auto rally", "repeat")
            action("reset", "Reset", "arrow.counterclockwise")
            Spacer(minLength: 4)
            Divider().frame(height: 24)
            Spacer(minLength: 4)
            if let frame = sample, running {
                Text(frame.test).foregroundStyle(Ink.lime).monospacedDigit().lineLimit(1).help(frame.test)
            } else {
                action("test", "Contact · 30 s", "timer")
                action("endurance", "Endurance · 30 min", "stopwatch")
            }
            action("stop", "Stop", "stop.fill")
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .instrument()
    }

    private func action(_ id: String, _ label: String, _ symbol: String) -> some View {
        let allowed = running ? id == "stop" : (inRoom ? (id == "serve" || id == "swing") : id != "stop")
        return Button { monitor.send(id) } label: {
            Label(label, systemImage: symbol).font(.body.weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .controlSize(.large)
        .disabled(!monitor.connected || stalled || sample == nil || !allowed)
        .accessibilityIdentifier("remote." + id)
    }
}

private struct CourtMap: View {
    let sample: Telemetry?
    let history: [Telemetry]

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let scale = min(size.width / 3.35, size.height / 1.96)
            guard scale > 0 else { return }
            func point(_ v: SIMD3<Float>) -> CGPoint {
                CGPoint(x: center.x + scale * CGFloat(v.x), y: center.y + scale * CGFloat(v.z))
            }
            let field = CGRect(x: center.x - 1.37 * scale, y: center.y - 0.7625 * scale,
                               width: 2.74 * scale, height: 1.525 * scale)
            var grid = Path()
            let step = scale / 4
            for i in -10...10 {
                let x = center.x + CGFloat(i) * step
                let y = center.y + CGFloat(i) * step
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 0.6)
            let surface = Path(roundedRect: field, cornerRadius: 4)
            let paint = Gradient(colors: [Color(red: 0.09, green: 0.32, blue: 0.40),
                                          Color(red: 0.06, green: 0.23, blue: 0.32)])
            context.fill(surface, with: .linearGradient(paint, startPoint: field.origin,
                                                       endPoint: CGPoint(x: field.maxX, y: field.maxY)))
            context.stroke(surface, with: .color(.white.opacity(0.76)), lineWidth: 2)
            let line = CGRect(x: field.minX, y: center.y - 0.5, width: field.width, height: 1)
            context.fill(Path(line), with: .color(.white.opacity(0.55)))
            let net = CGRect(x: center.x - 2, y: center.y - 0.915 * scale, width: 4, height: 1.83 * scale)
            context.fill(Path(net), with: .color(Ink.page))
            var tape = Path()
            tape.move(to: CGPoint(x: center.x, y: net.minY))
            tape.addLine(to: CGPoint(x: center.x, y: net.maxY))
            context.stroke(tape, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
            for y in [net.minY, net.maxY] {
                context.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: y - 4, width: 8, height: 8)), with: .color(.white))
            }
            guard let sample else { return }
            let tail = history.suffix(12)
            for (a, b) in zip(tail, tail.dropFirst()) where b.time > a.time && b.time - a.time < 0.35 {
                let age = sample.time - b.time
                guard age >= 0, age < 1.2 else { continue }
                var stroke = Path()
                stroke.move(to: point(a.ball))
                stroke.addLine(to: point(b.ball))
                context.stroke(stroke, with: .color(Ink.lime.opacity(0.84 * (1 - age / 1.2))),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if sample.paddleTracked {
                let p = point(sample.paddle)
                let bat = CGRect(x: p.x - 5, y: p.y - 0.095 * scale, width: 10, height: 0.19 * scale)
                let silhouette = Path(roundedRect: bat, cornerRadius: 5)
                context.fill(silhouette, with: .color(Ink.cyan))
                context.stroke(silhouette, with: .color(.white), lineWidth: 1.25)
            }
            let ball = point(sample.ball)
            let dot = CGRect(x: ball.x - 6, y: ball.y - 6, width: 12, height: 12)
            context.fill(Path(ellipseIn: dot.insetBy(dx: -6, dy: -6)), with: .color(Ink.lime.opacity(0.2)))
            context.fill(Path(ellipseIn: dot), with: .color(Ink.lime))
            context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1)
        }
        .clipped()
        .accessibilityLabel("Top view of the table. Positions in metres are listed under Motion.")
    }
}

private struct UpdatePlot: View {
    let history: [Telemetry]
    let key: KeyPath<Telemetry, Double>
    let color: Color

    var body: some View {
        Canvas { context, size in
            let right = size.width - 43
            let height = size.height - 18
            guard right > 1, height > 1 else { return }
            var grid = Path()
            for i in 0...2 {
                let y = 9 + CGFloat(i) * height / 2
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: right, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.20)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            guard let now = history.last?.time else { return }
            let window = history.filter { $0.time >= now - 30 && $0.time <= now && $0[keyPath: key].isFinite }
            let peak = window.map { $0[keyPath: key] }.max() ?? 0
            let ceiling = max(1, ceil(peak * 1.08))
            let text = Font.system(size: 10, design: .monospaced)
            for (value, y) in [(ceiling, CGFloat(9)), (0.0, height + 9)] {
                context.draw(Text(reading(value, places: 0)).font(text).foregroundColor(Ink.secondary),
                             at: CGPoint(x: size.width, y: y), anchor: .trailing)
            }
            var trace = Path()
            var lastTime = -Double.infinity
            for frame in window {
                let x = right * CGFloat(1 - (now - frame.time) / 30)
                let y = 9 + height * CGFloat(1 - max(0, frame[keyPath: key]) / ceiling)
                let p = CGPoint(x: x, y: y)
                if frame.time - lastTime > 0.5 || frame.time <= lastTime {
                    trace.move(to: p)
                } else {
                    trace.addLine(to: p)
                }
                lastTime = frame.time
            }
            context.stroke(trace, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            if let end = trace.currentPoint {
                context.fill(Path(ellipseIn: CGRect(x: end.x-3, y: end.y-3, width: 6, height: 6)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}
